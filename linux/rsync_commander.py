#!/usr/bin/env python3
"""Rsync Commander pre Linux: dvojpanelové okno v Qt (PySide6) nad jadrom `rsynccommander`.

Okno samo nič neprenáša ani nečíta zo serverov – všetko robí to isté jadro vo Swifte ako na macOS
(výpis priečinkov, archívy, prenosy rsyncom, kontrola pred prepísaním). Okno ho spúšťa ako
samostatný proces a číta jeho výstup v JSON.

Spustenie:  python3 linux/rsync_commander.py   (jadro hľadá v build/linux/rsynccommander, ~/.local/lib/rsync-commander,
            v PATH alebo v premennej RSYNCCOMMANDER_ENGINE)
"""

from __future__ import annotations

import atexit
import base64
import errno
import fnmatch
import hashlib
import http.client
import math
import html
import json
import os
import posixpath
import re
import secrets
import shlex
import shutil
import signal
import socket
import subprocess
import stat
import struct
import sys
import tempfile
import threading
import time
import uuid
import datetime
import unicodedata
import tarfile
import zipfile
import zlib
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from xml.etree import ElementTree

import rsc_devices  # TFTP a sériová konzola, spoločné s rscc_tui (vedľa tohto súboru)
import rsc_shred  # „Prepísať a zmazať“, spoločné s rscc a rscc_tui
import rsc_wipe  # „Vymazať celý USB kľúč alebo kartu“, spoločné s rscc a rscc_tui

from PySide6.QtCore import (QAbstractTableModel, QEvent, QPoint, QDate, QDateTime, QTime, QFile, QFileInfo, QFileSystemWatcher, QLocale, QMimeData, QMimeDatabase,
                            QModelIndex, QObject, QProcess, QProcessEnvironment, QSettings, QSize, QSocketNotifier, QStandardPaths, QStorageInfo,
                            Qt, QTimer,
                            QUrl, SLOT, Signal, Slot)
from PySide6.QtGui import (QAction, QColor, QDesktopServices, QFontDatabase, QFontMetrics, QIcon, QImageReader, QKeySequence, QPainter, QPalette, QTextCursor,
                           QPixmap, QShortcut)
from PySide6.QtWidgets import (QAbstractItemView, QApplication, QBoxLayout, QCheckBox, QColorDialog, QComboBox, QDialog,
                               QDialogButtonBox, QGridLayout,
                               QDateTimeEdit, QDoubleSpinBox, QSpinBox, QFileDialog, QFileIconProvider, QFormLayout, QHBoxLayout, QHeaderView,
                               QInputDialog, QLabel, QLineEdit, QListWidget, QListWidgetItem, QMainWindow, QMenu,
                               QMessageBox, QPlainTextEdit, QProgressBar, QTextEdit, QProgressDialog, QPushButton, QSizePolicy, QSpacerItem, QSplitter, QStyle, QTableView,
                               QSystemTrayIcon, QTableWidget, QTableWidgetItem, QTabBar, QTabWidget, QToolButton, QVBoxLayout, QWidget)

VERSION = "3.1.0"
ON_WINDOWS = sys.platform == "win32"
# Balík Flatpak (Flathub): aktualizácie robí Flathub, nie appka.
IN_FLATPAK = os.path.exists("/.flatpak-info")


def plain(text: str) -> str:
    """Text, ktorý Qt nikdy nevezme ako HTML (názvy súborov, hlásenia servera, text zo siete): za „<“ ide neviditeľná
    medzera nulovej šírky. Qt inak v bublinách a oknách so správou samo rozpozná značky a načítalo by napr. obrázok
    zo sieťovej cesty."""
    return str(text).replace("<", "<\u200b").replace("&lt;", "&\u200blt;")


_QtLabel, _QtMessageBox = QLabel, QMessageBox


class QLabel(_QtLabel):  # noqa: F811 – zámerne nahrádza triedu z Qt v celom súbore
    """Popis, ktorý text berie doslova. Kde má byť odkaz či tučné písmo, nastaví sa RichText výslovne."""

    def __init__(self, *args, **kwargs) -> None:
        super().__init__(*args, **kwargs)
        self.setTextFormat(Qt.TextFormat.PlainText)


class QMessageBox(_QtMessageBox):  # noqa: F811 – zámerne nahrádza triedu z Qt v celom súbore
    """Okno so správou, ktoré text aj doplňujúci text berie doslova."""

    def __init__(self, *args, **kwargs) -> None:
        super().__init__(*args, **kwargs)
        self.setTextFormat(Qt.TextFormat.PlainText)

    def setInformativeText(self, text: str) -> None:
        super().setInformativeText(text if self.textFormat() == Qt.TextFormat.RichText else plain(text))

    # Hotové okná (warning, question…) si formát nastaviť nedajú: text sa im zneškodní vopred.
    warning = staticmethod(lambda parent, title, text="", *a, **k: _QtMessageBox.warning(parent, title, plain(text), *a, **k))
    information = staticmethod(lambda parent, title, text="", *a, **k: _QtMessageBox.information(parent, title, plain(text), *a, **k))
    question = staticmethod(lambda parent, title, text="", *a, **k: _QtMessageBox.question(parent, title, plain(text), *a, **k))
    critical = staticmethod(lambda parent, title, text="", *a, **k: _QtMessageBox.critical(parent, title, plain(text), *a, **k))


def data_dir() -> Path:
    """Dáta appky: na Linuxe ~/.local/share/rsync-commander, na Windowse %LOCALAPPDATA%\\Rsync Commander."""
    if ON_WINDOWS:
        return Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local") / "Rsync Commander"
    return Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share") / "rsync-commander"


def rscc_panes_by_default() -> bool:
    """Predvoľba príkazu rscc v termináli (data_dir()/rscc-tui.json, kľúč default)."""
    try:
        return json.loads((data_dir() / "rscc-tui.json").read_text(encoding="utf-8")).get("default") is True
    except (OSError, ValueError, AttributeError):
        return False


def shred_offered() -> bool:
    """Pri mazaní ponúkať „Prepísať a zmazať“ (rscc-tui.json, kľúč offerOverwriteDelete; spoločné s rscc)."""
    try:
        value = json.loads((data_dir() / "rscc-tui.json").read_text(encoding="utf-8")).get("offerOverwriteDelete")
    except (OSError, ValueError, AttributeError):
        return True
    return value if isinstance(value, bool) else True


def set_shred_offered(enabled: bool) -> None:
    set_rscc_panes_by_default(enabled, key="offerOverwriteDelete")


def set_rscc_panes_by_default(enabled: bool, key: str = "default") -> None:
    path = data_dir() / "rscc-tui.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        data = data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        data = {}
    data[key] = enabled
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        # Atomicky, aby rscc nikdy neprečítalo napoly zapísaný súbor.
        temporary = path.with_name(path.name + f".{os.getpid()}.tmp")
        temporary.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        os.replace(temporary, path)
    except OSError:
        pass


def config_dir() -> Path:
    """Súbory, ktoré si používateľ upravuje sám (vlastné príklady premenovania)."""
    if ON_WINDOWS:
        return data_dir()
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "rsync-commander"


def migrate_old_name() -> None:
    """Vo verziách 2.5 a 2.6 sa appka volala inak; nastavenia, obľúbené a logy spod toho mena sa pri prvom
    spustení presunú pod súčasné. Nič sa neprepisuje: čo na novom mieste už je, ostane tak."""
    def move(old: Path, new: Path, renamed: dict[str, str] | None = None) -> None:
        try:
            if not old.is_dir() or old.is_symlink():
                return
            new.mkdir(parents=True, exist_ok=True)
            for entry in list(old.iterdir()):
                target = new / (renamed or {}).get(entry.name, entry.name)
                if not target.exists():
                    entry.rename(target)
            if not any(old.iterdir()):
                old.rmdir()
        except OSError:
            pass
    if ON_WINDOWS:
        move(data_dir().with_name("RS Commander"), data_dir())
        return
    # Súbor s nastaveniami okna (QSettings) nesie meno appky.
    move(config_dir().with_name("rs-commander"), config_dir(), {"rs-commander.conf": "rsync-commander.conf"})
    move(data_dir().with_name("rs-commander"), data_dir())
    move(LOGS_FOLDER.parent.with_name("rscommander") / "logs", LOGS_FOLDER)
    try:
        LOGS_FOLDER.parent.with_name("rscommander").rmdir()
    except OSError:
        pass


def runtime_dir() -> Path:
    """Krátkodobé súbory len pre tohto používateľa."""
    return Path(tempfile.gettempdir() if ON_WINDOWS else os.environ.get("XDG_RUNTIME_DIR") or tempfile.gettempdir())


def user_tag() -> str:
    """Číslo používateľa (Linux) alebo jeho meno (Windows) do názvov dočasných súborov."""
    return str(os.getuid()) if hasattr(os, "getuid") else re.sub(r"[^A-Za-z0-9]", "_", os.environ.get("USERNAME", "user"))
HERE = Path(__file__).resolve().parent

# MARK: - Jazyk -----------------------------------------------------------------------------------

def _system_language() -> str:
    """Jazyk systému, keď ho neurčuje prostredie: Windows premenné LANG a LANGUAGE nemá."""
    if ON_WINDOWS:
        try:
            import ctypes
            primary = ctypes.windll.kernel32.GetUserDefaultUILanguage() & 0x3FF
            return {0x1B: "sk", 0x05: "cs", 0x0C: "fr", 0x0A: "es", 0x15: "pl"}.get(primary, "en")
        except (OSError, AttributeError):
            pass
    return "en"


LANGUAGES = ("sk", "en", "fr", "es", "cs", "pl")
LANGUAGE_TITLES = {"sk": "Slovenčina", "en": "English", "fr": "Français", "es": "Español", "cs": "Čeština", "pl": "Polski"}


def language_code(value: str | None) -> str:
    """„cs_CZ.UTF-8“ → „cs“; jazyk, ktorý appka nepozná, je angličtina."""
    code = (value or "").lower()[:2]
    return code if code in LANGUAGES else "en"


LANG_CODE = language_code(os.environ.get("RSYNCCOMMANDER_LANG") or os.environ.get("LANGUAGE") or os.environ.get("LANG")
                          or _system_language())
SLOVAK = LANG_CODE == "sk"

EN = {
    "Sieťový disk %s nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.": "The network disk %s is not connected – the transfer did not start, so nothing is written to this computer.",
    "Na mieste sieťového disku %s je teraz pripojený iný server – prenos sa nespustil.": "A different server is now connected in place of the network disk %s – the transfer did not start.",
    "Sieťový disk %s medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.": "The network disk %s has disappeared in the meantime – the transfer stopped so nothing is written to this computer.",
    "Na mieste sieťového disku %s je teraz pripojený iný server – prenos sa zastavil.": "A different server is now connected in place of the network disk %s – the transfer stopped.",
    "Počítač zaspáva – odpojené sieťové disky: %s": "The computer is going to sleep – network disks disconnected: %s",
    "Sieť sa zmenila – odpojené sieťové disky: %s": "The network changed – network disks disconnected: %s",
    "%s sa odpojí, keď skončí prenos, ktorý ho používa.": "%s will be disconnected when the transfer using it ends.",
    "Sieťový disk %s je odpojený.": "The network disk %s is disconnected.",
    "Odpojenie sieťových diskov pred uspaním": "Disconnecting network disks before sleep",
    "Pripojiť znova: %s": "Reconnect: %s",
    "Vysunúť sieťový disk „%s“?": "Eject the network disk “%s”?",
    "Žiadny panel ani prenos ho už nepoužíva. Kým je pripojený, systém sa k serveru môže sám znova prihlásiť, aj na inej sieti.": "No pane or transfer uses it any more. While it is connected, the system may sign in to the server again by itself, even on another network.",
    "Nechať pripojený": "Keep Connected",
    "Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie": "Offer to eject a network disk when a pane leaves it",
    "Keď panel opustí sieťový disk a nepoužíva ho druhý panel ani prenos, appka sa spýta, či ho vysunúť. Kým je disk pripojený, systém sa k serveru môže sám znova prihlásiť, aj na inej sieti.": "When a pane leaves a network disk that neither the other pane nor a transfer uses, the app asks whether to eject it. While the disk is connected, the system may sign in to the server again by itself, even on another network.",
    "Nepýtať sa": "Don't Ask",
    "Systém nedovolil zabrániť uspaniu – počítač môže zaspať skôr, než sa naplánovaný prenos spustí.": "The system did not allow preventing sleep – the computer may go to sleep before the scheduled transfer starts.",
    "Cesta nesmie začínať pomlčkou: %s": "A path must not start with a hyphen: %s",
    "Neplatná adresa servera.": "Invalid server address.",
    "Súbory s novým riadkom v názve sa na serveri nepočítajú: %d": "Files with a line break in the name are not checked on the server: %d",
    "Názov": "Name", "Veľkosť": "Size", "Zmenené": "Modified",
    "Porovnať…": "Compare…", "Vybrať priečinok…": "Choose a folder…", "Vybrať…": "Choose…",
    "Filtrovať názvy v tomto priečinku": "Filter names in this folder",
    "Filtrovať názvy v tomto priečinku (Ctrl+F)": "Filter names in this folder (Ctrl+F)",
    "O úroveň vyššie (Backspace)": "Up one level (Backspace)",
    "Obľúbené priečinky a disky": "Favorite folders and disks",
    "Pripojiť sa k serveru alebo sieťovému priečinku": "Connect to a server or network folder",
    "/cesta alebo user@server:/cesta": "/path or user@server:/path",
    "Disky": "Disks", "Servery": "Servers",
    "Vysunúť": "Eject", "Vysúvam…": "Ejecting…", "Vysunuté: %s": "Ejected: %s",
    "Disk sa nepodarilo vysunúť": "The volume could not be ejected",
    "%s\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.": "%s\n\nUsually another application or a running transfer is still using it.",
    "Najprv skúška nanečisto": "Dry Run First",
    "Priečinok sa nepodarilo vytvoriť": "The folder could not be created",
    "Vymeniť obsah panelov": "Swap the two panes",
    "Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom": "Open the active pane's folder in the other pane",
    "Obnoviť oba panely (Ctrl+R)": "Refresh both panes (Ctrl+R)",
    "Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (Ctrl+H)":
        "Also shows files and folders whose name starts with a dot (Ctrl+H)",
    "Návod (otvorí sa v prehliadači)": "How-to guide (opens in the browser)",
    "Vytvorí priečinok v aktívnom paneli (F7)": "Creates a folder in the active pane (F7)",
    "Premenuje označenú položku v aktívnom paneli (F2 alebo Shift+F6)": "Renames the selected item in the active pane (F2 or Shift+F6)",
    "Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo Delete)":
        "Deletes the selected items in the active pane including folder contents (F8 or Delete)",
    "Skopíruje označené položky do priečinka v druhom paneli (F5)": "Copies the selected items to the folder in the other pane (F5)",
    "Presunie označené položky do priečinka v druhom paneli (F6)": "Moves the selected items to the folder in the other pane (F6)",
    "Cieľ bude presnou kópiou zdroja – čo v zdroji nie je, v cieli sa zmaže": "The destination becomes an exact copy of the source – whatever is not in the source is deleted",
    "Porovná zdroj a cieľ kontrolnými súčtami, nič nemení": "Compares the source and the destination by checksums, changes nothing",
    "Vysypať kôš": "Empty Trash", "Vysypať kôš…": "Empty Trash…", "Kôš je prázdny.": "The trash is empty.",
    "Vysypať kôš? Položky v ňom (%d) sa zmažú natrvalo.": "Empty the trash? The items in it (%d) will be deleted permanently.",
    "Vysypať": "Empty", "Kôš je vysypaný.": "The trash has been emptied.",
    "Po prenose overiť": "Verify after transfer", "Skúška nanečisto": "Dry run", "Limit": "Limit",
    "Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.":
        "Runs a second checksum pass after the transfer. When moving, the source is deleted only after verification succeeds.",
    "Nič sa nezmení, iba sa vypíše, čo by sa stalo.": "Nothing is changed; it only lists what would happen.",
    "0 = bez limitu.": "0 = no limit.",
    "Ďalšie voľby": "More options", "Archívny režim (-a)": "Archive mode (-a)",
    "Zachová práva, vlastníka a časy.": "Preserves permissions, owner and times.",
    "Naviazať na čiastočné súbory (--partial)": "Resume partial files (--partial)",
    "Kompresia (-z)": "Compression (-z)", "Užitočné pri prenose cez sieť.": "Useful when transferring over a network.",
    "Porovnávať kontrolným súčtom (--checksum)": "Compare by checksum (--checksum)",
    "Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.": "Detects changes by content instead of size and time. Slower.",
    "Rozšírené atribúty (xattr)": "Extended attributes (xattr)", "Vynechať .DS_Store": "Exclude .DS_Store",
    "Vynechať": "Exclude", "vzory oddelené čiarkou, napr. *.tmp, node_modules": "comma-separated patterns, e.g. *.tmp, node_modules",
    "Vlastné parametre": "Custom arguments", "napr. --max-size=2G": "e.g. --max-size=2G",
    "Tab prepína panely · Enter otvorí · Backspace o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať":
        "Tab switches panes · Enter opens · Backspace goes up · F4 edit · F5 copy · F6 move · F2 rename · F7 new folder · F8 delete",
    "Zobraziť alebo skryť výpis rsyncu": "Show or hide the rsync output",
    "Pripájam sa k %s…": "Connecting to %s…",
    "Pripojenie zlyhalo (kód %d).": "The connection failed (code %d).", "Nepodarilo sa pripojiť k serveru %s": "Could not connect to the server %s",
    "SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync.":
        "SSH / SFTP: browsing and transfers over rsync. Use the same details as for SFTP; the server must have rsync installed.",
    "nepovinné": "optional",
    "Limit rýchlosti": "Speed Limit", "Bez limitu": "No Limit", "Otvoriť okno s panelmi…": "Open Commander Window…",
    "Žiadne úlohy": "No transfers", "Zobrazovať ikonu v oznamovacej oblasti": "Show the icon in the system tray",
    "Zapnuté: po zatvorení okna ostane appka v oznamovacej oblasti, kde vidno aj priebeh prenosov. Vypnuté: zatvorením okna sa appka ukončí.":
        "On: after closing the window the app stays in the system tray, which also shows transfer progress. Off: closing the window quits the app.",
    "Červená": "Red", "Oranžová": "Orange", "Žltá": "Yellow", "Zelená": "Green", "Modrá": "Blue", "Fialová": "Purple",
    "Sivá": "Gray", "Bez farby": "No Color", "Farba:": "Color:", "Ikona:": "Icon:", "pôvodná": "default",
    "Pôvodná ikona": "Default Icon",
    "Kliknite na ikonu v palete alebo napíšte vlastný znak. Prázdne pole = pôvodná ikona.":
        "Click an icon in the palette or type your own character. Empty field = the original icon.",
    "Upraviť obľúbenú položku": "Edit Favorite",
    "Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.":
        "The port and key file belong to the server and user – they apply to every favorite on it. Nothing changes on the server.",
    "Mení sa len položka v obľúbených, nie priečinok na disku.": "Only the item in Favorites changes, not the folder on disk.",
    "Port je číslo od 1 do 65535. Prázdne pole znamená 22.": "The port is a number from 1 to 65535. An empty field means 22.",
    "Kľúčový súbor sa nenašiel": "Key file not found", "Chýba priečinok": "Folder missing",
    "Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…": "Enter the path to the folder or pick it with the Choose… button",
    "Priečinok sa nenašiel": "Folder not found", "Taká položka už v obľúbených je": "This item is already in Favorites",
    "Upraviť obľúbené": "Edit Favorites", "Vlastné poradie": "Custom Order", "Podľa abecedy": "Alphabetical",
    "Posunúť vyššie": "Move up", "Posunúť nižšie": "Move down", "Upraviť…": "Edit…",
    "Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč": "Changes the name, the folder and, for a server, also the address, user, port and key",
    "Odoberie položku z obľúbených": "Removes the item from Favorites", "Obnoviť predvolené…": "Restore Defaults…",
    "Exportovať…": "Export…", "Exportovať": "Export", "Importovať…": "Import…",
    "Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom": "Saves favorite folders and servers to a password-encrypted file",
    "Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)": "Adds favorites from a file made with Export… (asks for its password)",
    "Priečinky": "Folders", "Obnoviť predvolené obľúbené?": "Restore the default favorites?",
    "V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.":
        "Only Home, Desktop, Documents and Downloads will remain. All other folders and servers are removed from Favorites.",
    "Obnoviť predvolené": "Restore Defaults", "Plocha": "Desktop", "Dokumenty": "Documents", "Stiahnuté": "Downloads",
    "Počítač (/)": "Computer (/)", "Exportovať obľúbené": "Export favorites",
    "Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať.":
        "The file will hold your favorite folders and servers with their names, colors, icons, ports and key file paths. It is encrypted with the password you choose now – you will need it to import.",
    "heslo alebo číselný kód": "password or numeric code", "to isté ešte raz": "the same once more",
    "Pribaliť aj heslá k serverom uložené v peňaženke systému": "Also include server passwords stored in the system wallet",
    "Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo.":
        "A short numeric code can be guessed by trying. If the file travels over the internet or holds server passwords, use a longer password.",
    "Pokračovať": "Resume", "Heslá sa nezhodujú": "The passwords do not match",
    "Napíšte to isté heslo do oboch polí.": "Type the same password in both fields.", "Heslo je príliš krátke": "The password is too short",
    "S heslami k serverom vnútri musí mať heslo aspoň %d znakov.": "With server passwords inside, the password must have at least %d characters.",
    "Heslo alebo kód musí mať aspoň %d znakov.": "The password or code must have at least %d characters.",
    "Export sa nepodaril": "The export failed", "Obľúbené sú uložené v súbore %s": "Favorites are saved in the file %s",
    "Náhľad": "Preview", "Priečinok": "Folder", "Nastavenia": "Settings", "Nastavenia…": "Settings…",
    "Podľa systému": "System Default", "Svetlý": "Light", "Tmavý": "Dark", "Vzhľad:": "Appearance:", "Téma okna:": "Window theme:",
    "Bežný vzhľad systému": "Standard system look", "Vlastné farby": "Custom Colors",
    "Zelený terminál": "Green terminal", "Jantárový terminál": "Amber terminal", "Papier": "Paper",
    "Pozadie:": "Background:", "Súbory:": "Files:", "Priečinky:": "Folders:", "Kurzor:": "Cursor:",
    "Text v kurzore:": "Cursor text:", "Veľkosť a dátum:": "Size and date:",
    "Neproporcionálne písmo (ako v DOS-e)": "Monospaced font (as in DOS)",
    "Pred prepísaním súborov v cieli sa opýtať": "Ask before overwriting files in the destination",
    "Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.":
        "Before copying and moving, the app finds out which files already exist in the destination and differ, and asks what to do with them. With large folders on a server this takes a moment.",
    "Prenosy spúšťať po jednom (fronta)": "Run transfers one at a time (queue)",
    "Nový prenos počká, kým dobehne ten, čo práve beží. Čakajúci sa dá spustiť hneď z okna Prenosy.":
        "A new transfer waits until the running one finishes. A waiting transfer can be started right away from the Transfers window.",
    "Raz denne skontrolovať, či vyšla nová verzia": "Check once a day whether a new version is out",
    "Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov.":
        "At launch, at most once a day, the app asks GitHub for the number of the latest release. It sends nothing about you or your files (GitHub only sees your IP address, as with any page visit) and downloads nothing by itself. It is the app's only connection to anything but your servers.",
    "Pomocné nástroje…": "Helper Tools…", "Pomocné nástroje": "Helper tools", "Skontrolovať znova": "Check Again",
    "Automaticky ($VISUAL, $EDITOR, Kate…)": "Automatic ($VISUAL, $EDITOR, Kate…)", "Iná aplikácia…": "Other Application…",
    "Vyberte aplikáciu, v ktorej sa majú súbory upravovať": "Choose the application to edit files in",
    "Jazyk sa zmení pri ďalšom spustení": "The language changes at the next launch",
    "Práve beží prenos, okno sa preto teraz nepostaví nanovo.": "A transfer is running, so the window is not rebuilt now.",
    "Jadro rsynccommander": "The rsynccommander engine",
    "výpis priečinkov, archívy a prenosy – bez neho okno nič neprenesie": "folder listings, archives and transfers – without it the window transfers nothing",
    "kopírovanie, presun, zrkadlenie a overenie – jadro appky": "copy, move, mirror and verify – the core of the app",
    "funguje s obmedzeniami, odporúča sa 3.1 alebo novší": "works with limitations, 3.1 or newer is recommended",
    "pripojenie na servery (SSH / SFTP)": "connecting to servers (SSH / SFTP)",
    "archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm":
        "archives as folders: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm",
    "archívy arj a tie 7z a rar, ktoré tar neprečíta": "arj archives, and the 7z and rar ones tar cannot read",
    "heslá k serverom uložené v peňaženke systému": "server passwords stored in the system wallet",
    "pripojenie diskov SMB, AFP a NFS": "mounting SMB, AFP and NFS disks", "chýba": "missing",
    "Všetko, čo appka vie využiť, je nainštalované.": "Everything the app can make use of is installed.",
    "Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.":
        "The app works without the marked tools too, only some features will be limited. Run the commands in a terminal and then choose Check again.",
    "Dôverovať tomuto serveru?": "Trust this server?", "Áno, pripojiť": "Yes, Connect",
    "Heslo pre %s": "Password for %s", "Heslo ku kľúču": "Key passphrase", "Server %s sa pýta": "Server %s asks",
    "Uložené heslo server neprijal.": "The server did not accept the saved password.",
    "Uložiť do peňaženky systému": "Save to the system wallet",
    "Skontrolovať aktualizácie…": "Check for Updates…",
    "Aktualizácie sa nepodarilo skontrolovať": "Could not check for updates",
    "GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní.": "GitHub did not answer. Try again later or look at the releases page.",
    "Otvoriť stránku vydaní": "Open Releases Page", "Máte najnovšiu verziu": "You have the latest version",
    "Aktualizácie inštaluje Flathub": "Updates come from Flathub",
    "Máte verziu %s. Rsync Commander z Flathubu aktualizuje Discover alebo Softvér, prípadne príkaz flatpak update.":
        "You have version %s. Rsync Commander from Flathub is updated by Discover or Software, or with the command flatpak update.",
    "Rsync Commander %s je aktuálny.": "Rsync Commander %s is up to date.", "Je dostupná verzia %s": "Version %s is available",
    "Máte verziu %s. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači.":
        "You have version %s. The app downloads nothing itself – it opens the release page in the browser.",
    "Otvoriť stránku vydania": "Open Release Page", "Neskôr": "Later", "Preskočiť túto verziu": "Skip This Version",
    "Importovať miesta z FileZilly?": "Import sites from FileZilla?",
    "Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.":
        "SFTP sites are added to Favorites together with their port, user, key file and folder. rsync does not support FTP sites, so those are skipped. Nothing changes in FileZilla.",
    "Importovať aj uložené heslá do peňaženky systému": "Also import stored passwords into the system wallet",
    "Importovať": "Import", "Importovať obľúbené?": "Import favorites?",
    "Položiek v súbore: %d. Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.": "Items in the file: %d. Those you do not have yet will be added; existing items, ports, keys and passwords are not overwritten.",
    "Uložiť do peňaženky aj heslá k serverom zo súboru (%d)": "Also save the server passwords from the file to the wallet (%d)", "Pridané do obľúbených (%d): ": "Added to Favorites (%d): ",
    "Už v obľúbených, nastavenia aktualizované (%d): ": "Already in Favorites, settings updated (%d): ",
    "Heslá uložené do peňaženky: %d": "Passwords stored in the wallet: %d", "Preskočené (%d): ": "Skipped (%d): ",
    "Vo FileZille sa nenašli žiadne miesta.": "No sites were found in FileZilla.",
    "Import z FileZilly dokončený": "FileZilla import finished", "Importovať z FileZilly…": "Import from FileZilla…",
    "%s – rsync vie len SSH/SFTP": "%s – rsync only works over SSH/SFTP",
    "neplatný názov servera alebo používateľa": "invalid server or user name",
    "%s: kľúčový súbor sa nenašiel (%s)": "%s: key file not found (%s)",
    "%s: kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť":
        "%s: the key is in PuTTY format (.ppk), which ssh cannot read – it needs converting",
    "Heslá k serverom zo súboru sa neuložili – chýba secret-tool. ssh sa na ne opýta.":
        "Server passwords from the file were not stored – secret-tool is missing. ssh will ask for them.",
    "Typ:": "Type:", "SMB (Windows, NAS)": "SMB (Windows, NAS)", "Pridať do obľúbených (len SSH)": "Add to Favorites (SSH only)",
    "Vyberte súbor so súkromným kľúčom (nie .pub)": "Choose the private key file (not the .pub one)",
    "názov zdieľaného priečinka": "name of the shared folder",
    "SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí systém ako disk a nájdete ho potom v ponuke Disky.":
        "SSH / SFTP: browsing and transfers over rsync. Use the same details as for SFTP; the server must have rsync installed. SMB, AFP and NFS are mounted by the system as a disk, which you then find in the Disks menu.",
    "Správca súborov pripája disk.": "The file manager is mounting the disk.", "Pripájam disk %s…": "Mounting the disk %s…",
    "Disk sa nepodarilo pripojiť": "Could not mount the disk",
    "Disk je pripojený – nájdete ho aj v ponuke Disky.": "The disk is mounted – you also find it in the Disks menu.",
    "Disk je pripojený. Správca súborov ho otvorí; v paneloch chýba gvfs-fuse.":
        "The disk is mounted. The file manager opens it; the panes lack gvfs-fuse.",
    "Už beží iný prenos": "Another transfer is already running",
    "„%s“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.": "“%s” can start right away alongside it, or wait in the queue until what is running now has finished. Queued transfers run one at a time.",
    "Do fronty": "Queue",
    "Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)": "Don’t ask next time (can be changed in Settings)",
    "Posunúť vo fronte dopredu": "Move up in the queue",
    "Posunúť vo fronte dozadu": "Move down in the queue",
    "Opýtať sa": "Ask",
    "Zaradiť do fronty": "Add to the queue",
    "Spustiť hneď popri ňom": "Start now alongside it",
    "Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte.": "A queued transfer waits until everything that was running when you added it, and the transfers ahead of it in the queue, have finished. In the Transfers window you can start it right away or move it in the queue.",
    "Keď už beží iný prenos:": "When another transfer is already running:",
    "Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom": "Several transfers are running: which one to show in the output and in the progress row",
    "Beží prenosov: %d": "Transfers running: %d", "Spustiť hneď": "Start Now",
    "Jadro rsynccommander sa nenašlo": "The rsynccommander engine was not found",
    "Prenosy…": "Transfers…", "Prenosy": "Transfers", "Okno so zoznamom prenosov": "Window with the list of transfers",
    "Žiadne prenosy": "No transfers", "Ďalšie možnosti": "More options", "Zrušiť úlohu": "Cancel transfer",
    "Odstrániť zo zoznamu": "Remove from List", "Otvoriť log": "Open Log",
    "Ukázať cieľ v správcovi súborov": "Show Destination in File Manager",
    "Vymazať dokončené zo zoznamu": "Clear Finished Transfers", "Otvoriť priečinok s logmi": "Open Logs Folder",
    "čaká vo fronte": "queued", "zrušené": "cancelled", "Okno": "Window", "Okno s panelmi": "Commander Window",
    "Úlohy": "Jobs", "Uložiť ako úlohu…": "Save as Job…", "Spravovať úlohy…": "Manage Jobs…",
    "Pozastaviť alebo pokračovať v prenose": "Pause or Resume Transfer",
    "Uložiť ako úlohu": "Save as Job", "Obsah priečinka %s": "Contents of %s",
    "Označené položky (%d) z %s": "Selected items (%d) from %s",
    "\n→ %s\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.":
        "\n→ %s\n\nThe current options below the panes are saved too. Run the job later from the Jobs menu.",
    "Režim:": "Mode:", "Uložiť": "Save", "Úloha uložená – nájdete ju v menu Úlohy.": "Job saved – you will find it in the Jobs menu.",
    "Uložené úlohy": "Saved Jobs", "Spustiť": "Run", "Premenovať…": "Rename…", "Hotovo": "Done",
    "Premenovať úlohu": "Rename Job", "Zdroj úlohy sa nenašiel": "The job's source was not found",
    "Spustiť úlohu „%s“?": "Run the job “%s”?", "Položky (%d) z %s": "Items (%d) from %s",
    "Kopírovať ": "Copy ", "Presunúť": "Move", "Overiť": "Verify",
    "Hľadať súbory…": "Find Files…", "Hľadať súbory": "Find Files", "Hromadne premenovať…": "Batch Rename…",
    "V priečinku %s a jeho podpriečinkoch": "In %s and its subfolders",
    "časť názvu, alebo maska s * a ? (napr. *.jpg)": "part of the name, or a mask with * and ? (e.g. *.jpg)",
    "text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje": "text inside files (optional) – case does not matter",
    "Napíšte, čo hľadáte, a stlačte Enter.": "Type what you are looking for and press Enter.",
    "Prejsť na súbor": "Go to File", "Hľadám…": "Searching…", "Hľadám v obsahu súborov…": "Searching file contents…",
    "Nič sa nenašlo.": "Nothing found.", "Prvých %d výsledkov – spresnite hľadanie.": "The first %d results – refine your search.",
    "Nájdené: %d": "Found: %d",
    "Označte v aktívnom paneli položky, ktoré chcete premenovať.": "Select the items you want to rename in the active pane.",
    "Hromadné premenovanie (%d)": "Batch Rename (%d)", "Regulárny výraz": "Regular expression",
    "[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová.":
        "[N] = original name without extension, [C] = counter. E.g. “Holiday [C]” or “[N]_copy”. The extension is kept.",
    "text, ktorý sa má v názve nahradiť": "text to replace in the name", "čím (prázdne = odstrániť)": "with what (empty = remove)",
    "Bez zmeny": "Unchanged", "malé písmená": "lowercase", "VEĽKÉ PÍSMENÁ": "UPPERCASE",
    "číslic:": "digits:", "Písmená:": "Letters:", "Vybrať príklad…": "Choose an example…",
    "Vlastné príklady… (otvorí súbor v editore)": "Your Own Examples… (opens the file in an editor)",
    "Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna.":
        "Examples you write yourself are added to this menu. Changes show up the next time this window opens.",
    "[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte.":
        "[N] = original name without extension, [C] = counter. With a regular expression, $1 in the Replace field means the text from the first parentheses. The file extension does not change. You see the result in the table before you confirm anything.",
    "Príklady:": "Examples:", "Maska názvu:": "Name mask:", "Hľadať:": "Find:", "Nahradiť:": "Replace:",
    "Počítadlo od:": "Counter from:", "Pôvodný názov": "Original Name", "Nový názov": "New Name",
    "Očíslovať podľa poradia": "Number in order", "IMG_4821.jpg → Dovolenka 01.jpg": "IMG_4821.jpg → Holiday 01.jpg",
    "Názov [C]": "Name [C]", "Pridať text pred názov": "Add text before the name",
    "správa.pdf → 2026 správa.pdf": "report.pdf → 2026 report.pdf", "Text [N]": "Text [N]",
    "Pridať text za názov": "Add text after the name", "správa.pdf → správa kópia.pdf": "report.pdf → report copy.pdf",
    "[N] text": "[N] text", "Odstrániť alebo nahradiť časť názvu": "Remove or replace part of the name",
    "IMG_4821.jpg → Foto 4821.jpg": "IMG_4821.jpg → Photo 4821.jpg",
    "Podčiarkovníky a bodky na medzery": "Underscores and dots to spaces",
    "Moj.novy_subor.txt → Moj novy subor.txt": "My.new_file.txt → My new file.txt",
    "Nechať z názvu len číslo": "Keep only the number from the name", "scan_0042_final.pdf → 0042.pdf": "scan_0042_final.pdf → 0042.pdf",
    "Doplniť nulu pred jednociferné číslo": "Pad a single-digit number with a zero", "kapitola 3.txt → kapitola 03.txt": "chapter 3.txt → chapter 03.txt",
    "Všetko malými písmenami": "Everything in lowercase", "FOTKA.JPG → fotka.jpg": "PHOTO.JPG → photo.jpg",
    "Vrátiť pôvodné nastavenie": "Reset the rules", "Vyprázdni všetky polia": "Clears all fields",
    "Môj príklad: dátum na začiatok": "My example: date first",
    "prázdny názov": "empty name", "lomka v názve": "slash in the name", "rovnaký názov viackrát": "same name more than once",
    "už existuje": "already exists", "Regulárny výraz nie je platný.": "The regular expression is not valid.",
    "Názvy s problémom: %d – upravte pravidlá.": "Names with a problem: %d – adjust the rules.",
    "Zmenených názvov: %d z %d.": "Names to change: %d of %d.", "Premenúvam…": "Renaming…",
    "Premenovanie sa nedokončilo": "Renaming did not finish",
    "V schránke: %d – Ctrl+V vloží kópiu, Ctrl+Shift+V presunie": "On the clipboard: %d – Ctrl+V pastes a copy, Ctrl+Shift+V moves",
    "V schránke nie sú žiadne súbory": "There are no files on the clipboard",
    "Archív je len na čítanie – vložiť sa doň nedá": "Archives are read-only – you cannot paste into one",
    "Otvoriť": "Open", "Ukázať v správcovi súborov": "Show in File Manager",
    "Spočítať veľkosť priečinka": "Calculate Folder Size",
    "Archív je len na čítanie – položky skopírujete von cez F5": "Archives are read-only – copy items out with F5",
    "✓ „%s“ už je medzi obľúbenými": "✓ “%s” is already in Favorites",
    "Odobrať „%s“ z obľúbených": "Remove “%s” from Favorites", "Pridať „%s“ do obľúbených": "Add “%s” to Favorites",
    "Do obľúbených sa dajú pridať len priečinky": "Only folders can be added to Favorites",
    "✓ Už je medzi obľúbenými": "✓ Already in Favorites",
    "Pridať do obľúbených (%d)": "Add to Favorites (%d)", "Odobrať z obľúbených (%d)": "Remove from Favorites (%d)",
    "Odobrať z obľúbených": "Remove from Favorites", "Upraviť v editore": "Edit in Editor",
    "Veľkosť priečinkov v archíve appka nepočíta": "The app does not calculate folder sizes inside an archive",
    "Nie je tu žiadny priečinok na spočítanie": "There is no folder here to calculate",
    "Veľkosť sa nepodarilo zistiť: %s": "Could not get the size: %s",
    "filter: %d z %d": "filter: %d of %d",
    "Zavrieť kartu": "Close Tab",
    "Úpravy": "Edit", "Kopírovať": "Copy", "Vložiť": "Paste", "Presunúť sem": "Move Here", "Vybrať všetko": "Select All",
    "Panel": "Pane", "Filtrovať názvy": "Filter Names", "Zobraziť skryté súbory": "Show Hidden Files",
    "Predošlý priečinok": "Previous Folder", "Nasledujúci priečinok": "Next Folder",
    "Nová karta": "New Tab", "Ďalšia karta": "Next Tab", "Predošlá karta": "Previous Tab",
    "Zavrieť kartu alebo okno": "Close Tab or Window",
    "Porovnať priečinky…": "Compare Folders…", "Spočítať veľkosť priečinkov": "Calculate Folder Sizes",
    "Otvoriť Terminál v tomto priečinku": "Open Terminal in This Folder",
    "Aktualizovať teraz": "Update Now", "Aktualizácia": "Update", "Sťahujem Rsync Commander %s…": "Downloading Rsync Commander %s…",
    "Máte verziu %s. Aktualizovať teraz stiahne inštalátor z GitHubu, overí jeho podpis, nainštaluje ho a Rsync Commander znova spustí.":
        "You have version %s. Update now downloads the installer from GitHub, checks its signature, installs it and starts Rsync Commander again.",
    "Najprv nechajte dobehnúť prenosy": "Let the transfers finish first",
    "Počas aktualizácie sa appka zavrie a prenosy by sa prerušili.": "The app closes during the update and the transfers would be interrupted.",
    "Aktualizácia sa nepodarila": "The update failed", "Aktualizácia zlyhala: %s": "The update failed: %s",
    "Adresa aktualizácie nie je zabezpečená (https).": "The update address is not secure (https).",
    "Súbor aktualizácie je príliš veľký.": "The update file is too large.", "Aktualizácia bola zrušená.": "The update was cancelled.",
    "Aktualizáciu sa nepodarilo stiahnuť: %s": "The update could not be downloaded: %s",
    "Podpis aktualizácie nesedí – nič sa neinštaluje. Stiahnite si ju zo stránky vydania.":
        "The update signature does not match – nothing is installed. Download it from the releases page.",
    "Stiahnutý inštalátor nesedí s podpísaným kontrolným súčtom – nič sa neinštaluje.":
        "The downloaded installer does not match the signed checksum – nothing is installed.",
    "O aplikácii Rsync Commander": "About Rsync Commander", "Dvojpanelový správca súborov nad rsyncom": "Two-pane file manager over rsync",
    "Licencia MIT": "MIT license", "rsync sa nenašiel": "rsync not found",
    "Pomocník": "Help", "Návod…": "How-To Guide…", "Ukončiť Rsync Commander": "Quit Rsync Commander",
    "Súbor": "File", "Pripojiť sa k serveru…": "Connect to Server…",
    "Terminál sa nenašiel": "No terminal found",
    "Sťahujem %s zo servera…": "Downloading %s from the server…",
    "%s: otvorené v editore. Po každom uložení sa nahrá späť na server.": "%s: opened in the editor. It is uploaded back to the server after every save.",
    "Nahrávam %s na server…": "Uploading %s to the server…",
    "✓ %s nahrané na server (%s)": "✓ %s uploaded to the server (%s)",
    "✗ %s sa nepodarilo nahrať na server": "✗ %s could not be uploaded to the server",
    "Súbor sa nepodarilo stiahnuť": "The file could not be downloaded",
    "Zmeny sa nepodarilo nahrať na server": "The changes could not be uploaded to the server",
    "Súbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova.":
        "The file stays open in the editor – the upload is retried after the next save.",
    "Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.":
        "Select items in the active pane – they will be transferred to the folder in the other pane.",
    "Príkaz, ktorý by sa spustil pri kopírovaní": "The command that would run when copying",
    "Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť.":
        "Opens the selected file in a text editor. A file on a server is downloaded and uploaded back after each save.",
    "Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (Ctrl+D).":
        "Compares the folders in both panes and shows the differences. For each file you can choose whether and in which direction it is transferred (Ctrl+D).",
    "Porovnanie priečinkov": "Folder Comparison", "Vľavo: %s": "Left: %s", "Vpravo: %s": "Right: %s",
    "Smer": "Direction", "Súbor": "File", "Stav": "Status",
    "Označiť všetko": "Check All", "Zrušiť označenie": "Uncheck All", "Porovnať znova": "Compare Again",
    "Porovnať aj obsah súborov (kontrolné súčty, pomalšie)": "Also compare file contents (checksums, slower)",
    "Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny.": "Without this option files are compared by size and modification time.",
    "Synchronizovať označené": "Synchronize Checked", "Synchronizovať označené (%d)": "Synchronize Checked (%d)",
    "Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže.":
        "Space checks or unchecks the selected rows. Click an arrow to flip the direction. Nothing is deleted.",
    "Porovnávam…": "Comparing…", "Porovnanie zlyhalo: %s": "Comparison failed: %s",
    "Priečinky sa zhodujú – nie je čo prenášať.": "The folders match – nothing to transfer.",
    "Rozdielov: %d · označené doprava: %d, doľava: %d": "Differences: %d · checked to the right: %d, to the left: %d",
    " · nerozhodnuté: %d": " · undecided: %d",
    "len vľavo": "only on the left", "len vpravo": "only on the right", "novší vľavo": "newer on the left",
    "novší vľavo – prepíše sa starším": "newer on the left – will be overwritten by the older one",
    "novší vpravo": "newer on the right",
    "novší vpravo – prepíše sa starším": "newer on the right – will be overwritten by the older one",
    "líši sa, rovnaký čas": "differs, same time", "Kliknutím otočíte smer prenosu": "Click to flip the transfer direction",
    "Medzi dvoma servermi sa porovnávať nedá": "Cannot compare between two servers",
    "rsync vie pracovať len medzi týmto počítačom a serverom. V jednom z panelov otvorte lokálny priečinok.":
        "rsync only works between this computer and a server. Open a local folder in one of the panes.",
    "Oba panely ukazujú ten istý priečinok": "Both panes show the same folder",
    "V druhom paneli otvorte priečinok, s ktorým chcete porovnávať.": "Open the folder you want to compare with in the other pane.",
    "Synchronizovať": "Synchronize",
    "Port:": "Port:", "Kľúčový súbor:": "Key file:", "Názov:": "Name:",
    "nepovinné – napr. ~/.ssh/id_ed25519": "optional – e.g. ~/.ssh/id_ed25519",
    "Názov v obľúbených (nepovinné)": "Name in Favorites (optional)",
    "/var/www  (prázdne = domovský priečinok)": "/var/www  (empty = home folder)",
    "Pridať do obľúbených": "Add to Favorites", "Pripojiť": "Connect", "Zrušiť": "Cancel",
    "Neplatný server alebo používateľ": "Invalid server or user",
    "Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier.":
        "Enter the server name or address, e.g. server.example.com, and a user name without spaces.",
    "Neplatný port": "Invalid port", "Port je číslo od 1 do 65535.": "The port is a number from 1 to 65535.",
    "Kľúč je vo formáte PuTTY (.ppk)": "The key is in PuTTY format (.ppk)",
    "ssh tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nsudo apt install putty-tools\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor.":
        "ssh cannot read this format. Convert it to the OpenSSH format:\n\nsudo apt install putty-tools\nputtygen key.ppk -O private-openssh -o ~/.ssh/key\n\nand then choose the converted file.",
    "Cesta ku kľúču nesmie obsahovať úvodzovky ani spätnú lomku.": "The key path must not contain quotes or a backslash.",
    "Kľúčový súbor neexistuje": "The key file does not exist",
    "Nástroje": "Tools",
    "Kopírovať → F5": "Copy → F5", "Presunúť → F6": "Move → F6", "Zrkadliť →": "Mirror →", "Overiť →": "Verify →",
    "Nový priečinok F7": "New Folder F7", "Upraviť F4": "Edit F4", "Premenovať F2": "Rename F2", "Zmazať F8": "Delete F8",
    "Skryté súbory": "Hidden files", "Pozastaviť": "Pause", "Pokračovať": "Resume",
    "Zrušiť prenos": "Cancel Transfer", "Výpis": "Output", "Pripravené": "Ready",
    "položiek: %d": "items: %d", "označené %d z %d": "%d of %d selected", "voľné %s": "%s free",
    "archív – len na čítanie": "archive – read-only", "Načítavam…": "Loading…",
    "Priečinok sa nedá načítať: %s": "The folder can't be read: %s",
    "Obľúbené": "Favorites", "Domov": "Home", "Pridať tento priečinok do obľúbených": "Add this folder to favorites",
    "Upraviť obľúbené…": "Edit Favorites…", "Importovať obľúbené": "Import Favorites",
    "Nie je nič označené": "Nothing is selected",
    "Označte položky, ktoré chcete preniesť.": "Select the items you want to transfer.",
    "Medzi dvoma servermi sa prenášať nedá": "Can't transfer between two servers",
    "rsync vie prenášať len medzi týmto počítačom a serverom.": "rsync can only transfer between this computer and a server.",
    "Zdroje sú na rôznych serveroch. Prenášať sa dá z jedného servera na iný, nie z viacerých naraz.":
        "The sources are on different servers. You can transfer from one server to another, not from several at once.",
    "Kontrolujem spojenie servera %s so serverom %s…": "Checking the connection of server %s to server %s…",
    "Server %s sa na server %s neprihlási": "Server %s cannot log in to server %s",
    "Na serveri %s sa vytvorí kľúč ~/.ssh/rsync-commander-… bez hesla a jeho verejná časť sa pridá na server %s do ~/.ssh/authorized_keys. Pozor: kto ovládne server %s alebo získa tento kľúč, dostane sa ním aj k vášmu účtu na serveri %s. Zrušiť sa to dá v menu Súbor → Zrušiť prístup medzi servermi…":
        "A key ~/.ssh/rsync-commander-… without a passphrase will be created on server %s and its public part added to ~/.ssh/authorized_keys on server %s. Note: anyone who takes over server %s or obtains this key can also reach your account on server %s. You can undo it in the menu File → Remove access between servers…",
    "Nastaviť prístup": "Set up access",
    "Preniesť cez tento počítač": "Transfer through this computer",
    "Súbory prejdú cez tento počítač: najprv zo servera %s sem a potom na server %s.":
        "The files will pass through this computer: first from server %s to here, then to server %s.",
    "Nastavujem prístup…": "Setting up access…",
    "Nastavenie prístupu nevyšlo": "Setting up access failed",
    "Spojenie medzi servermi nejde": "The connection between the servers does not work",
    "Kontrola spojenia medzi servermi nevrátila výsledok.": "The check of the connection between the servers returned no result.",
    "Zrušiť prístup medzi servermi…": "Remove Access Between Servers…",
    "Zrušiť prístup medzi servermi": "Remove access between servers",
    "V jednom paneli otvorte server A a v druhom server B – prístup sa zruší pre prenosy z aktívneho panela (A) do druhého (B).":
        "Open server A in one pane and server B in the other – access is removed for transfers from the active pane (A) to the other (B).",
    "Zrušiť prístup servera %s k serveru %s?": "Remove access of server %s to server %s?",
    "Zmaže sa kľúč ~/.ssh/rsync-commander-… na serveri %s a jeho riadok v ~/.ssh/authorized_keys na serveri %s. Prenosy z %s na %s potom pôjdu len cez tento počítač, kým prístup znova nenastavíte.":
        "The key ~/.ssh/rsync-commander-… on server %s and its line in ~/.ssh/authorized_keys on server %s will be deleted. Transfers from %s to %s will then go only through this computer until you set up access again.",
    "Zrušiť prístup": "Remove access",
    "Prístup sa zrušil (kľúč na serveri %s aj riadok na serveri %s).": "Access removed (the key on server %s and the line on server %s).",
    "Prístup sa zrušil len čiastočne:": "Access was removed only partly:",
    "Zdroj aj cieľ sú na tom istom serveri": "The source and the destination are on the same server",
    "Archív je len na čítanie": "Archives are read-only",
    "Z archívu sa dá len kopírovať von.": "Items can only be copied out of an archive.",
    "Zdroj a cieľ sú rovnaké": "Source and destination are the same",
    "Cieľ je vnútri zdroja": "The destination is inside the source",
    "Presunúť položky (%d) do\n%s?": "Move the items (%d) to\n%s?",
    "Zrkadliť priečinok": "Mirror Folder",
    "Cieľ bude presnou kópiou zdroja:\n\n%s\n→ %s\n\nSúbory, ktoré v zdroji nie sú, sa v cieli ZMAŽÚ.":
        "The destination becomes an exact copy of the source:\n\n%s\n→ %s\n\nFiles that are not in the source will be DELETED in the destination.",
    "Zrkadliť": "Mirror",
    "V cieli už sú súbory, ktoré sa líšia (%d)": "Files already in the destination differ (%d)",
    "Prepísať": "Overwrite", "Preskočiť existujúce": "Skip Existing", "Prepísať len staršie": "Overwrite Older Only",
    "Kontrolujem cieľ…": "Checking the destination…", "Rozbaľujem z archívu…": "Extracting from the archive…",
    "Nový priečinok": "New Folder", "Názov nového priečinka:": "Name of the new folder:",
    "Premenovať": "Rename", "Nový názov:": "New name:",
    "Zmazať položky (%d)?": "Delete the items (%d)?",
    "Položky pôjdu do koša.": "The items go to the trash.",
    "Na serveri sa zmažú natrvalo:": "They are deleted permanently on the server:",
    "Zmazať": "Delete", "Nepodarilo sa": "Failed",
    "Kôš nie je k dispozícii": "The trash is not available",
    "Tieto položky sa nedajú presunúť do koša. Zmazať ich natrvalo?": "These items cannot be moved to the trash. Delete them permanently?",
    "Zmazať natrvalo": "Delete Permanently",
    "Pripojiť sa k serveru": "Connect to Server", "Server:": "Server:", "Používateľ:": "User:", "Priečinok:": "Folder:",
    "Neplatný názov servera": "Invalid server name",
    "Prenos beží": "A transfer is running", "Naozaj skončiť? Prenos sa zruší.": "Quit anyway? The transfer will be cancelled.",
    "Rozdiely": "Differences", "Prenos": "Transfer", "Čaká vo fronte: %d": "Queued: %d",
    "Jadro rsynccommander sa nenašlo": "The rsynccommander engine was not found",
    "Zostavte ho príkazom ./scripts/linux/build.sh alebo nastavte RSYNCCOMMANDER_ENGINE.":
        "Build it with ./scripts/linux/build.sh or set RSYNCCOMMANDER_ENGINE.",
    "Heslo k súboru:": "File password:", "Nesprávne heslo alebo poškodený súbor.": "Wrong password or damaged file.",
    "Pridané: %d, už ste mali: %d, preskočené: %d": "Added: %d, already present: %d, skipped: %d",
    "Heslá k serverom zo súboru sa na Linuxe neukladajú – ssh sa na ne opýta.":
        "Server passwords from the file are not stored on Linux – ssh will ask for them.",
    "Odobrať": "Remove", "Zavrieť": "Close",
    "Pomoc": "Help", "O úroveň vyššie": "Up One Level", "Obnoviť": "Refresh", "Vymeniť panely": "Swap panes",
    "Rýchle akcie": "Quick Actions", "Cloudové úložiská": "Cloud Storage", "Odoslať na server": "Send to Server", "Pripájam sa k %s…": "Connecting to %s…", "Konvertovať obrázky (%d)…": "Convert Images (%d)…",
    "Zbaliť do %s": "Compress to %s", "Zbaliť do %s (%d)": "Compress to %s (%d)", "Archív": "Archive",
    "Archív %s sa nepodarilo vytvoriť.": "The %s archive could not be created.",
    "balenie do 7z": "packing into 7z",
    "Naposledy použité ciele": "Recent destinations", "Naposledy použité ciele:": "Recent destinations:",
    "Nezobrazovať": "Don't Show", "Vymazať": "Clear", "Zabudne všetky naposledy použité ciele.": "Forgets all recently used destinations.",
    "Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá.":
        "Destinations of recent transfers in the favorites menu above the pane. Don't Show: the app does not remember them at all.",
    "Otvoriť pomocou": "Open With", "Otvoriť pomocou…": "Open With…", "%s (predvolená)": "%s (default)",
    "Vyberte aplikáciu, v ktorej sa majú súbory otvoriť": "Choose the application to open the files with",
    "Nedá sa otvoriť: %s": "Cannot open: %s",
    "Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.":
        "The server's key does not match the one ssh remembered. If you have not reinstalled or changed the server, it may be an impostor – do not connect until you have checked.",
    "Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.":
        "The server does not answer – the connection timed out. Check that it is switched on and reachable from this network (or over VPN) and that the address and port are right.",
    "Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.":
        "The server refused the connection – SSH is not running on this port, or a firewall blocks it.",
    "Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.": "The server cannot be reached – check the network connection or VPN.",
    "Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.": "The server name cannot be found – check that it is spelled correctly.",
    "Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.": "The server refused the login – check the user name, password or key.",
    "Server spojenie nečakane ukončil.": "The server closed the connection unexpectedly.",
    "Priečinok na serveri %s sa nedá načítať": "Cannot load the folder on the server %s", "Skúsiť znova": "Try Again",
    "Zrušiť všetky (%d)…": "Cancel All (%d)…", "Zrušiť všetky prenosy (%d)?": "Cancel all transfers (%d)?", "Zrušiť všetky": "Cancel All", "Nechať bežať": "Keep Running",
    "Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.":
        "Files already transferred stay in place. When you start the same transfer again, rsync skips the finished files and picks up where it left off.",
    "Súbor sa nepodarilo uložiť do „%s“.": "The file could not be saved to “%s”.",
    "Konvertovať obrázok…": "Convert Image…", "Konvertovať obrázok": "Convert Image",
    "Konvertovať obrázky (%d)": "Convert Images (%d)", "Vytvoriť PDF z označených súborov (%d)": "Create PDF from the Selected Files (%d)",
    "Na prevod dokumentov do PDF treba LibreOffice (z balíkov systému, Flatpak, Snap alebo AppImage).":
        "Converting documents to PDF needs LibreOffice (from the system packages, Flatpak, Snap or AppImage).",
    "Na prevod dokumentov do PDF chýba kancelársky balík": "No office suite for converting documents to PDF",
    "Na prevod do PDF treba %s z Microsoft Office alebo LibreOffice.": "Converting to PDF needs %s from Microsoft Office or LibreOffice.",
    "LibreOffice nainštalujete zo stránky libreoffice.org alebo príkazom:\n\nwinget install TheDocumentFoundation.LibreOffice":
        "Install LibreOffice from libreoffice.org or with:\n\nwinget install TheDocumentFoundation.LibreOffice",
    "%s je nainštalovaný, ale dokumenty do PDF bez okna prevádzať nevie.": "%s is installed, but it cannot convert documents to PDF without a window.",
    "„%s“ sa nepodarilo previesť do PDF (%s).": "“%s” could not be converted to PDF (%s).", "prevod dokumentov do PDF": "converting documents to PDF",
    "Trvalo to viac ako 5 minút.": "It took more than 5 minutes.", "Podrobnosti sú v logu: %s": "Details are in the log: %s",
    "alebo": "or", "(treba LibreOffice)": "(needs LibreOffice)",
    "(treba Microsoft Office alebo LibreOffice)": "(needs Microsoft Office or LibreOffice)",
    "dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF": "documents (docx, xlsx, pptx, odt…) in the Create PDF quick action",
    "Vytvoriť PDF": "Create PDF", "Otočiť doľava": "Rotate Left", "Otočiť doprava": "Rotate Right",
    "Pracujem…": "Working…", "Rýchla akcia sa nepodarila": "The quick action failed",
    "Nové súbory vzniknú vedľa originálov, originály ostanú.": "The new files are created next to the originals; the originals stay.",
    "Konvertovať": "Convert", "Najviac %d px na dlhšej strane": "At most %d px on the longer side",
    "Pôvodná veľkosť": "Original size", "Formát:": "Format:", "Kvalita:": "Quality:", "Veľkosť:": "Size:",
    "Pri formáte %s sa kvalita nenastavuje (ukladá sa bez strát).": "%s has no quality setting (it is saved without loss).",
    "Vysoká kvalita, väčší súbor.": "High quality, larger file.",
    "Bežná kvalita, rozdiel pri pozeraní takmer nevidno.": "Normal quality; the difference is hardly visible.",
    "Menší súbor, môže byť vidieť straty.": "Smaller file; the loss may be visible.",
    " (chýba doplnok)": " (plugin missing)",
    "„%s“ sa nedá otvoriť ako obrázok.": "“%s” cannot be opened as an image.",
    " Pre HEIC nainštalujte balík libheif-examples alebo kimageformat-plugins.":
        " For HEIC install the libheif-examples or kimageformat-plugins package.",
    "„%s“ sa nepodarilo previesť.": "“%s” could not be converted.",
    "Na spájanie PDF treba pdfunite (balík poppler-utils) alebo qpdf.": "Combining PDFs needs pdfunite (the poppler-utils package) or qpdf.",
    "PDF sa nepodarilo zapísať do „%s“.": "The PDF could not be written to “%s”.",
    "Na serveri „%s“ nie je rsync": "rsync is not installed on “%s”",
    "Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH.":
        "Mirroring and verifying need rsync on the server too. Install it there (e.g. sudo apt install rsync), or just copy the files – copying and moving also work over SSH.",
    "Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.":
        "The files can also be transferred over SSH (packed with tar and unpacked on the other side). Unlike rsync, everything is transferred, not just the changes, files with the same name in the destination are overwritten, and the transfer is not verified with checksums.",
    "\n\nZdroj sa zmaže hneď po úspešnom prenose.": "\n\nThe source is deleted right after a successful transfer.",
    "Presunúť cez SSH": "Move over SSH", "Kopírovať cez SSH": "Copy over SSH", "Disk": "Disk",
    "Windows tento typ disku nepripája": "Windows does not mount this kind of share",
    "Na Windowse sa dajú pripojiť zdieľané priečinky SMB (Windows, NAS). Pre AFP alebo NFS použite SSH.":
        "On Windows you can connect SMB shares (Windows, NAS). For AFP or NFS use SSH.",
    "Chýba zdieľaný priečinok": "The shared folder is missing",
    "preinštalujte Rsync Commander": "reinstall Rsync Commander",
    "súčasť Windows 10 (1803) a novších": "part of Windows 10 (1803) and later",
    "Zadajte názov zdieľaného priečinka na serveri, napr. data.": "Enter the name of the shared folder on the server, e.g. data.",
    "Na %s treba balík %s": "%s needs the package %s", "Nainštalujte ho v Termináli:\n\n%s": "Install it in a terminal:\n\n%s",
    "Nainštalovať ho teraz? Systém si vypýta heslo správcu.": "Install it now? The system will ask for the administrator password.",
    "Nainštalovať": "Install", "Inštalácia sa nepodarila": "The installation failed",
    "Skúste to v Termináli:\n\n%s": "Try it in a terminal:\n\n%s", " (doinštaluje sa)": " (will be installed)", " (Windows ho uložiť nevie)": " (Windows cannot save it)",
    "Fotky HEIC Windows otvorí až s rozšíreniami z Microsoft Store": "Windows opens HEIC photos only with extensions from the Microsoft Store",
    "Nainštalujte „HEIF Image Extensions“ a „HEVC Video Extensions“ (to druhé môže byť v Store platené). Potom kliknite na Skúsiť znova.":
        "Install “HEIF Image Extensions” and “HEVC Video Extensions” (the latter may be paid in the Store). Then click Try Again.",
    "Otvoriť Microsoft Store": "Open Microsoft Store",
    "Otočiť fotku HEIC sa na Windowse nedá – Windows vie HEIC len čítať. Previesť ju do JPEG sa dá.":
        "A HEIC photo cannot be rotated on Windows – Windows can only read HEIC. Converting it to JPEG works.",
    " Pre HEIC nainštalujte z Microsoft Store rozšírenia HEIF Image Extensions a HEVC Video Extensions.":
        " For HEIC install HEIF Image Extensions and HEVC Video Extensions from the Microsoft Store.",
    "fotky HEIC v rýchlych akciách (konverzia do JPEG, PNG a PDF; na Windowse len čítanie)":
        "HEIC photos in quick actions (convert to JPEG, PNG and PDF; read only on Windows)",
    "rozšírenia Windowsu": "Windows extensions",
    "otvorenie obrázkov HEIC": "Opening HEIC images", "ukladanie do formátu HEIC": "Saving as HEIC",
    "spájanie súborov PDF": "Combining PDF files", "úpravu obrázkov HEIC": "Editing HEIC images",
    "všetky funkcie appky": "All features of the app", "Nainštalovať chýbajúce": "Install Missing",
    "fotky HEIC v rýchlych akciách (konverzia, otočenie, PDF)": "HEIC photos in quick actions (convert, rotate, PDF)",
    "spájanie súborov PDF v rýchlej akcii Vytvoriť PDF": "combining PDF files in the Create PDF quick action",
    "Máte verziu %s. Aktualizovať teraz ju nainštaluje cez apt z repozitára Rsync Commandera (systém si vypýta heslo správcu) a appku znova spustí. Ostatné balíky sa nemenia.":
        "You have version %s. Update Now installs it through apt from the Rsync Commander repository (the system asks for the administrator password) and restarts the app. No other packages are changed.",
    "Aktualizujem Rsync Commander na verziu %s cez apt…": "Updating Rsync Commander to version %s through apt…",
    "Nová verzia ešte nie je v repozitári": "The New Version Is Not in the Repository Yet",
    "apt zatiaľ nenašiel novšiu verziu než %s. Repozitár sa obnovuje spolu s vydaním, skúste to o chvíľu znova.":
        "apt has not found a version newer than %s yet. The repository is refreshed together with the release; try again in a while.",
    "Rsync Commander %s je nainštalovaný": "Rsync Commander %s Is Installed",
    "Nová verzia sa použije po opätovnom spustení.": "The new version is used after a restart.",
    "Súbor v cieli už je": "The file already exists in the destination",
    "„%s“ v cieli už je  (%d z %d)": "“%s” already exists in the destination  (%d of %d)",
    "„%s“ v cieli už je": "“%s” already exists in the destination",
    "V cieli:   %s": "Destination:   %s",
    "Zdroj:     %s": "Source:        %s",
    "Použiť pre všetky ostatné (%d)": "Apply to all the rest (%d)",
    "Zruší celý prenos, nič sa neprenesie": "Cancels the whole transfer, nothing is transferred",
    "Prenos zrušený – nič sa nezmenilo.": "Transfer cancelled – nothing was changed.",
    "Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil.": "The skipped files cannot be left out of the transfer – the transfer did not start.",
    "V cieli už všetko je": "Everything is already in the destination",
    "Všetky súbory z výberu sú v cieli „%s“ s rovnakou veľkosťou aj časom zmeny, preto sa nič nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte ho overiť kontrolnými súčtami.": "All files from the selection are in the destination “%s” with the same size and modification time, so nothing is copied and there is nothing to overwrite.\n\nIf you want to be sure the contents match too, verify them with checksums.",
    "Overiť obsah": "Verify Contents",
    "Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá.":
        "After the transfer, source and destination are compared with checksums. With large files this takes a while.",
    "Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami).":
        "Source and destination match after the transfer (verified with checksums).",
    "V cieli už všetko je – nebolo čo kopírovať.": "Everything is already in the destination – there was nothing to copy.",
    "Preskočiť": "Skip",
    "líši sa": "differs",
    "Ešte beží verzia %s spustená pred aktualizáciou. Nová sa použije po opätovnom spustení.": "Version %s, started before the update, is still running. The new version is used after a restart.",
    "Spustiť znova": "Restart",
    "V sieti…": "Nearby…",
    "Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)": "Finds computers on the local network that announce SSH or file sharing (Bonjour / mDNS)",
    "V sieti sa nič nenašlo (SSH, SMB)": "Nothing found on the network (SSH, SMB)",
    "Aj všetko v označených priečinkoch": "Also everything inside the selected folders",
    "Atribúty sa menia na tomto počítači": "Attributes Are Changed on This Computer",
    "Dátum zmeny:": "Date modified:",
    "Len na čítanie:": "Read-only:",
    "Nastaviť na:": "Set to:",
    "Nemeniť": "Keep",
    "Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty.": "Select the files or folders whose date or attributes you want to change.",
    "Podľa EXIF (dátum fotenia)": "From EXIF (date taken)",
    "Použiť": "Apply",
    "Skrytý:": "Hidden:",
    "Spustiteľný:": "Executable:",
    "Teraz": "Now",
    "Vypnúť": "Turn Off",
    "Zapnúť": "Turn On",
    "Zmenené: %d": "Changed: %d",
    "Zmeniť dátum a atribúty": "Change Date and Attributes",
    "Zmeniť dátum a atribúty…": "Change Date and Attributes…",
    "bez dátumu v EXIF: %d": "without an EXIF date: %d",
    "nepodarilo sa: %d (napr. %s)": "failed: %d (e.g. %s)",
    "V priečinku je podpriečinok s menom „%s“ – zvoľte iný názov.": "There is a subfolder named “%s” in the folder – choose another name.",
    "Adresa „%s“ sa nenašla.": "The address “%s” was not found.",
    "Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.": "For uploading firmware or a configuration to a switch, router, phone etc. and downloading a file from it. TFTP has no password and no encryption – use it only on your local network.",
    "Názov v zariadení:": "Name on the device:",
    "Odosielam…": "Sending…",
    "Odoslať": "Send",
    "Odoslať súbor do zariadenia": "Send a File to the Device",
    "Odošle sa: %s": "Will send: %s",
    "Prenos bol zrušený.": "The transfer was cancelled.",
    "Prepísať ho súborom zo zariadenia?": "Replace it with the file from the device?",
    "Smer:": "Direction:",
    "Stiahnuť": "Get",
    "Stiahnuť súbor zo zariadenia": "Get a File from the Device",
    "Súbor je pre TFTP priveľký.": "The file is too large for TFTP.",
    "Súbor sa nedá prečítať.": "The file cannot be read.",
    "Súbor sa nedá zapísať.": "The file cannot be written.",
    "Sťahujem…": "Downloading…",
    "TFTP pracuje s priečinkom na tomto počítači": "TFTP Works with a Folder on This Computer",
    "TFTP – zariadenie v sieti": "TFTP – Network Device",
    "TFTP – zariadenie v sieti…": "TFTP – Network Device…",
    "Uloží sa do: %s": "Will save to: %s",
    "Zadajte adresu zariadenia, napr. 192.168.1.1.": "Enter the device's address, e.g. 192.168.1.1.",
    "Zadajte názov súboru v zariadení.": "Enter the file name on the device.",
    "Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall.": "The device does not answer. Check the address, that a TFTP server runs on it (UDP port 69) and that no firewall blocks it.",
    "Zariadenie odmietlo prenos: %s": "The device refused the transfer: %s",
    "Zariadenie:": "Device:",
    "napr. firmware.bin": "e.g. firmware.bin",
    "prístup odmietnutý": "access denied",
    "súbor sa nenašiel": "file not found",
    "súbor už existuje": "the file already exists",
    "zariadeniu došlo miesto": "the device is out of space",
    "„%s“ už v priečinku je": "“%s” Is Already in the Folder",
    "✓ Odoslané.": "✓ Sent.",
    "✓ Stiahnuté do „%s“.": "✓ Saved to “%s”.",
    "Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova.": "At least one file of each group has to stay. Unmark it and try again.",
    "Do koša sa nepodarilo presunúť: %d": "Could not move to the Trash: %d",
    "Duplicity sa hľadajú na tomto počítači": "Duplicates Are Searched on This Computer",
    "Hľadať duplicity": "Find Duplicates",
    "Hľadať duplicity…": "Find Duplicates…",
    "Otvorte v paneli priečinok na disku.": "Open a folder on your disk in the pane.",
    "Označiť všetky okrem najstaršieho": "Mark All but the Oldest",
    "Porovnávam obsah: %d z %d": "Comparing contents: %d of %d",
    "Prechádzam súbory: %d": "Scanning files: %d",
    "Presunúť označené súbory (%d) do koša?": "Move the marked files (%d) to the Trash?",
    "Presunúť do koša": "Move to Trash",
    "Presunúť označené do koša…": "Move Marked to Trash…",
    "Rovnaký obsah v priečinku %s a jeho podpriečinkoch": "Identical content in %s and its subfolders",
    "Skupín: %d, navyše zaberajú %s": "Groups: %d, wasting %s",
    "Ukázať v paneli": "Show in Pane",
    "V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál).": "In every group the oldest file (usually the original) stays unmarked.",
    "V niektorej skupine sú označené všetky súbory": "All Files Are Marked in Some Group",
    "Z koša ich ešte môžete vrátiť.": "You can still restore them from the Trash.",
    "označené: %d (%s)": "marked: %d (%s)",
    "Žiadne duplicity sa nenašli.": "No duplicates found.",
    "(výpis je skrátený)": "(output truncated)",
    "Jeden súbor je začiatkom druhého, druhý je dlhší.": "One file is the beginning of the other; the other one is longer.",
    "Ktoré súbory porovnať?": "Which Files to Compare?",
    "Otvoriť v…": "Open In…",
    "Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli).": "Select two files in one pane, or a file in each pane (or a file with the same name in the other pane).",
    "Porovnať s druhým panelom": "Compare with the Other Pane",
    "Porovnať sa dajú súbory na tomto počítači": "Only Files on This Computer Can Be Compared",
    "Porovnať súbory": "Compare Files",
    "Porovnať súbory…": "Compare Files…",
    "Porovnať tieto dva súbory": "Compare These Two Files",
    "Riadky navyše: %d, chýbajúce: %d": "Lines added: %d, removed: %d",
    "Súbor „%s“ je na porovnanie priveľký (viac ako 50 MB).": "“%s” is too large to compare (over 50 MB).",
    "Súbor „%s“ sa nedá prečítať.": "“%s” cannot be read.",
    "Súbory sa líšia: %s": "The files differ: %s",
    "Súbory zo servera alebo z archívu najprv skopírujte na disk.": "Copy files from a server or an archive to your disk first.",
    "prvý rozdiel je na bajte %s": "the first difference is at byte %s",
    "✓ Súbory sú rovnaké.": "✓ The files are identical.",
    "Súbory (%d): %s%s": "Files (%d): %s%s",
    "%s nevie prevziať otázku z odkazu.": "%s cannot take a question from a link.",
    "%s nie je nainštalovaný. Návod: %s": "%s is not installed. How to install: %s",
    "AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo Nástroje → Otvoriť AI agenta v tomto priečinku). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API.": "An AI agent works with the files in the folder directly: it can read, edit, rename or sort them – and asks before doing anything. It starts in Terminal via right-click → AI → Open AI Agent in This Folder (or Tools → Open AI Agent in This Folder). Install it once following the link; Claude Code needs a Claude subscription or an API account.",
    "AI agent v Termináli": "AI Agent in Terminal",
    "AI v prehliadači": "AI in the Browser",
    "Agent:": "Agent:",
    "Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby.": "How: select files → right-click → AI → Ask AI… Pick a ready-made question (summary, translation, proofreading, describe a picture …) or write your own. Sign in to the service in your browser as usual.",
    "Appka Claude": "Claude App",
    "Claude otvárať v appke Claude (ak je nainštalovaná)": "Open Claude in the Claude app (when installed)",
    "Dokumentácia": "Documentation",
    "Hotová otázka…": "Ready-made question…",
    "Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky.": "For example a company ChatGPT or another service at its own address (https only). {prompt} is replaced with the question; without it the question goes to the clipboard.",
    "Nastavenia AI…": "AI Settings…",
    "Navrhni výstižnejšie názvy týchto súborov.": "Suggest more fitting names for these files.",
    "Nie je nainštalovaný.": "Not installed.",
    "Návod na inštaláciu": "Installation Guide",
    "Otvoriť %s": "Open %s",
    "Otvoriť AI agenta v tomto priečinku": "Open AI Agent in This Folder",
    "Otvoriť v appke Claude": "Open in the Claude App",
    "Otvorí sa %s s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.": "%s opens with your question and the contents of the files. You will see it and can edit it before sending.",
    "Otvorí sa %s s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.": "%s opens with your question. The files will be on the clipboard – paste them in the AI window (⌘V) or drag them there from the pane. You send it yourself.",
    "Otvorí sa %s. Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.": "%s opens. The files will be on the clipboard – paste them (⌘V) or drag them there from the pane.",
    "Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).": "The question and the contents of the files will be on the clipboard – paste them in the AI window (⌘V).",
    "Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela.": "The question will be on the clipboard – paste it (⌘V) and drag the files there from the pane.",
    "Otázka je na odkaz pridlhá.": "The question is too long for a link.",
    "Popíš, čo je na obrázku.": "Describe what is in the picture.",
    "Predvolená služba:": "Default service:",
    "Prelož do slovenčiny.": "Translate into English.",
    "Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT alebo Gemini. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.": "Rsync Commander can hand files to the AI you already use – Claude, ChatGPT or Gemini. No key and no setup needed: the app opens the service in your browser (or in the Claude app) with your question and puts the files on the clipboard, so you paste them (⌘V) or drag them from the pane. It sends nothing by itself – you decide in the AI window.",
    "Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT, Gemini alebo Copilot. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.": "Rsync Commander can hand files to the AI you already use – Claude, ChatGPT, Gemini or Copilot. No key and no setup needed: the app opens the service in your browser (or in the Claude app) with your question and puts the files on the clipboard, so you paste them (⌘V) or drag them from the pane. It sends nothing by itself – you decide in the AI window.",
    "Skontroluj gramatiku a chyby a navrhni opravy.": "Check the grammar and mistakes and suggest fixes.",
    "Služba:": "Service:",
    "Spýtať sa AI": "Ask AI",
    "Spýtať sa AI na označené súbory (%d)…": "Ask AI About the Selected Files (%d)…",
    "Spýtať sa AI…": "Ask AI…",
    "Vlastná adresa": "Custom Address",
    "Vlastná adresa:": "Custom address:",
    "Vložiť obsah textových súborov priamo do otázky": "Put the contents of the text files right into the question",
    "Vysvetli, čo robí tento kód alebo skript.": "Explain what this code or script does.",
    "Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky.": "Extract the important data (dates, amounts, names) into a table.",
    "Všeobecné": "General",
    "Zhrň obsah v niekoľkých bodoch.": "Summarize the content in a few bullet points.",
    "Zobrazovať AI v menu po pravom kliku": "Show AI in the right-click menu",
    "Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT).": "Whatever you put into an AI is processed by that service under its terms. Send sensitive and company files only where you are allowed to (e.g. your company ChatGPT).",
    "Čo má AI so súbormi urobiť?": "What should the AI do with the files?",
    "✓ Nainštalovaný: %s": "✓ Installed: %s",
    "%s sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512.": "%s cannot be computed on a server – choose SHA-256, SHA-1, MD5 or SHA-512.",
    "Algoritmus:": "Algorithm:",
    "Hotovo. Na porovnanie vložte očakávaný súčet.": "Done. Paste the expected checksum to compare.",
    "Hotovo, súborov: %d.": "Done, files: %d.",
    "Hľadať na VirusTotal": "Look Up on VirusTotal",
    "Kontrolné súčty": "Checksums",
    "Kontrolné súčty…": "Checksums…",
    "Kontrolný súčet": "Checksum",
    "Na serveri sa počítajú len súbory": "Only Files Are Checked on a Server",
    "Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené": "Reads a checksum file (SHA256SUMS, file.iso.sha256 …) and verifies the files listed in it",
    "Nie sú označené žiadne súbory": "No Files Selected",
    "Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela.": "Opens the scan result for the file's checksum in the browser. The file itself is not uploaded anywhere.",
    "Overiť kontrolné súčty…": "Verify Checksums…",
    "Overiť podľa súboru…": "Verify from File…",
    "Označte súbory – priečinky na serveri sa neprechádzajú.": "Select files – folders on a server are not scanned.",
    "Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS).": "Select the files to checksum, or a checksum file (e.g. SHA256SUMS).",
    "Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie": "Expected checksum – paste it e.g. from the download page",
    "Porovnať s:": "Compare with:",
    "Počítam %d z %d…": "Computing %d of %d…",
    "Počítam na serveri…": "Computing on the server…",
    "Počítam…": "Computing…",
    "Súbor so súčtami musí byť v priečinku panela.": "The checksum file must be in the pane's folder.",
    "Súčet je v schránke.": "The checksum is on the clipboard.",
    "Súčty sú v schránke (%d).": "The checksums are on the clipboard (%d).",
    "Súčty sú zo súboru „%s“": "Checksums come from “%s”",
    "Uložené do „%s“.": "Saved to “%s”.",
    "Uložiť…": "Save…",
    "Uloží súčty do súboru, ktorý prečíta aj sha256sum -c": "Saves the checksums to a file that sha256sum -c can read",
    "V priečinku %s": "In the folder %s",
    "V súbore „%s“ sa nenašli žiadne súčty.": "No checksums were found in “%s”.",
    "Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)": "Choose a checksum file (SHA256SUMS, file.iso.sha256 …)",
    "Výsledok": "Result",
    "chýba alebo sa nedá prečítať": "missing or cannot be read",
    "nedá sa prečítať": "cannot be read",
    "nedá sa prečítať: %d": "unreadable: %d",
    "nezhoduje sa: %d": "mismatch: %d",
    "očakávaný: ": "expected: ",
    "zhoduje sa: %d": "match: %d",
    "Žiadne súbory.": "No files.",
    "✓ Súčet sa zhoduje.": "✓ The checksum matches.",
    "✓ Všetky súčty sa zhodujú (%d).": "✓ All checksums match (%d).",
    "✓ zhoduje sa": "✓ matches",
    "✗ nezhoduje sa": "✗ does not match",
    
    "(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)":
        "(The answer is cut off – it reached the maximum length.)",
    "(bez otázky)":
        "(no question)",
    "AI navrhla názvy (%s) – skontrolujte ich v tabuľke a potom Premenovať.":
        "The AI suggested names (%s) – check them in the table, then Rename.",
    "AI odmietla na túto otázku odpovedať.":
        "The AI declined to answer this request.",
    "AI s vlastným kľúčom":
        "AI with Your Own Key",
    "AI vrátila prázdnu odpoveď.":
        "The AI returned an empty answer.",
    "AI číta len súbory na tomto počítači.":
        "The AI reads only files on this computer.",
    "AI číta súbory %s–%s z %s…":
        "The AI is reading files %s–%s of %s…",
    "AI:":
        "AI:",
    "Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť).":
        "The server address must start with https:// (http:// only for this computer or the local network).",
    "Kde získať kľúč":
        "Where to get a key",
    "Kľúč nebol prijatý (%s). Skontrolujte ho v Nastaveniach → AI s kľúčom.":
        "The key was not accepted (%s). Check it in Settings → AI with Key.",
    "Kľúč netreba (len ak ho server vyžaduje).":
        "No key needed (only if the server requires one).",
    "Kľúč sa nepodarilo uložiť (%s).":
        "The key could not be stored (%s).",
    "Kľúč sa nepodarilo uložiť – chýba secret-tool (sudo apt install libsecret-tools).":
        "The key could not be stored – secret-tool is missing (sudo apt install libsecret-tools).",
    "Kľúč zatiaľ nie je uložený.":
        "No key stored yet.",
    "Kľúč:":
        "Key:",
    "Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.":
        "Model or address not found (404). Check the model in Settings.",
    "Model:":
        "Model:",
    "Modelov: %s. Vyberte jeden zo zoznamu.":
        "Models: %s. Choose one from the list.",
    "Najprv vyberte model.":
        "Choose a model first.",
    "Navrhnúť názvy cez AI":
        "Suggest Names with AI",
    "Navrhnúť názvy cez AI…":
        "Suggest Names with AI…",
    "Načítať zoznam":
        "Load List",
    "Neodošle sa: %s":
        "Not sent: %s",
    "Nepodarilo sa.":
        "Failed.",
    "Obsah označených súborov sa odošle do %s; AI navrhne názvy a vy ich v tabuľke skontrolujete.":
        "The content of the selected files is sent to %s; the AI suggests names and you check them in the table.",
    "Odošle sa len otázka do %s.":
        "Only the question is sent to %s.",
    "Odošle sa otázka a %s súb. (%s) do %s.":
        "The question and %s file(s) (%s) are sent to %s.",
    "Odpoveď AI":
        "AI Answer",
    "Odpoveď priamo tu (API kľúč)…":
        "Answer Right Here (API Key)…",
    "Odpoveď sa ukáže v novom okne.":
        "The answer appears in a new window.",
    "Odpoveď servera sa nedá prečítať.":
        "The server's answer cannot be read.",
    "Odpoveď tu – %s (API)":
        "Answer Here – %s (API)",
    "Odstrániť":
        "Remove",
    "Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).":
        "Ollama: install it, download a model (e.g. ollama pull gemma3) and click Load List. Only vision models can read images.",
    "PDF je väčšie ako 20 MB":
        "PDF is larger than 20 MB",
    "PDF tento server nečíta":
        "this server does not read PDF",
    "Pýtam sa %s…":
        "Asking %s…",
    "S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je bezpečne uložený v systéme (%s). Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu.":
        "With your own API key the AI answers right in the app: it summarizes or translates the selected files, describes images and suggests file names by content (Batch Rename → Suggest Names with AI). You pay the service for what you use; the key is stored securely by the system (%s). Before anything is sent, the app shows which files go where.",
    "Služba nevrátila žiadne modely.":
        "The service returned no models.",
    "Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.":
        "The service refused because of a rate limit or used-up credit (429). Try later or check your account.",
    "Spojenie so službou zlyhalo: %s":
        "Connection to the service failed: %s",
    "Správca poverení Windowsu":
        "Windows Credential Manager",
    "Stiahnuť Ollama":
        "Download Ollama",
    "Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete.":
        "Files are sent only when you click Send, and only to the chosen service's address. An own server (e.g. Ollama on this computer) keeps the files at home. Send sensitive and company files only where you are allowed to.",
    "Treba vlastný API kľúč: Nastavenia → AI s kľúčom.":
        "Needs your own API key: Settings → AI with Key.",
    "Vlastný server (Ollama, LM Studio …)":
        "Own server (Ollama, LM Studio …)",
    "Vyskúšať":
        "Test",
    "Zapnúť AI priamo v appke (cez API)":
        "Turn on AI right in the app (via API)",
    "Zastavené.":
        "Stopped.",
    "Zastaviť":
        "Stop",
    "nie je súbor":
        "not a file",
    "obrázok sa nedá prečítať":
        "image cannot be read",
    "peňaženka systému cez secret-tool":
        "system keyring via secret-tool",
    "pokyny pre AI, napr. dátum na začiatok (nepovinné)":
        "instructions for the AI, e.g. date first (optional)",
    "spolu viac ako 30 MB":
        "more than 30 MB in total",
    "tento typ súboru AI neprečíta":
        "AI cannot read this file type",
    "vlastný server":
        "own server",
    "vložte kľúč":
        "paste the key",
    "Čakám na odpoveď…":
        "Waiting for the answer…",
    "✓ Funguje. Odpoveď: %s":
        "✓ Works. Answer: %s",
    "✓ Kľúč je uložený (%s).":
        "✓ The key is stored (%s).",
    "Adresa:": "Address:",
    "Vysvetliť chybu: %s": "Explain the Error: %s",
    "Odošle sa len text chyby do %s.": "Only the error text is sent to %s.",
    "Odoslané:": "Sent:",
    "Vysvetliť cez AI": "Explain with AI",
    "Rozpoznať text (%s)": "Recognize Text (%s)",
    "Rozpoznať text": "Recognize Text",
    "V súboroch sa nenašiel žiadny text: %s": "No text was found in the files: %s",
    "„%s“ sa nedá otvoriť.": "“%s” cannot be opened.",
    "Na rozpoznanie textu treba tesseract: sudo apt install tesseract-ocr tesseract-ocr-slk": "Recognizing text needs tesseract: sudo apt install tesseract-ocr tesseract-ocr-slk",
    "Windows nemá nainštalované rozpoznávanie textu pre jazyk systému (Nastavenia → Čas a jazyk → Jazyk).": "Windows has no text recognition installed for the system language (Settings → Time & language → Language).",
    "Rozpoznanie textu zlyhalo: %s": "Text recognition failed: %s",
    "Na čítanie PDF treba poppler-utils: sudo apt install poppler-utils": "Reading PDF needs poppler-utils: sudo apt install poppler-utils",
    "(treba tesseract)": "(needs tesseract)",
    "rýchla akcia Rozpoznať text (OCR obrázkov a skenov PDF)": "the Recognize Text quick action (OCR of images and scanned PDFs)",
    "Čo zaberá miesto…": "What Takes Up Space…",
    "Čo zaberá miesto": "What Takes Up Space",
    "Veľkosti sa v archíve nepočítajú": "Sizes are not computed inside an archive",
    "Otvorte v paneli priečinok na disku alebo na serveri.": "Open a folder on a disk or a server in the pane.",
    "Presunúť do koša…": "Move to Trash…",
    "Počítam veľkosti…": "Computing sizes…",
    "Priečinok je prázdny alebo sa nedá prečítať.": "The folder is empty or cannot be read.",
    "Spolu %s · položiek: %s": "Total %s · items: %s",
    "Presunúť „%s“ do koša?": "Move “%s” to the Trash?",
    "Uvoľní sa približne %s, keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.": "About %s is freed once you empty the Trash. You can still restore them from the Trash.",
    "Do koša sa nepodarilo presunúť: %s": "Could not move to the Trash: %s",
    "odkaz na iný súbor": "a link to another file",
    "Odoslať obsah položiek (%s) do %s?": "Send the content of the items (%s) to %s?",
    "AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte.": "The AI reads text files (up to 200 kB), images (scaled down) and PDFs and suggests names. Folders, links and other files are not sent. Nothing is renamed until you confirm.",
    "AI agent sa spúšťa v priečinku na tomto počítači": "The AI Agent Runs in a Folder on This Computer",
    "AI funguje so súbormi na tomto počítači": "AI Works with Files on This Computer",
    "AI s kľúčom": "AI with Key",
    "Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou.": "If the file gets into the wrong hands, such a password can be guessed by trying. Safer is at least 12 characters with lower and upper case letters, digits and other characters, or several random words in a row.",
    "Heslo je slabé": "The password is weak",
    "Je to program alebo skript. Ak mu dôverujete, najprv ho z archívu skopírujte do priečinka.": "It is a program or a script. If you trust it, copy it out of the archive into a folder first.",
    "Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný.": "On a server start it yourself in Terminal (Tools → Open Terminal in This Folder) if it is installed there.",
    "Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.": "On the server this is a link or a special file, not a regular file.",
    "Na tomto serveri sa súčty počítať nedajú": "Checksums cannot be computed on this server",
    "Nenašiel sa textový editor. Vyberte ho v Nastaveniach: %s": "No text editor was found. Choose one in Settings: %s",
    "Niektorý z nových názvov už v priečinku existuje.": "One of the new names already exists in the folder.",
    "Odstrániť a spustiť novú": "Remove and Start the New One",
    "Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (Nástroje → Otvoriť AI agenta v tomto priečinku).": "Select the files the AI should work with. Folders cannot be put into an AI – for a whole folder use the AI agent (Tools → Open AI Agent in This Folder).",
    "Použiť aj tak": "Use Anyway",
    "Presunúť položky (%d) do koša?": "Move the items (%d) to the Trash?",
    "Príkazový riadok (cmd)": "Command Prompt (cmd)",
    "Rozpoznať text (%d)": "Recognize Text (%d)",
    "Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz.": "The server is connected directly over rsync, without ssh, so no command can run on it.",
    "Server neodpovedal včas.": "The server did not answer in time.",
    "Spustená je staršia ručná inštalácia (verzia %s)": "An older manual installation is running (version %s)",
    "Súbor sa nepodarilo otvoriť": "The file could not be opened",
    "Teraz nie": "Not Now",
    "Terminál:": "Terminal:",
    "V editore je otvorený súbor zo servera, okno sa preto teraz nepostaví nanovo.": "A file from a server is open in the editor, so the window is not rebuilt now.",
    "V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“.": "The AI agent and “Open Terminal in This Folder” open in it.",
    "Z balíka (apt) je nainštalovaná verzia %s, menu aplikácií však spúšťa ručnú kópiu z ~/.local, ktorú apt neaktualizuje. Odstrániť ručnú kópiu a spustiť verziu z balíka? Nastavenia a obľúbené ostanú.": "Version %s is installed from the package (apt), but the application menu starts a manual copy from ~/.local that apt does not update. Remove the manual copy and start the packaged version? Settings and favorites stay.",
    "Zmeniť heslo": "Change Password",
    "znak, ktorý Windows v názve nedovolí": "a character Windows does not allow in names",
    "Prenos zlyhal": "Transfer Failed",
    "„%s“ sa z archívu nespúšťa": "“%s” is not run from an archive",
    # Sériová konzola
    "Sériová konzola…": "Serial Console…",
    "Sériová konzola": "Serial Console",
    "USB sériový port": "USB serial port",
    "Sériový port": "Serial port",
    "Port používa iný program (napr. už otvorená konzola).": "Another program is using the port (for example a console that is already open).",
    "K portu nemáte prístup. Pridajte sa do skupiny %s a znova sa prihláste:\n\nsudo usermod -aG %s $USER": "You have no access to the port. Add yourself to the %s group and log in again:\n\nsudo usermod -aG %s $USER",
    "Koniec: Ctrl-T, potom Q. Break (napr. obnova hesla): Ctrl-T, potom B.": "Quit: Ctrl-T, then Q. Break (e.g. password recovery): Ctrl-T, then B.",
    "Koniec: Ctrl-A, potom Ctrl-X. Break (napr. obnova hesla): Ctrl-A, potom Ctrl-\\.": "Quit: Ctrl-A, then Ctrl-X. Break (e.g. password recovery): Ctrl-A, then Ctrl-\\.",
    "Koniec: Ctrl-A, potom X. Break (napr. obnova hesla): Ctrl-A, potom F.": "Quit: Ctrl-A, then X. Break (e.g. password recovery): Ctrl-A, then F.",
    "Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.": "Quit: Ctrl-A, then K and Y. Break (e.g. password recovery): Ctrl-A, then B.",
    "Break (napr. obnova hesla): pravý klik na titulok okna PuTTY → Special Command → Break.": "Break (e.g. password recovery): right-click the PuTTY title bar → Special Command → Break.",
    "konzola": "console",
    "Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál).": "Console of a switch, router or similar device over a USB console cable. The app finds the cable, detects the line speed and opens the console in a terminal (Settings → AI → Terminal).",
    "Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v PuTTY.": "Console of a switch, router or similar device over a USB console cable. The app finds the cable, detects the line speed and opens the console in PuTTY.",
    "Zistiť automaticky": "Detect automatically",
    'Uložiť záznam relácie do priečinka panela': "Save a session log to the pane's folder",
    "Záznam sa ukladá do priečinka na disku – otvorte ho v paneli.": "The log is saved to a folder on disk – open one in the pane.",
    "Kábel:": "Cable:",
    "Rýchlosť:": "Speed:",
    "Otvoriť konzolu": "Open Console",
    "Nenašiel sa žiadny kábel – zapojte USB konzolový kábel": "No cable found – plug in a USB console cable",
    "sériovú konzolu": "the serial console",
    "Zisťujem rýchlosť linky…": "Detecting the line speed…",
    "✓ Rýchlosť %d b/s": "✓ Speed %d bps",
    " – zariadenie odpovedá: %s": " – the device replies: %s",
    "Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť.": "The device did not reply – the console runs at 9600 bps. If you see nothing in it, press Enter or choose another speed.",
    "✓ Konzola je otvorená (%d b/s).": "✓ The console is open (%d bps).",
    "Na sériovú konzolu treba PuTTY": "The serial console needs PuTTY",
    "Nainštalovať ho teraz cez winget? Potom znova kliknite na „Otvoriť konzolu“.": "Install it now with winget? Then click “Open Console” again.",
    "Stiahnite ho z putty.org a nainštalujte.": "Download it from putty.org and install it.",
    "Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)": "Terminal: plain rscc opens the two panes (otherwise it only lists the commands; the panes always open with rscc ui)",
    "Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9.":
        "Applies to the rscc command in Terminal. On: plain rscc opens the two-pane interface. Off: it prints the list of commands. Commands such as rscc copy, scripts and cron always behave the same. You can also change this with rscc ui --default / --no-default, or in the panes with F9.",
    "Ako ukladať:": "How to save:",
    "Appka musí v tom čase bežať (stačí ikona v oznamovacej oblasti). Kým je niečo naplánované, počítač neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka notebooku ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.": "The app must be running at that time (the icon in the tray/notification area is enough). While something is scheduled, the computer will not go to sleep on its own – the screen may turn off, but closing the laptop lid will put it to sleep. If the connection to the server fails or a disk is not mounted, the app retries 3 times at 5-minute intervals.",
    "Disk %s nie je pripojený.": "Disk %s is not mounted.",
    "Dni:": "Days:",
    "Je naplánovaný prenos": "Transfer is scheduled",
    "Každých:": "Every:",
    "Kedy:": "When:",
    "Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „%s“ %s. Po ďalšom spustení sa appka na zmeškané opýta.": "While the app is not running, scheduled transfers will not start. Next: “%s” %s. The next time the app starts, it will ask about missed ones.",
    "Mal sa spustiť %s, keď appka nebežala.": "It was due to run %s while the app was not running.",
    "Naplánované na %s": "Scheduled for %s",
    "Naplánované prenosy (%d)": "Scheduled Transfers (%d)",
    "Naplánované: „%s“ %s – vidno ho v okne Prenosy.": "Scheduled: “%s” %s – you can see it in the Transfers window.",
    "Naplánovaný prenos": "Scheduled transfer",
    "Naplánovaný prenos „%s“ je hotový": "Scheduled transfer “%s” is done",
    "Naplánovaný prenos „%s“ zlyhal": "Scheduled transfer “%s” failed",
    "Naplánovať": "Schedule",
    "Naplánovať prenos": "Schedule Transfer",
    "Naplánovať…": "Schedule…",
    "Nechať": "Keep",
    "Neprepisovať súbory, ktoré v cieli už sú": "Do not overwrite files that already exist at the destination",
    "O:": "In:",
    "Po prenose overiť obsah kontrolnými súčtami": "After transfer, verify content with checksums",
    "Pokus %d zo %d: %s": "Attempt %d of %d: %s",
    "Ponechať:": "Keep:",
    "Prenos sa spustí o 2 minúty": "The transfer starts in 2 minutes",
    "Prenos „%s“ zlyhal – skúsim to znova o 5 minút": "Transfer “%s” failed – I will try again in 5 minutes",
    "Prepísať len staršie súbory (novšie v cieli nechať)": "Overwrite only older files (keep newer ones at the destination)",
    "Prvé spustenie: %s": "First run: %s",
    "Práve beží": "Running now",
    "Spustiť teraz": "Run Now",
    "Súbory v cieli:": "Files at destination:",
    "Tento čas už prešiel.": "That time has already passed.",
    "Ukončiť": "Quit",
    "Už sa nespustí": "Will not run again",
    "Vyberte aspoň jeden deň.": "Choose at least one day.",
    "Zdroj sa nenašiel: %s": "Source not found: %s",
    "Zmeniť čas": "Change Time",
    "Zmeniť čas prenosu": "Change Transfer Time",
    "Zmeškaný prenos „%s“": "Missed transfer “%s”",
    "Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.": "Mirroring deletes files in the destination that are not in the source – at the scheduled time it will no longer ask.",
    "Zrušené.": "Cancelled.",
    "Zrušiť naplánovanie": "Cancel Schedule",
    "Zrušiť naplánovaný prenos „%s“?": "Cancel scheduled transfer “%s”?",
    "dnes %s": "today %s",
    "hodín": "hours",
    "jednorazovo": "one time",
    "každý deň o %s": "every day at %s",
    "každých %d h": "every %d h",
    "minút": "minutes",
    "o %s": "at %s",
    "posledných snímok (staršie sa zmažú)": "latest snapshots (older ones are deleted)",
    "snímky %d/%d": "snapshots %d/%d",
    "staré verzie v _verzie": "old versions in _verzie",
    "zajtra %s": "tomorrow %s",
    "Čas:": "Time:",
    "Ďalší pokus %s": "Next attempt %s",
    "⏰ Naplánované (%d) – najbližší %s…": "⏰ Scheduled (%d) – next %s…",
    "O chvíľu": "In a moment",
    "Jednorazovo v čase": "Once at a set time",
    "Každý deň": "Every Day",
    "Vo vybrané dni": "On Selected Days",
    "Opakovane každých N hodín": "Repeat Every N Hours",
    "Jedna aktuálna kópia – zmenené súbory sa prepíšu": "One current copy – changed files are overwritten",
    "Kópia + staré verzie bokom (_verzie/dátum)": "Copy + old versions set aside (_verzie/date)",
    "Každý beh do nového priečinka s dátumom (snímky)": "Each run into a new dated folder (snapshots)",
    "Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.": "The destination is always one current copy. Changed files are overwritten; an unfinished file is completed on the next run.",
    "Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.": "Before a file is overwritten or deleted, its old version is moved to the _verzie/date folder at the destination – nothing is lost. Old versions take up space; you can delete them at any time.",
    "Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.": "Each backup goes into a new folder named with the date and time. Unchanged files are only linked to the previous backup (they do not take up space again). Works on disks with hard links (APFS, ext4, NTFS) and on servers; on FAT/exFAT everything is copied.",
    "Po": "Mo",
    "Ut": "Tu",
    "St": "We",
    "Št": "Th",
    "Pi": "Fr",
    "So": "Sa",
    "Ne": "Su",
    "Nastavenie sa nepodarilo zmeniť":
        "The setting could not be changed",
    "Používatelia si potom môžu heslá k serverom ukladať do svojich peňaženiek (každý si to môže sám vypnúť).":
        "Users can then save server passwords in their own wallets (each of them can turn it off for themselves).",
    "Povoliť uložené heslá na tomto počítači?":
        "Allow saved passwords on this computer?",
    "Povoliť…":
        "Allow…",
    "Pre všetkých používateľov tohto počítača: povolené":
        "For all users of this computer: allowed",
    "Pre všetkých používateľov tohto počítača: zakázané správcom":
        "For all users of this computer: forbidden by the administrator",
    "Systém sa opýta na heslo správcu. Nastavenie sa zapíše do %s.":
        "The system will ask for an administrator password. The setting is written to %s.",
    "Ukladať heslá k serverom do peňaženky systému":
        "Save server passwords in the system wallet",
    "Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z peňaženky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca počítača nezakázal.":
        "Off: a server password is never saved or used from the wallet – the app asks every time. Anyone can turn this off for themselves; it can be turned on only if the administrator of the computer has not forbidden it.",
    "Zakázať uložené heslá pre všetkých používateľov tohto počítača?":
        "Forbid saved passwords for all users of this computer?",
    "Zakázať…":
        "Forbid…",
    "Zmazané heslá k serverom: %d":
        "Server passwords deleted: %d",
    "Zmazať aj uložené heslá k serverom?":
        "Also delete saved server passwords?",
    "Zmazať moje uložené heslá":
        "Delete My Saved Passwords",
    "Zmažú sa len heslá k serverom vo vašej peňaženke (API kľúče k AI ostanú). Ostatní používatelia tohto počítača majú vlastné peňaženky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.":
        "Only the server passwords in your wallet will be deleted (API keys for AI stay). Other users of this computer have their own wallets – each of them has to delete their saved passwords themselves. Whether you delete them or not, the app will not use them while saving is off.",
    "Zmeniť pre celý počítač…":
        "Change for the Whole Computer…",
    "Žiadny používateľ tohto počítača si heslo k serveru neuloží ani nepoužije z peňaženky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca.":
        "No user of this computer will save a server password or use one from the wallet – the app will ask every time. Only an administrator can undo this.",
    "Rsync Commander ako nástroj pre AI (MCP)": "Rsync Commander as a Tool for AI (MCP)",
    "Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z peňaženky systému.": "Claude Desktop, Claude Code and other apps that support MCP can use Rsync Commander as a tool: browse folders, also on servers, compare them, copy with checksum verification and tell you which transfer failed and why. The app asks you before every step. Move and mirror (they delete files) stay off until you allow them (--allow-changes). Server passwords come only from the system wallet.",
    "Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“": "Examples: “Back up the Documents folder to the server backup:/data and check that all of it arrived.” · “Compare ~/Projects with the copy on the server and tell me what is missing there.” · “Which transfer failed today and why?” · “Find all PDF invoices in Downloads.”",
    "Skopírovať príkaz pre Claude Code": "Copy the Command for Claude Code",
    "Skopírovať nastavenie pre Claude Desktop": "Copy the Settings for Claude Desktop",
    "✓ Skopírované. Vložte príkaz do terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera.": "✓ Copied. Paste the command into a terminal (once) and Rsync Commander’s tools appear in Claude Code.",
    "✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte.": "✓ Copied. In Claude Desktop: Settings → Developer → Edit Config, paste the “rsync-commander” part into “mcpServers” and restart Claude.",
    "Príkaz rscc sa nenašiel – nainštalujte balík rsync-commander-cli.": "The rscc command was not found – install the rsync-commander-cli package.",
    "Do zoznamu výsledkov sa kopírovať nedá": "You cannot copy into a list of results",
    "Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok": "You cannot paste into a list of results – open a folder",
    "Hromadné premenovanie funguje v priečinku": "Batch rename works in a folder",
    "Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok.": "The items in the list of results come from different folders. Rename them one by one (F2), or open their folder.",
    "Stlačte Backspace – vrátite sa do priečinka, z ktorého sa hľadalo.": "Press Backspace to go back to the folder that was searched.",
    "V druhom paneli otvorte priečinok, kam sa má kopírovať.": "Open the destination folder in the other pane.",
    "V zozname výsledkov sa priečinok vytvoriť nedá": "You cannot create a folder in a list of results",
    "Viac položiek má rovnaký názov": "Several items have the same name",
    "Všetky do panela": "All to the Pane",
    "Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. Backspace sa vráti do priečinka.": "All duplicates are shown in the pane as a list – compare, copy or delete them as in a folder. Backspace goes back to the folder.",
    "Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. Backspace sa vráti do priečinka.": "All found items are shown in the pane as a list – copy, move, delete or rename them as in a folder. Backspace goes back to the folder.",
    "výsledky – Backspace späť do priečinka": "results – Backspace back to the folder",
    "Zobraziť v paneli": "Show in the Pane",
    "„%s“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.": "“%s” is selected more than once (from different folders). They cannot go into one folder at once – one would overwrite the other. Select only one of them.",
    "Duplicity (%d skupín)": "Duplicates (%d groups)",
    "Hľadanie: %s": "Search: %s",
    "Viac…": "More…",
    "Menej": "Less",
    # AI z vety: hľadanie, výnimky, plán, roztriedenie, zhrnutie porovnania
    "Vyplniť (AI)": "Fill in (AI)",
    "Odošle sa len táto veta do %s.": "Only this sentence is sent to %s.",
    "Vyplnené – skontrolujte to.": "Filled in – please check it.",
    "AI neodpovedala v očakávanom tvare – skúste to opísať inak.": "The AI did not answer in the expected form – try to describe it differently.",
    "Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB": "Describe what you are looking for – e.g. photos from summer 2024 larger than 5 MB",
    "Opísať slovami, čo vynechať (AI)": "Describe in words what to leave out (AI)",
    "Čo vynechať?": "What to leave out?",
    "napr. bez node_modules, dočasných súborov a videí": "e.g. without node_modules, temporary files and videos",
    "Doplnené: %s": "Added: %s",
    "AI nenavrhla žiadne masky.": "The AI suggested no patterns.",
    "Slovami:": "In words:",
    "napr. každý pracovný deň o 22:00, nechať 5 verzií": "e.g. every working day at 22:00, keep 5 versions",
    "Vyplnené – skontrolujte čas a dni.": "Filled in – please check the time and days.",
    "Zhrnúť (AI)": "Summarize (AI)",
    "Zhrnutie porovnania": "Comparison summary",
    "Odošlú sa len cesty rozdielov (%d), nie obsah súborov, do %s.": "Only the paths of the differences (%d) are sent, not the file contents, to %s.",
    "Odošle sa:": "To be sent:",
    "Skontrolujte, čo sa odošle, a kliknite na Odoslať.": "Check what will be sent and click Send.",
    "Roztriediť priečinok (AI)…": "Sort Folder (AI)…",
    "Roztriediť priečinok (AI)": "Sort Folder (AI)",
    "Roztriediť sa dá priečinok na tomto počítači": "Only a folder on this computer can be sorted",
    "Najprv zapnite AI s kľúčom": "Turn on AI with a key first",
    "Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom.": "The AI suggests the sorting through its API. Set it up in Settings → AI with a key.",
    "Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť": "Instructions (optional) – e.g. invoices by year, photos separately",
    "Navrhnúť": "Suggest",
    "Presunúť do": "Move to",
    "Presunúť označené": "Move Selected",
    "Vrátiť späť": "Undo",
    "V priečinku nie sú žiadne súbory.": "There are no files in the folder.",
    "Navrhnúť odošle len názvy týchto súborov (%d) do %s, nie ich obsah.": "Suggest sends only the names of these files (%d) to %s, not their contents.",
    "Priečinok má viac súborov – berie sa prvých %d.": "The folder has more files – the first %d are used.",
    "AI nenavrhla žiadne presuny.": "The AI suggested no moves.",
    "Návrh: %d súborov do %d priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.": "Suggestion: %d files into %d folders. Check it – the “Move to” column can be edited, unchecked files stay where they are.",
    "Presunuté: %d.": "Moved: %d.",
    "Kým je okno otvorené, dá sa to vrátiť späť.": "While this window is open, it can be undone.",
    "Nepresunuté: %d": "Not moved: %d",
    "Vrátené späť.": "Undone.",
    "Vrátené späť, okrem %d súborov (na pôvodnom mieste je už iný súbor).": "Undone, except %d files (another file is already in their original place).",
    "Spustí sa, keď skončia prenosy pred ním.": "Starts when the transfers before it finish.",
    "Druhý panel: ": "Other pane: ",
    "Cieľ:": "Destination:",
    "Vyskúšať spojenie": "Test Connection",
    "✓ Spojenie funguje, do priečinka sa dá zapisovať.": "✓ The connection works and the folder is writable.",
    "✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ The server answers, but the folder does not exist or is not writable.",
    "✓ Priečinok existuje a dá sa doň zapisovať.": "✓ The folder exists and is writable.",
    "✗ Priečinok neexistuje alebo sa doň nedá zapisovať.": "✗ The folder does not exist or is not writable.",
    "Zvoľte ako cieľ priečinok na tomto počítači.": "Choose a folder on this computer as the destination.",
    "Vynechať z prenosu": "Leave Out of the Transfer",
    "Naplánované: „%s“ %s": "Scheduled: “%s” %s",
    "spolu %d": "%d in total",
    "Otvoriť okno Prenosy": "Open the Transfers Window",
    "Rsync Commander beží aj na pozadí": "Rsync Commander Keeps Running in the Background",
    "Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné.": "Scheduled transfers only start while the app is running. Launch the app again to reopen the window. You can change this at any time in Settings → General.",
    "Nechať bežať na pozadí": "Keep Running in the Background",
    "Ukončiť pri zatvorení okna": "Quit When the Window Closes",
    "Po zatvorení okna appka nekončí – ostane ikona v oznamovacej oblasti pri hodinách, kde vidno aj priebeh prenosov. Windows ju často schová pod šípku ^ vedľa hodín.": "Closing the window does not quit the app – an icon stays in the notification area next to the clock, which also shows transfer progress. Windows often hides it under the ^ arrow next to the clock.",
    "Po zatvorení okna appka nekončí – ostane ikona v oznamovacej oblasti (paneli úloh), kde vidno aj priebeh prenosov. Niektoré plochy ikonu schovajú do ponuky alebo ju bez doplnku neukážu vôbec.": "Closing the window does not quit the app – an icon stays in the system tray, which also shows transfer progress. Some desktops tuck the icon into a menu or show it only with an extension.",
    "Vzhľad": "Appearance",
    "Súbory a prenosy": "Files & Transfers",
    "Súbory": "Files",
    "Prenosy": "Transfers",
    "Bezpečnosť": "Security",
    "Terminál": "Terminal",
    "Základ": "Basics",
    "Pri mazaní ponúkať aj „Prepísať a zmazať“": "When deleting, also offer “Overwrite and Delete”",
    "Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé.": "The file is overwritten with random data before it is deleted, so ordinary recovery programs cannot restore it. Meant for USB sticks and memory cards; on an SSD it is not reliable.",
    "%s: iný disk vnútri priečinka – vynechaný": "%s: another disk inside the folder – skipped",
    "nenašlo sa voľné náhodné meno": "no free random name found",
    "súbor sa medzitým zmenil – neprepísaný": "the file changed in the meantime – not overwritten",
    "súbor má medzitým ďalšie meno (pevný odkaz) – neprepísaný": "the file has gained another name (hard link) in the meantime – not overwritten",
    "Disk: sieťový disk%s. Server si môže držať staršie verzie alebo snapshoty a prepisuje sa cez sieť – nedá sa zaručiť, že sa súbor nedá obnoviť.": "Disk: network disk%s. The server may keep older versions or snapshots, and overwriting goes over the network – there is no guarantee the file cannot be recovered.",
    "Disk: SSD%s. Tu prepísanie nezaručí, že sa súbor nedá obnoviť – SSD zapisuje nové dáta inam a pôvodné môžu ostať aj v snapshotoch a zálohách.": "Disk: SSD%s. Overwriting here does not guarantee the file cannot be recovered – an SSD writes new data elsewhere, and the original may remain in snapshots and backups.",
    "Disk: súborový systém%s zapisuje nové dáta inam (copy-on-write) a môže mať snapshoty – prepísanie nezaručí, že sa súbor nedá obnoviť.": "Disk: the file system%s writes new data elsewhere (copy-on-write) and may have snapshots – overwriting does not guarantee the file cannot be recovered.",
    "Disk: USB kľúč alebo pamäťová karta%s. Súbor sa prepíše náhodnými dátami a zmaže. Bežné záchranné programy ho už neobnovia; laboratórne čítanie čipov to úplne nevylúči.": "Disk: USB stick or memory card%s. The file is overwritten with random data and deleted. Ordinary recovery tools can no longer restore it; reading the chips in a lab cannot rule it out completely.",
    "Disk: pevný disk (HDD)%s. Súbor sa prepíše náhodnými dátami a zmaže – bežné ani odborné záchranné programy ho už neobnovia.": "Disk: hard disk (HDD)%s. The file is overwritten with random data and deleted – neither ordinary nor professional recovery tools can restore it.",
    "Druh disku sa nepodarilo zistiť%s. Na USB kľúči, karte a pevnom disku prepísanie funguje; na SSD a sieťovom disku nie je spoľahlivé.": "The disk type could not be determined%s. Overwriting works on USB sticks, cards and hard disks; on SSDs and network disks it is not reliable.",
    "Priečinok sa synchronizuje do cloudu – služba si môže držať staršie verzie súboru.": "The folder is synced to the cloud – the service may keep older versions of the file.",
    "Disk je šifrovaný – bežné „Zmazať natrvalo“ tu stačí.": "The disk is encrypted – the ordinary “Delete Permanently” is enough here.",
    "Prepísať a zmazať „%s“?": "Overwrite and Delete “%s”?",
    "Prepísať a zmazať položky (%d)?": "Overwrite and Delete items (%d)?",
    "Prepíše sa súborov: %d (%s).": "Files to be overwritten: %d (%s).",
    "Aj skryté súbory so značkami macOS (._meno): %d.": "Also hidden files with macOS tags (._name): %d.",
    "Priebeh uvidíte v okne Prenosy, prepisovanie sa dá zrušiť.": "You will see the progress in the Transfers window; overwriting can be cancelled.",
    "Súbory s ďalším menom (pevný odkaz): %d – neprepíšu sa, lebo by sa zničili aj pod druhým menom; zmaže sa len toto meno.": "Files with another name (hard link): %d – they will not be overwritten, as they would be destroyed under the other name too; only this name is deleted.",
    "Vynechá sa:": "Skipped:",
    "V Koši na tomto disku je %d položiek (%s). Prepísať aj tie.": "The Trash on this disk holds %d items (%s). Overwrite those too.",
    "Na potvrdenie napíšte výsledok:": "To confirm, type the result:",
    "Prepísať a zmazať aj tak": "Overwrite and Delete Anyway",
    "Prepísať a zmazať": "Overwrite and Delete",
    "Len zmazať natrvalo": "Delete Permanently Only",
    "Prepisujem a mažem…": "Overwriting and deleting…",
    "Prepisovanie zrušené": "Overwriting cancelled",
    "Prepísané a zmazané: %d": "Overwritten and deleted: %d",
    "Niektoré položky sa nepodarilo prepísať a zmazať": "Some items could not be overwritten and deleted",
    "Súbor „%s“ sa stihol prepísať len čiastočne – jeho obsah je už poškodený, meno ostalo. Ostatné nezmazané položky sú nedotknuté.": "The file “%s” was only partly overwritten – its content is already damaged, the name remains. The other items not yet deleted are untouched.",
    "Prepísať a zmazať…": "Overwrite and Delete…",
    "Ponuku „Prepísať a zmazať“ vypnete v Nastaveniach → Súbory a prenosy → Súbory.": "You can turn off the “Overwrite and Delete” option in Settings → Files & Transfers → Files.",
    "do Koša sa nedá presunúť": "cannot be moved to the Trash",
    "priečinok sa medzitým zmenil – vynechané": "the folder changed in the meantime – skipped",
    "%s: súbor v cloude alebo zvláštny súbor Windows – vynechaný": "%s: cloud-only or special Windows file – skipped",
    "%s: celý disk, domovský priečinok ani systémový priečinok sa takto nemaže": "%s: a whole disk, the home folder or a system folder is not deleted this way",
    "Niektoré položky sa nepodarilo zmazať": "Some items could not be deleted",
    "Prepísať a zmazať: „%s“": "Overwrite and Delete: “%s”",
    "Prepísať a zmazať: položky (%d)": "Overwrite and Delete: Items (%d)",
    "Prepisovanie ešte beží": "Overwriting Is Still Running",
    "Ak appku ukončíte teraz, súbor, ktorý sa práve prepisuje, ostane poškodený a ostatné položky sa nezmažú.": "If you quit the app now, the file being overwritten will stay damaged and the other items will not be deleted.",
    "Zrušiť a ukončiť": "Cancel and Quit",
    "Počkať": "Wait",
    "Prepísané a zmazané": "Overwritten and deleted",
    "Súbor „%s“ je poškodený.": "The file “%s” is damaged.",
    "Zrušiť prepisovanie": "Cancel Overwriting",
    "medzitým sa zmenil, nezmazaný": "changed in the meantime, not deleted",
    "Všetky dáta na zariadení zmiznú nenávratne – aj skryté a už zmazané súbory. Celé zariadenie sa prepíše nulami a potom sa znova naformátuje.": "All data on the device will be gone for good – hidden and already deleted files too. The whole device is overwritten with zeros and then formatted again.",
    "Kľúče a karty majú vlastný radič, ktorý časť pamäte skrýva (rezerva, opotrebované bunky). Prepísanie celého zariadenia spoľahlivo zabráni obnove bežnými nástrojmi (PhotoRec, Recuva…), ale nie laboratórnemu čítaniu čipov. Pre citlivé dáta používajte šifrovaný kľúč, alebo kľúč fyzicky zničte.": "Sticks and cards have their own controller that hides part of the memory (spare area, worn cells). Overwriting the whole device reliably stops recovery with ordinary tools (PhotoRec, Recuva…), but not reading the chips in a laboratory. For sensitive data use an encrypted stick, or destroy the stick physically.",
    "Ak vymazanie uprostred zrušíte, kľúč ostane nepoužiteľný, kým ho znova nenaformátujete.": "If you cancel in the middle of the erase, the stick stays unusable until you format it again.",
    "Vymazanie sa zrušilo skôr, než sa čokoľvek zapísalo. Nič sa nezmazalo.": "The erase was cancelled before anything was written. Nothing was erased.",
    "Zrušenie sa nepodarilo potvrdiť – prepisovanie zariadenia ešte môže bežať. Zariadenie nevyťahujte; kým ho znova nenaformátujete, je nepoužiteľné.": "The cancellation could not be confirmed – the device may still be being overwritten. Do not unplug it; it is unusable until you format it again.",
    "Pozor: zariadenie nemá sériové číslo, takže sa pred zápisom nedá jednoznačne overiť – skontrolujte, že je pripojený len tento jeden kľúč.": "Warning: the device has no serial number, so it cannot be verified unambiguously before writing – make sure only this one stick is connected.",
    "Cesta: %s · sériové číslo: %s · veľkosť: %s (%d B) · model: %s · oddiely: %d": "Path: %s · serial number: %s · size: %s (%d B) · model: %s · partitions: %d",
    "(žiadne)": "(none)",
    "Nepodarilo sa zistiť adresár Windows.": "Could not determine the Windows directory.",
    "Nepodporované písmeno disku.": "Unsupported drive letter.",
    "Po prepísaní sa nepodarilo overiť, že je zariadenie prázdne (bez oddielov) – nepovažujte ho za vymazané. Naformátujte ho znova.": "After overwriting, it could not be verified that the device is empty (no partitions) – do not consider it erased. Format it again.",
    "Zariadenie sa počas vymazávania odpojilo alebo zmenilo – nový oddiel sa nevytvoril.": "The device was disconnected or changed during the erase – the new partition was not created.",
    "--expect-size: treba počet bajtov (celé číslo).": "--expect-size: a number of bytes (an integer) is needed.",
    "wipe-device --yes: treba povedať, ktoré zariadenie sa maže – pridajte --serial SÉRIOVÉ_ČÍSLO, alebo --expect-size BAJTY a --expect-model MODEL (hodnoty vypíše rscc wipe-device).": "wipe-device --yes: say which device is erased – add --serial SERIAL, or --expect-size BYTES and --expect-model MODEL (rscc wipe-device prints the values).",
    "Zariadenie %s nezodpovedá zadanému %s (%s) – nič sa nezmazalo.": "Device %s does not match the given %s (%s) – nothing was erased.",
    "Bez otázky (--yes) treba aj --serial SÉRIOVÉ_ČÍSLO, alebo --expect-size BAJTY a --expect-model MODEL.": "Without a question (--yes) you also need --serial SERIAL, or --expect-size BYTES and --expect-model MODEL.",
    "Zariadenie": "Device",
    "Hotovo. Kľúč je prázdny a naformátovaný ako %s „%s“.": "Done. The stick is empty and formatted as %s “%s”.",
    "Hotovo. Kľúč je prázdny a naformátovaný ako %s.": "Done. The stick is empty and formatted as %s.",
    "Neznámy súborový systém „%s“ (exfat alebo fat32).": "Unknown file system “%s” (exfat or fat32).",
    "Názov môže mať najviac %d znakov.": "The name can have at most %d characters.",
    "Názov obsahuje nepovolený znak „%s“.": "The name contains a forbidden character “%s”.",
    "Názov FAT32 môže mať len znaky ASCII.": "A FAT32 name can only have ASCII characters.",
    "Toto zariadenie má %s – vyzerá skôr ako disk než kľúč alebo karta. Skontrolujte, že je to naozaj to, čo chcete vymazať.": "This device is %s – it looks more like a disk than a stick or card. Check that it is really what you want to erase.",
    "Zariadenie nemá sériové číslo, preto sa pred zápisom dá overiť len podľa veľkosti, modelu a názvu.": "The device has no serial number, so before writing it can only be verified by size, model and name.",
    "Nepodporovaný názov zariadenia: %s": "Unsupported device name: %s",
    "Na vymazanie celého zariadenia treba UDisks2 (služba udisks2 a príkaz gdbus). Nainštalujte balík udisks2 a skúste znova.": "Erasing a whole device needs UDisks2 (the udisks2 service and the gdbus command). Install the udisks2 package and try again.",
    "Odpájam oddiely…": "Unmounting partitions…",
    "Nepodarilo sa odpojiť %s: %s": "Could not unmount %s: %s",
    "Prepisujem celé zariadenie nulami…": "Overwriting the whole device with zeros…",
    "Vymazanie zlyhalo: %s": "Erasing failed: %s",
    "Vytváram oddiel a formátujem…": "Creating the partition and formatting…",
    "Oddiel sa nepodarilo vytvoriť: %s": "Could not create the partition: %s",
    "Zariadenie sa medzitým zmenilo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo.": "The device has changed in the meantime (another stick, serial number or size). Nothing was erased.",
    "Zariadenie už nie je vhodné na vymazanie (systémový disk, disk s touto aplikáciou, točivý disk alebo nie je USB/SD). Nič sa nezmazalo.": "The device is no longer suitable for erasing (system disk, disk holding this application, spinning disk, or not USB/SD). Nothing was erased.",
    "Prepísanie celého zariadenia zlyhalo (diskpart).": "Overwriting the whole device failed (diskpart).",
    "Vytvorenie oddielu alebo formátovanie zlyhalo.": "Creating the partition or formatting failed.",
    "FAT32 sa vo Windowse dá vytvoriť len na zariadení do 32 GB. Zvoľte exFAT.": "On Windows FAT32 can only be created on a device up to 32 GB. Choose exFAT.",
    "Vymazanie zlyhalo (kód %d).": "Erasing failed (code %d).",
    "Nepodporované číslo disku.": "Unsupported disk number.",
    "Nepodporovaná veľkosť disku.": "Unsupported disk size.",
    "Čakám na povolenie správcu (Windows)…": "Waiting for administrator permission (Windows)…",
    "Povolenie správcu sa neudelilo. Nič sa nezmazalo.": "Administrator permission was not granted. Nothing was erased.",
    "Celý kľúč sa na macOS maže v okne aplikácie (Nástroje → Vymazať celý USB kľúč alebo kartu…).": "On macOS a whole stick is erased in the app window (Tools → Erase a Whole USB Stick or Card…).",
    "Zariadenie sa medzitým zmenilo alebo zmizlo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo.": "The device has changed or disappeared in the meantime (another stick, serial number or size). Nothing was erased.",
    "(bez mena)": "(no name)",
    "Použitie: rscc wipe-device [ZARIADENIE] [--fs exfat|fat32] [--name MENO] [-y]": "Usage: rscc wipe-device [DEVICE] [--fs exfat|fat32] [--name NAME] [-y]",
    "Nenašiel sa žiadny USB kľúč ani pamäťová karta, ktoré by sa dali vymazať.": "No USB stick or memory card that could be erased was found.",
    "Vymazať: rscc wipe-device ZARIADENIE [--fs exfat|fat32] [--name MENO]": "Erase: rscc wipe-device DEVICE [--fs exfat|fat32] [--name NAME]",
    "wipe-device: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes.": "wipe-device: cannot ask here. If you want that, add --yes.",
    "%s: také zariadenie sa nenašlo (zoznam: rscc wipe-device)": "%s: no such device (list: rscc wipe-device)",
    "Vymaže sa CELÉ zariadenie:": "The WHOLE device will be erased:",
    "Potom: jeden oddiel %s „%s“.": "Then: one %s partition “%s”.",
    "Vo Windowse sa už spustené vymazanie zrušiť nedá – počkajte na koniec.": "On Windows an erase that has started cannot be cancelled – wait for it to finish.",
    "Vymazanie sa zrušilo. Kľúč je teraz nepoužiteľný, kým ho znova nenaformátujete.": "The erase was cancelled. The stick is unusable now until you format it again.",
    "Vymazať celý USB kľúč alebo kartu": "Erase a Whole USB Stick or Card",
    "Vymazať celý USB kľúč alebo kartu…": "Erase a Whole USB Stick or Card…",
    "FAT32 namiesto exFAT (staré zariadenia, najviac 32 GB vo Windowse)": "FAT32 instead of exFAT (old devices, at most 32 GB on Windows)",
    "Meno nového oddielu": "Name of the new partition",
    "Meno nového oddielu:": "Name of the new partition:",
    "Systém súborov:": "File system:",
    "Obnoviť zoznam": "Refresh list",
    "Vymazať celé zariadenie": "Erase the whole device",
    "Vymaže sa celé zariadenie: %s": "The whole device will be erased: %s",
    "Hľadám zariadenia…": "Looking for devices…",
    "Vymazávam: %s": "Erasing: %s",
    "Rušenie…": "Cancelling…",
    "Zrušiť vymazanie?": "Cancel the erase?",
    "Kľúč ostane nepoužiteľný, kým ho znova nenaformátujete.": "The stick stays unusable until you format it again.",
    "Zrušiť vymazanie": "Cancel the erase",
    "Vo Windowse sa už spustené vymazanie zrušiť nedá.": "On Windows an erase that has started cannot be cancelled.",
    "Počkajte, kým skončí prebiehajúci prenos.": "Wait until the running transfer finishes.",
    "Prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.": "The device is still being overwritten – no partition was created. Do not unplug it; wait, then format it again.",
    "Nepodarilo sa zistiť, či prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.": "Could not tell whether the device is still being overwritten – no partition was created. Do not unplug it; wait, then format it again.",
    "Zariadenie sa nepodarilo pripraviť na vymazanie (povýšený skript zlyhal). Nič sa nezmazalo.": "The device could not be prepared for erasing (the elevated script failed). Nothing was erased.",
    "Po prepísaní sa nepodarilo overiť, že je zariadenie vynulované – nepovažujte ho za vymazané ani za použiteľné. Naformátujte ho znova.": "After overwriting, it could not be verified that the device is zeroed – do not treat it as erased or usable. Format it again.",
    "Zariadenie sa prepísalo, ale oddiel sa nepodarilo vytvoriť alebo naformátovať – naformátujte ho znova.": "The device was overwritten, but the partition could not be created or formatted – format it again.",
    "Pomocný povýšený príkaz sa nepodarilo spustiť. Nič sa nezmazalo.": "The elevated helper command could not be started. Nothing was erased.",
}


_TRANSLATIONS: dict = {}


def _translations() -> dict:
    """Preklady do ďalších jazykov (francúzština, španielčina, čeština, poľština) z l10n.json vedľa okna;
    kľúč je slovenský text s %@ namiesto %s a %d. Generuje ho scripts/l10n/catalog.py --build."""
    if not _TRANSLATIONS:
        try:
            _TRANSLATIONS.update(json.loads((HERE / "l10n.json").read_text(encoding="utf-8")))
        except (OSError, ValueError):
            _TRANSLATIONS["_"] = {}
    return _TRANSLATIONS


def T(text: str) -> str:
    if SLOVAK:
        return text
    if LANG_CODE != "en":
        template = _translations().get(LANG_CODE, {}).get(re.sub(r"%[sd]", "%@", text))
        if template and not re.search(r"%\d\$@", template):
            specifiers = re.findall(r"%[sd]", text)
            if not specifiers:
                return template
            # Text sa ďalej formátuje cez %: iné % v preklade sa zdvoja, zástupné znaky sa vrátia v pôvodnom poradí.
            chosen = iter(specifiers)
            return re.sub(r"%@", lambda _m: next(chosen, "%s"), template.replace("%", "%%").replace("%%@", "%@"))
    return EN.get(text, text)


rsc_devices.T = T
rsc_shred.T = T
rsc_wipe.T = T


# MARK: - Cesty ------------------------------------------------------------------------------------

ARCHIVE_EXT = {"zip", "jar", "war", "tar", "tgz", "tbz", "tbz2", "txz", "tzst", "7z", "rar", "cpio", "cab", "lha",
               "lzh", "xar", "deb", "rpm", "arj"}
COMPRESSED_TAR = {"gz", "bz2", "xz", "zst", "lz", "lzma", "z"}
HOST_RE = re.compile(r"^(?!-)(?!@)[A-Za-z0-9._@-]+$")


def is_windows_local(path: str) -> bool:
    """„C:\\…“, „C:/…“ alebo „\\\\server\\share“ – lokálna cesta Windowsu (dvojbodka za písmenom disku nie je server)."""
    return bool(re.match(r"^[A-Za-z]:([\\/]|$)", path)) or path.startswith(("\\\\", "//"))


def local_path(path: str) -> str:
    """Lokálna cesta v tvare systému: na Windowse so spätnými lomkami (jadro ich vracia s obyčajnými)."""
    return os.path.normpath(path) if ON_WINDOWS and not is_remote(path) else path


def is_remote(path: str) -> bool:
    """Rovnaké pravidlo ako rsync: dvojbodka pred prvou lomkou (a nie lokálna cesta)."""
    if path[:8].lower() == "rsync://":
        return True
    if path.startswith(("/", "~", ".")):
        return False
    if ON_WINDOWS and is_windows_local(path):
        return False
    colon, slash = path.find(":"), path.find("/")
    return colon > 0 and (slash < 0 or colon < slash)


def split_remote(path: str) -> tuple[str, str]:
    host, _, rest = path.partition(":")
    return host, rest


def pair_endpoints(sources: list[str], destination: str) -> tuple[str, str] | None:
    """Prenos server → server: (zdroj A, cieľ B), inak None (jeden z koncov je tento počítač). Zdroje z rôznych
    serverov odmietne (ValueError s textom pre používateľa)."""
    if not sources or not is_remote(destination) or not all(is_remote(s) for s in sources):
        return None
    if len({split_remote(s)[0] for s in sources}) > 1:
        raise ValueError(T("Zdroje sú na rôznych serveroch. Prenášať sa dá z jedného servera na iný, nie z viacerých naraz."))
    return sources[0], destination


def valid_host(host: str) -> bool:
    return bool(HOST_RE.match(host)) and "@-" not in host


def looks_like_archive(name: str) -> bool:
    lower = name.lower()
    parts = lower.rsplit(".", 2)
    if len(parts) < 2:
        return False
    if parts[-1] in ARCHIVE_EXT:
        return True
    return parts[-1] in COMPRESSED_TAR and len(parts) == 3 and parts[-2] == "tar"


def archive_root(path: str) -> str | None:
    """Súbor archívu, cez ktorý cesta vedie (prvá časť, ktorá je súbor so známou príponou)."""
    if ON_WINDOWS:
        if not is_windows_local(path):
            return None
        parts = [p for p in path.replace("\\", "/").split("/") if p]
        prefix = "\\\\" if path.startswith(("\\\\", "//")) else ""
        for index, part in enumerate(parts):
            prefix += part if index == 0 else "\\" + part
            if looks_like_archive(part) and os.path.isfile(prefix):
                return prefix
        return None
    if not path.startswith("/"):
        return None
    prefix = ""
    for part in [p for p in path.split("/") if p]:
        prefix += "/" + part
        if looks_like_archive(part) and os.path.isfile(prefix):
            return prefix
    return None


def parent_of(path: str) -> str | None:
    if is_remote(path):
        host, rest = split_remote(path)
        rest = rest.rstrip("/")
        if rest in ("", "/", ".", "~"):
            return None
        parent = os.path.dirname(rest)
        if rest.startswith("/") and parent == "":
            parent = "/"
        return f"{host}:{parent}"
    if path in ("/", ""):
        return None
    if ON_WINDOWS:
        # Koreň disku (C:\) ani zdieľaný priečinok (\\server\share) už nadradený priečinok nemajú.
        trimmed = path.rstrip("\\/")
        drive, rest = os.path.splitdrive(trimmed)
        if not rest.strip("\\/"):
            return None
        parent = os.path.dirname(trimmed)
        return parent if parent != drive else drive + "\\"
    return os.path.dirname(path.rstrip("/")) or "/"


def child_of(path: str, name: str) -> str:
    if is_remote(path):
        host, rest = split_remote(path)
        if rest in ("", "~"):
            return f"{host}:{name}"
        return f"{host}:{rest.rstrip('/')}/{name}"
    return os.path.join(path, name)


def folded(text: str) -> str:
    """Bez diakritiky a veľkosti písmen – filter nájde „cieľ“ aj pri „ciel“."""
    return "".join(c for c in unicodedata.normalize("NFD", text) if unicodedata.category(c) != "Mn").casefold()


def themed(name: str, fallback: QIcon | None = None) -> QIcon:
    """Ikona z témy vo farebnom prevedení: Breeze má malé veľkosti jednofarebné, preto sa berie väčšia a zmenší sa."""
    icon = QIcon.fromTheme(name)
    if icon.isNull():
        return fallback or QIcon()
    return colorful(icon)


def colorful(icon: QIcon) -> QIcon:
    pixmap = icon.pixmap(QSize(48, 48))
    return QIcon(pixmap) if not pixmap.isNull() else icon


def app_icon() -> QIcon:
    """Ikona appky: z témy systému (Linux po inštalácii), inak obrázok pri programe (zabalená appka) alebo v zdrojákoch."""
    for candidate in (HERE / "icon.png", HERE.parent / "docs" / "icon.png"):
        if candidate.is_file():
            return QIcon.fromTheme("rsync-commander", QIcon(str(candidate)))
    return QIcon.fromTheme("rsync-commander")


def human_size(size: int) -> str:
    return QLocale().formattedDataSize(size, 1, QLocale.DataSizeFormat.DataSizeSIFormat)


def find_engine() -> str | None:
    candidates = [os.environ.get("RSYNCCOMMANDER_ENGINE", "")]
    if ON_WINDOWS:
        # Zabalená appka má jadro v priečinku engine vedľa programu; pri behu zo zdrojákov je o úroveň vyššie.
        candidates += [str(Path(sys.executable).parent / "engine" / "RsyncCommander.exe"),
                       str(HERE / "engine" / "RsyncCommander.exe"), str(HERE.parent / "RsyncCommander.exe")]
    candidates += [str(HERE.parent / "build" / "linux" / "rsynccommander"),
                   str(Path.home() / ".local" / "lib" / "rsync-commander" / "rsynccommander"),
                   shutil.which("rsynccommander") or ""]
    for candidate in candidates:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


ENGINE = find_engine()
# Na Windowse subprocess nesmie otvárať čierne okno konzoly.
NO_WINDOW: dict = {"creationflags": 0x08000000} if ON_WINDOWS else {}


def ssh_tool() -> str:
    """ssh, ktoré používa aj jadro: na Windowse pribalené z MSYS2."""
    if ON_WINDOWS:
        folder = os.environ.get("RSC_TOOLS_DIR") or (str(Path(ENGINE).parent / "tools" / "usr" / "bin") if ENGINE else "")
        bundled = os.path.join(folder, "ssh.exe")
        if folder and os.path.isfile(bundled):
            return bundled
    return "ssh"


def clean_stale_scripts() -> None:
    """Zmaže pomocné skripty rsc-run-*.sh a priečinky stiahnutých aktualizácií staršie než deň. Skript sa maže sám
    pri spustení; ostane len vtedy, keď bol program ukončený skôr, než sa k nemu sh dostal."""
    limit = time.time() - 86400
    try:
        for entry in os.scandir(tempfile.gettempdir()):
            if entry.name.startswith("rsc-run-") and entry.name.endswith(".sh") and entry.stat().st_mtime < limit:
                os.unlink(entry.path)
            elif entry.name.startswith(SelfUpdate.PREFIX) and entry.is_dir() and entry.stat().st_mtime < limit:
                # Stiahnutý inštalátor z minulej aktualizácie (inštalátor sám seba zmazať nemôže).
                shutil.rmtree(entry.path, ignore_errors=True)
            elif entry.name.startswith("rsc-archive-") and entry.is_dir(follow_symlinks=False) \
                    and entry.stat(follow_symlinks=False).st_mtime < limit \
                    and (ON_WINDOWS or entry.stat(follow_symlinks=False).st_uid == os.getuid()):
                # Súbory, ktoré jadro rozbalilo z archívu na otvorenie či kopírovanie (jadro po sebe neupratuje).
                shutil.rmtree(entry.path, ignore_errors=True)
    except OSError:
        pass


def exact_command(arguments: list[str]) -> tuple[list[str], str | None]:
    """Príkaz a pracovný priečinok, s ktorými program z MSYS2 dostane argumenty presne tak, ako sú.

    Programy z MSYS2 čítajú úvodzovky a apostrofy v príkazovom riadku inak, než ich Windows odovzdá
    (príkaz pre server s cestou v apostrofoch by sa rozpadol). Rovnako ako jadro (Process.setExact) preto
    príkaz zapíšeme do skriptu pre pribalený sh; skript sa pred spustením programu sám zmaže.
    Inde než na Windowse (a bez pribaleného sh) sa nemení nič.
    """
    if not ON_WINDOWS or not os.path.isabs(arguments[0]):
        return arguments, None
    shell = os.path.join(os.path.dirname(arguments[0]), "sh.exe")
    if not os.path.isfile(shell):
        return arguments, None
    drive, rest = os.path.splitdrive(os.path.abspath(arguments[0]))
    tool = ("/" + drive[0].lower() if len(drive) == 2 else drive.replace("\\", "/")) + rest.replace("\\", "/")
    line = " ".join("'" + text.replace("'", "'\\''") + "'" for text in [tool, *arguments[1:]])
    folder = tempfile.gettempdir()
    name = f"rsc-run-{uuid.uuid4()}.sh"
    try:
        with open(os.path.join(folder, name), "w", encoding="utf-8", newline="\n") as script:
            # rm plnou cestou: sh spustený z Windowsu nemá /usr/bin v PATH.
            script.write('/usr/bin/rm -f -- "$0"\nexec ' + line + "\n")
    except OSError:
        return arguments, None
    # Meno skriptu je bez medzier a spúšťa sa z dočasného priečinka, takže jediný argument pre sh je bezpečný.
    return [shell, name], folder
# Logy prenosov píše jadro sem (XDG state).
LOGS_FOLDER = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state") / "rsynccommander" / "logs"
# Vysypanie koša: v KDE ktrash, inde gio (oba poznajú aj koše na iných diskoch).
TRASH_TOOLS: tuple[list[str], ...] = ((["ktrash6", "--empty"], ["ktrash5", "--empty"], ["gio", "trash", "--empty"])
                                      if "KDE" in os.environ.get("XDG_CURRENT_DESKTOP", "")
                                      else (["gio", "trash", "--empty"], ["ktrash6", "--empty"]))
# Jadro hovorí tým istým jazykom ako okno (prepínač -language číta UserDefaults jadra). Ide vždy na začiatok:
# jadro berie všetko za svojím prepínačom ako cesty.
ENGINE_LANGUAGE = ["-language", LANG_CODE]


class Servers:
    """Port a súbor s kľúčom k serveru (`user@server`), ako `sshPorts` a `sshKeys` na macOS.
    Jadro ich dostane v prostredí (RSC_SSH_PORTS, RSC_SSH_KEYS), okno ich dáva aj svojmu ssh."""

    @staticmethod
    def _load(key: str) -> dict:
        raw = Favorites.settings().value(key, "{}")
        try:
            value = json.loads(raw) if isinstance(raw, str) else {}
        except json.JSONDecodeError:
            value = {}
        return value if isinstance(value, dict) else {}

    @staticmethod
    def safe_key(path: str) -> bool:
        # To isté pravidlo ako SSH.isSafeKeyPath v jadre: cesta ide do `rsync -e`, ktorý ju delí na úvodzovkách.
        return (bool(path) and not path.startswith("-") and len(path) <= 1024
                and not any(c in "\"'\\" or ord(c) < 32 or ord(c) == 127 for c in path))

    @staticmethod
    def port(host: str) -> int | None:
        value = Servers._load("sshPorts").get(host)
        return value if isinstance(value, int) and 1 <= value <= 65535 else None

    @staticmethod
    def key(host: str) -> str | None:
        value = Servers._load("sshKeys").get(host)
        return value if isinstance(value, str) and Servers.safe_key(value) else None

    @staticmethod
    def remember(host: str, port: int | None, key: str | None, overwrite: bool = True) -> None:
        ports, keys = Servers._load("sshPorts"), Servers._load("sshKeys")
        if overwrite or host not in ports:
            ports.pop(host, None)
            if port and port != 22:
                ports[host] = port
        if overwrite or host not in keys:
            keys.pop(host, None)
            if key and Servers.safe_key(key):
                keys[host] = key
        Favorites.settings().setValue("sshPorts", json.dumps(ports))
        Favorites.settings().setValue("sshKeys", json.dumps(keys))

    @staticmethod
    def ssh_options(host: str) -> list[str]:
        options = []
        if Servers.port(host):
            options += ["-p", str(Servers.port(host))]
        if Servers.key(host):
            options += ["-i", os.path.expanduser(Servers.key(host))]
        return options


def run_engine_json(owner: QObject, arguments: list[str], done, timeout_ms: int = 120_000) -> None:
    """Spustí jadro na pozadí (okno nezamrzne) s týmito argumentmi (vždy samostatné položky, nikdy cez shell) a zavolá
    `done(slovník)` s jeho posledným riadkom JSON, alebo `done(None)`, keď nič použiteľné nevrátilo."""
    if not ENGINE:
        QTimer.singleShot(0, lambda: done(None))
        return
    process = QProcess(owner)
    process.setProcessEnvironment(engine_environment())
    timer = QTimer(process)
    timer.setSingleShot(True)
    finished = [False]

    def finish(*_args) -> None:
        if finished[0]:
            return
        finished[0] = True
        timer.stop()
        result = None
        for line in reversed(bytes(process.readAllStandardOutput()).decode("utf-8", "replace").splitlines()):
            if line.startswith("{"):
                try:
                    value = json.loads(line)
                except ValueError:
                    continue
                if isinstance(value, dict):
                    result = value
                    break
        process.deleteLater()
        done(result)

    process.finished.connect(finish)
    process.errorOccurred.connect(lambda error: finish() if error == QProcess.ProcessError.FailedToStart else None)
    timer.timeout.connect(process.kill)
    timer.start(timeout_ms)
    process.start(ENGINE, [*ENGINE_LANGUAGE, *arguments])


def engine_environment() -> QProcessEnvironment:
    """ssh sa na heslo pýta cez dialóg systému (v KDE ksshaskpass), lebo okno nemá terminál."""
    env = QProcessEnvironment.systemEnvironment()
    if ON_WINDOWS:
        if not env.contains("HOME"):
            # ssh z MSYS2 hľadá ~/.ssh v HOME – nech je to profil používateľa vo Windowse.
            env.insert("HOME", str(Path.home()))
        # Programy z MSYS2 by inak samy rozvíjali * ? [ ] v argumentoch (názov „foto[1].jpg“ by sa zmenil na iný).
        env.insert("MSYS", "noglob")
    env.insert("RSC_SSH_PORTS", json.dumps({h: Servers.port(h) for h in Servers._load("sshPorts") if Servers.port(h)}))
    env.insert("RSC_SSH_KEYS", json.dumps({h: Servers.key(h) for h in Servers._load("sshKeys") if Servers.key(h)}))
    # Heslá v peňaženke systému: pýta sa toto okno samo (aj keď má plocha nastavený vlastný ssh-askpass).
    # Bez secret-tool ostáva ssh-askpass systému; RSC_SYSTEM_ASKPASS=1 ho vynúti.
    # So zákazom uložených hesiel vždy vlastný dialóg (bez ukladania): ssh-askpass plochy (ksshaskpass) by si heslo
    # vedel zapamätať v KWallete sám a zákaz by obišiel.
    blocked = not saved_passwords_allowed()
    own = askpass_script() if blocked or (Secrets.available() and not os.environ.get("RSC_SYSTEM_ASKPASS")) else None
    if blocked:
        env.insert("RSCC_SAVED_PASSWORDS", "off")
    if own:
        env.insert("SSH_ASKPASS", own)
    elif not env.contains("SSH_ASKPASS"):
        for helper in ("/usr/bin/ksshaskpass", "/usr/lib/ssh/x11-ssh-askpass", "/usr/bin/ssh-askpass"):
            if os.path.exists(helper):
                env.insert("SSH_ASKPASS", helper)
                break
    env.insert("SSH_ASKPASS_REQUIRE", "prefer")
    return env


# MARK: - Rýchle akcie s obrázkami (ako vo Finderi na macOS) ---------------------------------------

IMAGE_EXT = {"jpg", "jpeg", "jpe", "png", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp", "avif"}
# (kľúč, nadpis, prípona, formát pre QImageWriter)
CONVERT_FORMATS = [("jpeg", "JPEG", "jpg", b"jpeg"), ("png", "PNG", "png", b"png"), ("heic", "HEIC", "heic", b"heif"),
                   ("tiff", "TIFF", "tiff", b"tiff"), ("pdf", "PDF", "pdf", None)]
CONVERT_SIZES = [0, 3000, 1600, 800]
# Servery, o ktorých jadro pri výpise zistilo, že nemajú rsync (len počas behu okna).
HOSTS_WITHOUT_RSYNC: set[str] = set()


def is_image(path: str) -> bool:
    return os.path.splitext(path)[1][1:].lower() in IMAGE_EXT


def is_pdf(path: str) -> bool:
    return path.lower().endswith(".pdf")


# Dokumenty, ktoré sa dajú previesť do PDF: druh dokumentu (balík apt libreoffice-<druh>) a program z Microsoft Office.
OFFICE_EXT = {"doc": "writer", "docx": "writer", "odt": "writer", "rtf": "writer", "txt": "writer",
              "xls": "calc", "xlsx": "calc", "ods": "calc", "csv": "calc",
              "ppt": "impress", "pptx": "impress", "odp": "impress"}
MS_OFFICE_APP = {"writer": "Word", "calc": "Excel", "impress": "PowerPoint"}
FLATPAK_OFFICE = "org.libreoffice.LibreOffice"
OFFICE_LOG = "office-to-pdf.log"


def is_office(path: str) -> bool:
    return office_kind(path) is not None


def office_kind(path: str) -> str | None:
    return OFFICE_EXT.get(os.path.splitext(path)[1][1:].lower())


@dataclass(frozen=True)
class OfficeSuite:
    """Nájdený kancelársky balík. `engine`: „soffice“ (LibreOffice bez okna), „msoffice“ (Word, Excel a PowerPoint
    cez COM) alebo prázdny – balík je nainštalovaný, ale do PDF bez okna prevádzať nevie (WPS, ONLYOFFICE…)."""
    name: str
    engine: str = ""
    command: tuple = ()
    kinds: frozenset = frozenset(MS_OFFICE_APP)
    # Pracovný priečinok tam, kde ho balík vidí: Snap nevidí skryté priečinky v domove (~/.cache).
    work_root: str = ""

    def handles(self, kind: str | None) -> bool:
        return bool(self.engine) and kind in self.kinds


_OFFICE_SUITES: list[OfficeSuite] | None = None


def office_suites(refresh: bool = False) -> list[OfficeSuite]:
    """Nainštalované kancelárske balíky; tie, čo prevádzajú do PDF, sú vpredu v poradí, v akom sa použijú.
    Zistí sa raz za beh, `refresh` (Skontrolovať znova, chýbajúci balík) zistí znova."""
    global _OFFICE_SUITES
    if _OFFICE_SUITES is None or refresh:
        found = windows_office_suites() if ON_WINDOWS else unix_office_suites()
        _OFFICE_SUITES = [s for s in found if s.engine] + [s for s in found if not s.engine]
    return _OFFICE_SUITES


def flatpak_apps() -> set[str]:
    """Aplikácie z Flatpaku (systémové aj používateľove)."""
    if not shutil.which("flatpak"):
        return set()
    try:
        result = subprocess.run(["flatpak", "list", "--app", "--columns=application"], capture_output=True, text=True,
                                timeout=20, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return set()
    return set(result.stdout.split())


def libreoffice_appimage() -> str | None:
    """LibreOffice ako AppImage: zo spúšťača v ponuke (.desktop) alebo z ~/Applications – teda len odtiaľ, kam ho
    používateľ dal zámerne. Stiahnuté súbory (~/Downloads) sa nehľadajú: appka by spustila čokoľvek s takým menom."""
    home = Path.home()
    for folder in (home / ".local" / "share" / "applications", Path("/usr/share/applications")):
        try:
            entries = [p for p in folder.glob("*.desktop") if "office" in p.name.lower() or "appimage" in p.name.lower()]
        except OSError:
            continue
        for entry in entries:
            try:
                text = entry.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            match = re.search(r"^Exec=\"?([^\"\n]+?\.AppImage)\"?(\s|$)", text, re.MULTILINE | re.IGNORECASE)
            if match and "libreoffice" in text.lower() and os.access(match.group(1), os.X_OK):
                return match.group(1)
    try:
        for path in sorted((home / "Applications").glob("*.AppImage"), reverse=True):
            if "libreoffice" in path.name.lower() and os.access(path, os.X_OK):
                return str(path)
    except OSError:
        pass
    return None


def unix_office_suites() -> list[OfficeSuite]:
    """LibreOffice zo systému (apt, rpm, /opt), z Flatpaku, zo Snapu a ako AppImage; ďalšie balíky len na informáciu."""
    suites: list[OfficeSuite] = []

    def in_snap(path: str) -> bool:
        # /snap/bin/libreoffice je odkaz na /usr/bin/snap – spúšťa sa inak, s vlastným pracovným priečinkom.
        return path.startswith("/snap/") or os.path.basename(os.path.realpath(path)) == "snap"

    candidates = [shutil.which("soffice"), shutil.which("libreoffice"),
                  *(str(p) for p in sorted(Path("/opt").glob("libreoffice*/program/soffice"), reverse=True)),
                  "/usr/lib/libreoffice/program/soffice", "/usr/lib64/libreoffice/program/soffice",
                  "/Applications/LibreOffice.app/Contents/MacOS/soffice"]
    native = next((c for c in candidates if c and os.path.isfile(c) and not in_snap(c)), None)
    if native:
        suites.append(OfficeSuite("LibreOffice", "soffice", (native,)))
    flatpaks = flatpak_apps()
    if FLATPAK_OFFICE in flatpaks:
        # Vo Flatpaku je v PATH len „libreoffice“ (soffice tam nie je); argumenty odovzdá ďalej.
        suites.append(OfficeSuite("LibreOffice (Flatpak)", "soffice", ("flatpak", "run", "--command=libreoffice", FLATPAK_OFFICE)))
    if os.path.exists("/snap/bin/libreoffice"):
        suites.append(OfficeSuite("LibreOffice (Snap)", "soffice", ("/snap/bin/libreoffice",),
                                  work_root=str(Path.home() / "snap" / "libreoffice" / "common" / "rsync-commander")))
    appimage = libreoffice_appimage()
    if appimage:
        suites.append(OfficeSuite("LibreOffice (AppImage)", "soffice", (appimage,)))
    # Otvoria dokumenty, ale do PDF bez okna (z príkazového riadka) prevádzať nevedia.
    others = (("WPS Office", ("wps", "et", "wpp"), "com.wps.Office", ("/opt/kingsoft/wps-office",)),
              ("ONLYOFFICE", ("onlyoffice-desktopeditors", "desktopeditors"), "org.onlyoffice.desktopeditors",
               ("/opt/onlyoffice/desktopeditors",)),
              ("SoftMaker Office / FreeOffice", ("textmaker24", "textmaker21", "textmaker18", "freeoffice-textmaker"), "",
               ("/usr/share/freeoffice2024", "/usr/share/freeoffice2021", "/usr/share/officeplus")),
              ("Calligra", ("calligrawords",), "", ()))
    for name, commands, flatpak, folders in others:
        if (any(shutil.which(c) or os.path.exists(f"/snap/bin/{c}") for c in commands) or (flatpak and flatpak in flatpaks)
                or any(os.path.isdir(f) for f in folders)):
            suites.append(OfficeSuite(name))
    return suites


def windows_office_suites() -> list[OfficeSuite]:
    """Microsoft Office (Word, Excel, PowerPoint cez COM) má prednosť, potom LibreOffice; WPS a ONLYOFFICE na informáciu."""
    import winreg

    def registered(progid: str) -> bool:
        try:
            winreg.CloseKey(winreg.OpenKey(winreg.HKEY_CLASSES_ROOT, progid + r"\CLSID"))
            return True
        except OSError:
            return False

    suites: list[OfficeSuite] = []
    kinds = frozenset(kind for kind, app in MS_OFFICE_APP.items() if registered(app + ".Application"))
    if kinds:
        apps = ", ".join(app for kind, app in MS_OFFICE_APP.items() if kind in kinds)
        suites.append(OfficeSuite(f"Microsoft Office ({apps})", "msoffice", kinds=kinds))
    program_files = [os.environ.get(v, "") for v in ("ProgramFiles", "ProgramFiles(x86)", "ProgramW6432")]
    soffice = shutil.which("soffice") or next(
        (p for p in (os.path.join(f, "LibreOffice", "program", "soffice.exe") for f in program_files if f) if os.path.isfile(p)), None)
    if soffice:
        suites.append(OfficeSuite("LibreOffice", "soffice", (soffice,)))
    local = os.environ.get("LOCALAPPDATA", "")
    if registered("KWPS.Application") or any(os.path.isdir(os.path.join(f, "Kingsoft")) for f in [*program_files, local] if f):
        suites.append(OfficeSuite("WPS Office"))
    if any(os.path.isdir(os.path.join(f, "ONLYOFFICE")) for f in program_files if f):
        suites.append(OfficeSuite("ONLYOFFICE"))
    return suites


def office_suite_for(path: str) -> OfficeSuite | None:
    kind = office_kind(path)
    return next((s for s in office_suites() if s.handles(kind)), None)


def office_missing(paths: list[str]) -> list[str]:
    """Dokumenty, ktoré tu nič neprevedie do PDF."""
    return [p for p in paths if is_office(p) and office_suite_for(p) is None]


def office_others_note() -> str:
    """Nainštalované balíky, ktoré do PDF bez okna prevádzať nevedia – aby bolo jasné, prečo ich appka nepoužije."""
    names = [s.name for s in office_suites() if not s.engine]
    return T("%s je nainštalovaný, ale dokumenty do PDF bez okna prevádzať nevie.") % ", ".join(names) if names else ""


def office_missing_text(paths: list[str]) -> str:
    """Čo treba nainštalovať, aby sa dali tieto dokumenty previesť do PDF."""
    if ON_WINDOWS:
        apps = [MS_OFFICE_APP[k] for k in MS_OFFICE_APP if any(office_kind(p) == k for p in paths)]
        text = T("Na prevod do PDF treba %s z Microsoft Office alebo LibreOffice.") % ", ".join(apps) + "\n\n" + \
            T("LibreOffice nainštalujete zo stránky libreoffice.org alebo príkazom:\n\nwinget install TheDocumentFoundation.LibreOffice")
    else:
        text = T("Na prevod dokumentov do PDF treba LibreOffice (z balíkov systému, Flatpak, Snap alebo AppImage).")
    note = office_others_note()
    return text + ("\n\n" + note if note else "")


def office_menu_note(paths: list[str]) -> str:
    """Poznámka k položke Vytvoriť PDF, keď dokumenty nemá čo previesť: položka je potom zošednutá a hovorí, čo
    treba doinštalovať (rovnako na každom systéme; príkaz je v Pomocných nástrojoch). Inak prázdne."""
    if not office_missing(paths):
        return ""
    office_suites(refresh=True)  # balík mohol medzitým pribudnúť
    if not office_missing(paths):
        return ""
    return T("(treba Microsoft Office alebo LibreOffice)") if ON_WINDOWS else T("(treba LibreOffice)")


def office_packages(paths: list[str]) -> list[str]:
    """Balíky apt, ktoré treba na prevod týchto dokumentov (libreoffice-writer, -calc, -impress)."""
    return sorted({f"libreoffice-{office_kind(p)}" for p in paths if is_office(p)})


def office_work_dir(paths: list[str] = ()) -> str:
    """Dočasný priečinok na prevod: tam, kde ho LibreOffice vidí. Flatpak nevidí systémové /tmp (preto ~/.cache),
    Snap nevidí skryté priečinky v domove (preto ~/snap/libreoffice/common)."""
    roots = [s.work_root for s in (office_suite_for(p) for p in paths) if s and s.work_root]
    if roots:
        root = Path(roots[0])
    elif ON_WINDOWS or sys.platform == "darwin":
        return tempfile.mkdtemp(prefix="rsc-office-")
    else:
        root = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "rsync-commander"
    root.mkdir(parents=True, exist_ok=True)
    return tempfile.mkdtemp(prefix="office-", dir=root)


# Word, Excel a PowerPoint bez okna: dokument len na čítanie, export do PDF, zavrieť. Program sa zavrie, len ak
# v ňom nebolo nič otvorené (inak by appka zavrela rozrobenú prácu). Heslo navyše: chránený dokument skončí
# chybou namiesto okna s otázkou na heslo. Makrá sú počas prevodu vypnuté (AutomationSecurity 3, vo Worde aj
# automatické makrá, v Exceli udalosti) – dokument z internetu nesmie pri prevode nič spustiť; potom sa
# nastavenie vráti, lebo program mohol byť otvorený používateľom.
# Vlastný profil LibreOffice pre prevod do PDF: nič zo siete (obrázky, prepojené súbory či tabuľky z webu by
# autorovi prezradili, že a odkiaľ dokument otvorili), žiadne aktualizácie prepojení, žiadne makrá.
# Rovnaké nastavenia ako QuickActions.officeLockdown na Macu.
OFFICE_LOCKDOWN = """<?xml version="1.0" encoding="UTF-8"?>
<oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="BlockUntrustedRefererLinks" oor:op="fuse"><value>true</value></prop></item>
<item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="DisableMacrosExecution" oor:op="fuse"><value>true</value></prop></item>
<item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="MacroSecurityLevel" oor:op="fuse"><value>3</value></prop></item>
<item oor:path="/org.openoffice.Office.Writer/Content/Update"><prop oor:name="Link" oor:op="fuse"><value>2</value></prop></item>
<item oor:path="/org.openoffice.Office.Calc/Content/Update"><prop oor:name="Link" oor:op="fuse"><value>1</value></prop></item>
</oor:items>
"""


def lock_down_office(profile: Path) -> None:
    user = profile / "user"
    user.mkdir(parents=True, exist_ok=True)
    (user / "registrymodifications.xcu").write_text(OFFICE_LOCKDOWN, encoding="utf-8")


MS_OFFICE_SCRIPT = r"""
$ErrorActionPreference = 'Stop'
$in = $env:RSC_OFFICE_IN; $out = $env:RSC_OFFICE_OUT; $name = $env:RSC_OFFICE_APP
$app = New-Object -ComObject "$name.Application"
$mine = $false
$security = $app.AutomationSecurity
$app.AutomationSecurity = 3
try {
  switch ($name) {
    'Word' {
      $mine = $app.Documents.Count -eq 0
      $app.DisplayAlerts = 0
      $app.WordBasic.DisableAutoMacros(1)
      $links = $app.Options.UpdateLinksAtOpen
      $app.Options.UpdateLinksAtOpen = $false
      $doc = $app.Documents.Open($in, $false, $true, $false, 'rsc-no-password')
      try { $doc.ExportAsFixedFormat($out, 17) } finally { $doc.Close(0); $app.WordBasic.DisableAutoMacros(0); $app.Options.UpdateLinksAtOpen = $links }
    }
    'Excel' {
      $mine = $app.Workbooks.Count -eq 0
      $app.DisplayAlerts = $false
      $events = $app.EnableEvents
      $app.EnableEvents = $false
      $book = $app.Workbooks.Open($in, 0, $true, [Reflection.Missing]::Value, 'rsc-no-password')
      try { $book.ExportAsFixedFormat(0, $out) } finally { $book.Close($false); $app.EnableEvents = $events }
    }
    'PowerPoint' {
      $mine = $app.Presentations.Count -eq 0
      $show = $app.Presentations.Open($in, -1, 0, 0)
      try { $show.SaveAs($out, 32) } finally { $show.Close() }
    }
  }
} finally {
  $app.AutomationSecurity = $security
  if ($mine) { $app.Quit() }
  [void][Runtime.InteropServices.Marshal]::ReleaseComObject($app)
}
"""


def office_log(suite: OfficeSuite, what: str, output: str) -> Path | None:
    """Celý výstup nepodareného prevodu do logu (v hláške je len prvý riadok)."""
    try:
        LOGS_FOLDER.mkdir(parents=True, exist_ok=True)
        log = LOGS_FOLDER / OFFICE_LOG
        if log.exists() and log.stat().st_size > 512_000:
            os.replace(log, log.with_suffix(".old.log"))
        with log.open("a", encoding="utf-8") as handle:
            handle.write(f"=== {time.strftime('%Y-%m-%d %H:%M:%S')} {suite.name}\n{what}\n{output.strip()}\n\n")
        return log
    except OSError:
        return None


def office_detail(output: str) -> str:
    """Prvý užitočný riadok výstupu (LibreOffice pred chybou vypisuje varovania, napr. o Jave)."""
    lines = [line.strip() for line in output.splitlines() if line.strip()]
    useful = [line for line in lines if not line.lower().startswith(("warning", "javaldx"))]
    return (useful or lines or [""])[0][:200]


def office_to_pdf(path: str, folder: str) -> str:
    """Prevedie dokument do PDF v `folder` (LibreOffice bez okna alebo Microsoft Office cez COM). Dokument sa najprv
    skopíruje pod jednoduchým menom: Flatpak a Snap nemusia vidieť pôvodné miesto (napr. /tmp, /media) a niektoré
    verzie zle znášajú diakritiku v ceste. LibreOffice má vlastný profil, aby to fungovalo aj vtedy, keď je práve
    otvorený (inak by sa príkaz potichu pripojil k nemu a nič nevytvoril)."""
    kind, base = office_kind(path), os.path.basename(path)
    suite = office_suite_for(path)
    if suite is None:
        raise RuntimeError(office_missing_text([path]))
    job = Path(tempfile.mkdtemp(prefix="doc-", dir=folder))
    source = job / ("document" + os.path.splitext(path)[1].lower())
    shutil.copyfile(path, source)
    out = job / "document.pdf"
    if suite.engine == "msoffice":
        script = base64.b64encode(MS_OFFICE_SCRIPT.encode("utf-16-le")).decode()
        command = [POWERSHELL, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-EncodedCommand", script]
        env = {**os.environ, "RSC_OFFICE_APP": MS_OFFICE_APP[kind], "RSC_OFFICE_IN": str(source), "RSC_OFFICE_OUT": str(out)}
        what = f"{MS_OFFICE_APP[kind]}: {path}"
    else:
        profile = Path(folder) / "profile"
        try:
            lock_down_office(profile)
        except OSError:
            pass
        command = [*suite.command, f"-env:UserInstallation={profile.as_uri()}", "--headless", "--norestore", "--nologo",
                   "--convert-to", "pdf", "--outdir", str(job), str(source)]
        env = None
        what = f"{path}\n$ " + " ".join(shlex.quote(c) for c in command)
    failed = T("„%s“ sa nepodarilo previesť do PDF (%s).") % (base, suite.name)
    try:
        result = subprocess.run(command, capture_output=True, text=True, errors="replace", timeout=300,
                                stdin=subprocess.DEVNULL, env=env, **NO_WINDOW)
        output = (result.stderr or "") + (result.stdout or "")
    except subprocess.TimeoutExpired:
        office_log(suite, what, "timeout 300 s")
        raise RuntimeError(failed + " " + T("Trvalo to viac ako 5 minút.")) from None
    except OSError as error:
        office_log(suite, what, str(error))
        raise RuntimeError(failed + " " + str(error)) from None
    if not out.is_file() or out.stat().st_size == 0:
        log = office_log(suite, what, f"exit {result.returncode}\n{output}")
        detail = office_detail(output)
        raise RuntimeError(failed + (" " + detail if detail else "") +
                           ("\n\n" + T("Podrobnosti sú v logu: %s") % log if log else ""))
    return str(out)


def free_path(folder: str, base: str, ext: str) -> str:
    """„meno.ext“, inak „meno 2.ext“, „meno 3.ext“… ako na macOS."""
    candidate, n = os.path.join(folder, f"{base}.{ext}"), 2
    while os.path.lexists(candidate):
        candidate, n = os.path.join(folder, f"{base} {n}.{ext}"), n + 1
    return candidate


POWERSHELL = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")

# HEIC na Windowse cez systémový dekodér (rozšírenia „HEIF Image Extensions“ a „HEVC Video Extensions“
# z Microsoft Store): appka nepribaľuje vlastný kodek HEVC (patenty, licencia GPL kodéru x265).
# Dekodér sám použije otočenie z fotky; orientácia z metadát sa uplatní, len ak ju ešte hlási.
WINDOWS_HEIC_SCRIPT = r"""
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore
$s = [IO.File]::OpenRead($env:RSC_IMG_IN)
try {
  $d = [Windows.Media.Imaging.BitmapDecoder]::Create($s, [Windows.Media.Imaging.BitmapCreateOptions]::None, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
  [Windows.Media.Imaging.BitmapSource]$b = $d.Frames[0]
  $o = 1; try { $q = $d.Frames[0].Metadata.GetQuery('System.Photo.Orientation'); if ($q) { $o = [int]$q } } catch {}
  $angle = @{1 = 0; 2 = 0; 3 = 180; 4 = 180; 5 = 270; 6 = 90; 7 = 90; 8 = 270}[$o]
  if ($angle -or ($o -in 2, 4, 5, 7)) {
    $g = New-Object Windows.Media.TransformGroup
    if ($o -in 2, 4, 5, 7) { $g.Children.Add((New-Object Windows.Media.ScaleTransform(-1, 1))) }
    if ($angle) { $g.Children.Add((New-Object Windows.Media.RotateTransform($angle))) }
    $b = New-Object Windows.Media.Imaging.TransformedBitmap($b, $g)
  }
  $e = New-Object Windows.Media.Imaging.PngBitmapEncoder
  $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($b))
  $f = [IO.File]::Create($env:RSC_IMG_OUT)
  try { $e.Save($f) } finally { $f.Close() }
} finally { $s.Close() }
"""
# Malá vlastná fotka HEIC (120 × 80) na zistenie, či systém HEIC prečíta.
HEIC_SAMPLE = "AAAAJGZ0eXBoZWljAAAAAG1pZjFNaVBybWlhZk1pSEJoZWljAAABwm1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAHBpY3QAAAAAAAAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAADnBpdG0AAAAAAAEAAAA4aWluZgAAAAAAAgAAABVpbmZlAgAAAAABAABodmMxAAAAABVpbmZlAgAAAQACAABFeGlmAAAAABppcmVmAAAAAAAAAA5jZHNjAAIAAQABAAAA5WlwcnAAAADEaXBjbwAAABNjb2xybmNseAACAAIABoAAAAAMY2xsaQDLAEAAAAAUaXNwZQAAAAAAAAB4AAAAUAAAAAlpcm90AAAAABBwaXhpAAAAAAMICAgAAABwaHZjQwEDcAAAALAAAAAAAB7wAPz9+PgAAAsDoAABABdAAQwB//8DcAAAAwCwAAADAAADAB5wJKEAAQAiQgEBA3AAAAMAsAAAAwAAAwAeoBQgUcK+Ie5FlU3AgIGAIKIAAQAJRAHAYXLIQFMkAAAAGWlwbWEAAAAAAAAAAQABBoECAwWGhAAAACxpbG9jAAAAAEQAAAIAAQAAAAEAAAIaAAAAXgACAAAAAQAAAfYAAAAkAAAAAW1kYXQAAAAAAAAAkgAAAAZFeGlmAABNTQAqAAAACAABARIAAwAAAAEAAQAAAAAAAAAAAFooAa+zYNxGgXz//lu56/8TH//2zvw/MWQMR6U/5WdvwYf//4qu+FT3T2RLRWded6h/4i6v/CBvDF0HQmHF38+0XJ5rQdRklH8rIcuTjiytXXil4DUvMAAaINQ="
HEIC_STORE = {"HEIF Image Extensions": "ms-windows-store://pdp/?ProductId=9PMMSR1CGPWG",
              "HEVC Video Extensions": "ms-windows-store://pdp/?ProductId=9NMZLZ57R3T7"}
_windows_heic: bool | None = None


def windows_heic_to_png(path: str, out: str) -> bool:
    """HEIC → PNG cez systémový dekodér Windowsu; False, keď chýbajú rozšírenia alebo súbor nie je obrázok."""
    script = base64.b64encode(WINDOWS_HEIC_SCRIPT.encode("utf-16-le")).decode()
    try:
        result = subprocess.run([POWERSHELL, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-EncodedCommand", script],
                                capture_output=True, timeout=120, stdin=subprocess.DEVNULL,
                                env={**os.environ, "RSC_IMG_IN": path, "RSC_IMG_OUT": out}, **NO_WINDOW)
    except (OSError, subprocess.TimeoutExpired):
        return False
    return result.returncode == 0 and os.path.exists(out) and os.path.getsize(out) > 0


def windows_heic() -> bool:
    """Prečíta Windows HEIC? Skúsi to raz na vzorke (výsledok sa pamätá do ďalšieho zistenia)."""
    global _windows_heic
    if _windows_heic is None:
        with tempfile.TemporaryDirectory(prefix="rsc-heif-") as folder:
            sample = os.path.join(folder, "a.heic")
            with open(sample, "wb") as handle:
                handle.write(base64.b64decode(HEIC_SAMPLE))
            _windows_heic = windows_heic_to_png(sample, os.path.join(folder, "a.png"))
    return _windows_heic


def offer_windows_heic(parent: QWidget, then) -> None:
    """Windows bez rozšírení pre HEIC: odkaz do Microsoft Store, potom skúsiť znova."""
    global _windows_heic
    box = QMessageBox(QMessageBox.Icon.Information, "Rsync Commander", T("Fotky HEIC Windows otvorí až s rozšíreniami z Microsoft Store"), parent=parent)
    box.setInformativeText(T("Nainštalujte „HEIF Image Extensions“ a „HEVC Video Extensions“ (to druhé môže byť v Store platené). Potom kliknite na Skúsiť znova."))
    store = box.addButton(T("Otvoriť Microsoft Store"), QMessageBox.ButtonRole.ActionRole)
    again = box.addButton(T("Skúsiť znova"), QMessageBox.ButtonRole.AcceptRole)
    box.addButton(QMessageBox.StandardButton.Cancel)
    while True:
        box.exec()
        if box.clickedButton() is store:
            for link in HEIC_STORE.values():
                open_external(link)
            continue
        if box.clickedButton() is again:
            _windows_heic = None
            if windows_heic():
                then()
                return
            continue
        return


def pdf_library():
    """pypdf (pribalené na Windowse, kde pdfunite ani qpdf nie je); None, ak chýba."""
    try:
        import pypdf
    except ImportError:
        return None
    return pypdf


def heic_writable() -> bool:
    """Uložiť do HEIC: doplnok Qt alebo heif-enc (Linux). Systémový kodér Windowsu sa z appky použiť nedá."""
    from PySide6.QtGui import QImageWriter
    formats = {bytes(f).lower() for f in QImageWriter.supportedImageFormats()}
    return b"heif" in formats or b"heic" in formats or shutil.which("heif-enc") is not None


def heic_readable() -> bool:
    formats = {bytes(f).lower() for f in QImageReader.supportedImageFormats()}
    return (b"heif" in formats or b"heic" in formats or shutil.which("heif-convert") is not None
            or (ON_WINDOWS and windows_heic()))


def is_heic(path: str) -> bool:
    return os.path.splitext(path)[1].lower() in (".heic", ".heif", ".avif")


def pdf_merge_tool() -> str | None:
    return shutil.which("pdfunite") or shutil.which("qpdf") or ("pypdf" if pdf_library() else None)


def apt_installer() -> list[str] | None:
    """Príkaz na inštaláciu balíkov s grafickým oknom na heslo (pkexec), ak je systém s apt."""
    apt = "/usr/bin/apt-get"
    if shutil.which("pkexec") and os.path.exists(apt):
        return ["pkexec", apt, "install", "-y"]
    return None


def offer_packages(parent: QWidget, packages: list[str], reason: str, then, note: str = "") -> None:
    """Chýba balík: ponúkne ho nainštalovať (systém si vypýta heslo) a potom zavolá `then`.
    Bez pkexec alebo apt ukáže príkaz, ktorý treba spustiť ručne. `note` je veta navyše (napr. prečo nestačí WPS)."""
    command = "sudo apt install " + " ".join(packages)
    installer = apt_installer()
    box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander",
                      T("Na %s treba balík %s") % (reason, ", ".join(packages)), parent=parent)
    if installer is None:
        box.setIcon(QMessageBox.Icon.Information)
        box.setInformativeText((note + "\n\n" if note else "") + T("Nainštalujte ho v Termináli:\n\n%s") % command)
        box.exec()
        return
    box.setInformativeText((note + "\n\n" if note else "") + T("Nainštalovať ho teraz? Systém si vypýta heslo správcu."))
    go = box.addButton(T("Nainštalovať"), QMessageBox.ButtonRole.AcceptRole)
    box.addButton(QMessageBox.StandardButton.Cancel)
    box.setDefaultButton(go)
    box.exec()
    if box.clickedButton() is not go:
        return
    process = QProcess(parent)
    process.setProcessChannelMode(QProcess.ProcessChannelMode.MergedChannels)

    def finished(code, _status) -> None:
        output = bytes(process.readAll()).decode("utf-8", "replace").strip()
        process.deleteLater()
        if code == 0:
            then()
        elif code not in (126, 127):  # 126/127: okno na heslo zavreté
            QMessageBox.warning(parent, T("Inštalácia sa nepodarila"),
                                T("Skúste to v Termináli:\n\n%s") % command + "\n\n" + output[-600:])
    process.finished.connect(finished)
    process.start(installer[0], installer[1:] + packages)


def read_image(path: str):
    """Obrázok s otočením podľa EXIF. HEIC bez doplnku pre Qt skúsi cez heif-convert (libheif-examples)."""
    from PySide6.QtGui import QImage
    reader = QImageReader(path)
    reader.setAutoTransform(True)
    image = reader.read()
    if image.isNull() and os.path.splitext(path)[1].lower() in (".heic", ".heif", ".avif") and shutil.which("heif-convert"):
        with tempfile.TemporaryDirectory(prefix="rsc-heif-") as folder:
            out = os.path.join(folder, "a.png")
            subprocess.run(["heif-convert", path, out], capture_output=True)
            image = QImage(out) if os.path.exists(out) else QImage()
            image = image.copy()
    if image.isNull() and is_heic(path) and ON_WINDOWS:
        with tempfile.TemporaryDirectory(prefix="rsc-heif-") as folder:
            out = os.path.join(folder, "a.png")
            image = QImage(out).copy() if windows_heic_to_png(path, out) else QImage()
    if image.isNull():
        hint = (T(" Pre HEIC nainštalujte z Microsoft Store rozšírenia HEIF Image Extensions a HEVC Video Extensions.") if ON_WINDOWS
                else T(" Pre HEIC nainštalujte balík libheif-examples alebo kimageformat-plugins.")) \
            if os.path.splitext(path)[1].lower() in (".heic", ".heif", ".avif") else ""
        raise RuntimeError(T("„%s“ sa nedá otvoriť ako obrázok.") % os.path.basename(path) + hint)
    return image


def write_image(image, target: str, key: str, quality: int) -> None:
    from PySide6.QtGui import QImageWriter
    fmt = next(f for k, _, _, f in CONVERT_FORMATS if k == key)
    if key == "pdf":
        images_to_pdf([image], target)
        return
    if key == "jpeg" and image.hasAlphaChannel():
        # JPEG nemá priehľadnosť: podklad biely, ako pri prevode v macOS.
        from PySide6.QtGui import QImage
        flat = QImage(image.size(), QImage.Format.Format_RGB32)
        flat.fill(QColor("white"))
        painter = QPainter(flat)
        painter.drawImage(0, 0, image)
        painter.end()
        image = flat
    writer = QImageWriter(target, fmt)
    if quality > 0 and key in ("jpeg", "heic"):
        writer.setQuality(quality)
    if writer.canWrite() and writer.write(image):
        return
    if key == "heic" and shutil.which("heif-enc"):
        with tempfile.TemporaryDirectory(prefix="rsc-heif-") as folder:
            png = os.path.join(folder, "a.png")
            image.save(png, "PNG")
            result = subprocess.run(["heif-enc", "-q", str(quality or 50), "-o", target, png], capture_output=True, text=True)
            if result.returncode == 0 and os.path.exists(target):
                return
    if os.path.exists(target):
        os.remove(target)
    raise RuntimeError(T("„%s“ sa nepodarilo previesť.") % os.path.basename(target) + " " + (writer.errorString() or ""))


def images_to_pdf(images: list, target: str) -> None:
    """Každý obrázok na vlastnú stranu presne jeho veľkosti (72 bodov = 1 palec ako pri sips v macOS)."""
    from PySide6.QtCore import QMarginsF, QSizeF, QRectF
    from PySide6.QtGui import QPageLayout, QPageSize, QPdfWriter
    writer = QPdfWriter(target)
    writer.setResolution(72)
    painter = None
    for i, image in enumerate(images):
        size = QPageSize(QSizeF(image.width(), image.height()), QPageSize.Unit.Point, "", QPageSize.SizeMatchPolicy.ExactMatch)
        writer.setPageLayout(QPageLayout(size, QPageLayout.Orientation.Portrait, QMarginsF(0, 0, 0, 0)))
        if painter is None:
            painter = QPainter(writer)
        else:
            writer.newPage()
        if not painter.isActive():
            raise RuntimeError(T("Súbor sa nepodarilo uložiť do „%s“.") % os.path.dirname(target))
        painter.drawImage(QRectF(0, 0, image.width(), image.height()), image)
    if painter is not None:
        painter.end()
        if not os.path.exists(target) or not os.path.getsize(target):
            raise RuntimeError(T("Súbor sa nepodarilo uložiť do „%s“.") % os.path.dirname(target))


def convert_images(paths: list[str], key: str, quality: int, max_side: int) -> list[str]:
    ext = next(e for k, _, e, _ in CONVERT_FORMATS if k == key)
    made = []
    for path in paths:
        image = read_image(path)
        if max_side and max(image.width(), image.height()) > max_side:
            image = image.scaled(max_side, max_side, Qt.AspectRatioMode.KeepAspectRatio, Qt.TransformationMode.SmoothTransformation)
        base = os.path.splitext(os.path.basename(path))[0]
        target = free_path(os.path.dirname(path), base, ext)
        write_image(image, target, key, quality)
        made.append(target)
    return made


# MARK: - Rozpoznať text (OCR na tomto počítači) -------------------------------------------------------------

OCR_LANGS = {"sk": "slk", "cs": "ces", "en": "eng", "fr": "fra", "es": "spa", "pl": "pol"}

WINDOWS_OCR_SCRIPT = r'''
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq "AsTask" -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq "IAsyncOperation``1" })[0]
function Await($operation, [Type]$type) {
    $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
    $task.Wait(-1) | Out-Null
    $task.Result
}
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if ($null -eq $engine) { [Console]::Error.WriteLine("no-ocr-language"); exit 3 }
foreach ($path in Get-Content -LiteralPath $args[0] -Encoding UTF8) {
    $file = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($path)) ([Windows.Storage.StorageFile])
    $stream = Await ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    $decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $bitmap = Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
    $result = Await ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
    $stream.Dispose()
    foreach ($line in $result.Lines) { [Console]::Out.WriteLine($line.Text) }
    [Console]::Out.WriteLine("@@rsc-page@@")
}
'''


def ocr_flatten(image, target: str) -> None:
    """Obrázok na OCR: 8 bitov RGB na bielom pozadí (priehľadné PDF a 16-bitové PNG OCR Windowsu nečíta)."""
    from PySide6.QtGui import QImage, QPainter
    flat = QImage(image.size(), QImage.Format.Format_RGB32)
    flat.fill(Qt.GlobalColor.white)
    painter = QPainter(flat)
    painter.drawImage(0, 0, image)
    painter.end()
    flat.save(target, "PNG")


def ocr_tool() -> str | None:
    """Čím sa rozpoznáva text: na Windowse OCR systému (Windows.Media.Ocr), inde tesseract, ak je nainštalovaný."""
    if ON_WINDOWS:
        return "windows"
    return os.environ.get("RSYNCCOMMANDER_TESSERACT") or shutil.which("tesseract")


def ocr_languages(tool: str) -> str:
    """Jazyky pre tesseract: jazyk appky, slovenčina, čeština, angličtina… – len tie, ktoré sú nainštalované."""
    try:
        listed = subprocess.run([tool, "--list-langs"], capture_output=True, text=True, timeout=20, **NO_WINDOW).stdout.split()
    except (OSError, subprocess.SubprocessError):
        listed = []
    wanted = [OCR_LANGS.get(LANG_CODE, "eng"), "slk", "ces", "eng", "fra", "spa", "pol", "deu"]
    chosen = [w for i, w in enumerate(wanted) if w in listed and w not in wanted[:i]]
    return "+".join(chosen[:4]) or "eng"


def ocr_images(pngs: list[str]) -> list[str]:
    """Text každého obrázka (PNG) zo zoznamu, v tom istom poradí."""
    tool = ocr_tool()
    if not tool:
        raise RuntimeError(T("Na rozpoznanie textu treba tesseract: sudo apt install tesseract-ocr tesseract-ocr-slk"))
    if tool == "windows":
        with tempfile.TemporaryDirectory(prefix="rsc-ocr-") as folder:
            listing = os.path.join(folder, "files.txt")
            script = os.path.join(folder, "ocr.ps1")
            Path(listing).write_text("\n".join(pngs) + "\n", encoding="utf-8-sig")
            Path(script).write_text(WINDOWS_OCR_SCRIPT, encoding="utf-8-sig")
            done = subprocess.run([POWERSHELL, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script, listing],
                                  capture_output=True, timeout=600, **NO_WINDOW)
        output = done.stdout.decode("utf-8", "replace").replace("\r\n", "\n")
        if done.returncode == 3:
            raise RuntimeError(T("Windows nemá nainštalované rozpoznávanie textu pre jazyk systému (Nastavenia → Čas a jazyk → Jazyk)."))
        if done.returncode != 0:
            raise RuntimeError(T("Rozpoznanie textu zlyhalo: %s") % done.stderr.decode("utf-8", "replace").strip()[-400:])
        pages = output.split("@@rsc-page@@\n")
        return [p.strip() for p in pages[:len(pngs)]] + [""] * max(0, len(pngs) - len(pages))
    languages = ocr_languages(tool)
    texts = []
    for png in pngs:
        done = subprocess.run([tool, png, "stdout", "-l", languages], capture_output=True, timeout=600, **NO_WINDOW)
        if done.returncode != 0:
            raise RuntimeError(T("Rozpoznanie textu zlyhalo: %s") % done.stderr.decode("utf-8", "replace").strip()[-400:])
        texts.append(done.stdout.decode("utf-8", "replace").strip())
    return texts


WINDOWS_PDF_SCRIPT = r'''
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$methods = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq "AsTask" -and $_.GetParameters().Count -eq 1 }
$asTask = ($methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq "IAsyncOperation``1" })[0]
$asAction = ($methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq "IAsyncAction" })[0]
function Await($operation, [Type]$type) {
    $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
    $task.Wait(-1) | Out-Null
    $task.Result
}
function AwaitAction($action) { $asAction.Invoke($null, @($action)).Wait(-1) | Out-Null }
$null = [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
$null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]
$file = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync($args[0])) ([Windows.Storage.StorageFile])
$document = Await ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($file)) ([Windows.Data.Pdf.PdfDocument])
$folder = Await ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($args[1])) ([Windows.Storage.StorageFolder])
$indices = if ($args[2] -eq "all") { 0..([int]$document.PageCount - 1) } else { $args[2] -split "," }
foreach ($index in $indices) {
    $page = $document.GetPage([uint32]$index)
    $scale = [Math]::Min(3.0, 2400 / [Math]::Max([Math]::Max($page.Size.Width, $page.Size.Height), 1))
    $options = New-Object Windows.Data.Pdf.PdfPageRenderOptions
    $options.DestinationWidth = [uint32]($page.Size.Width * $scale)
    $target = Await ($folder.CreateFileAsync("page-$index.png", [Windows.Storage.CreationCollisionOption]::ReplaceExisting)) ([Windows.Storage.StorageFile])
    $stream = Await ($target.OpenAsync([Windows.Storage.FileAccessMode]::ReadWrite)) ([Windows.Storage.Streams.IRandomAccessStream])
    AwaitAction ($page.RenderToStreamAsync($stream, $options))
    $stream.Dispose()
    $page.Dispose()
}
'''


def ocr_pdf_pages(path: str, folder: str) -> list[tuple[str | None, str | None]]:
    """Strany PDF: (text, None), keď strana text už má, inak (None, PNG na rozpoznanie).
    Windows: text strán cez pribalené pypdf, vykreslenie cez systémové Windows.Data.Pdf; Linux: poppler-utils."""
    if ON_WINDOWS:
        library = pdf_library()
        try:
            texts: list[str] | None = [(page.extract_text() or "") for page in library.PdfReader(path).pages] if library else None
        except Exception:  # noqa: BLE001 – PDF, ktoré pypdf neprečíta: vykreslia sa všetky strany
            texts = None
        wanted = "all" if texts is None else ",".join(str(i) for i, t in enumerate(texts) if len(t.strip()) <= 20)
        if wanted:
            script = os.path.join(folder, "pdf.ps1")
            Path(script).write_text(WINDOWS_PDF_SCRIPT, encoding="utf-8-sig")
            done = subprocess.run([POWERSHELL, "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script, path, folder,
                                   wanted], capture_output=True, timeout=600, **NO_WINDOW)
            if done.returncode != 0:
                raise RuntimeError(T("„%s“ sa nedá otvoriť.") % os.path.basename(path))
        rendered = sorted((int(n[5:-4]), n) for n in os.listdir(folder) if re.fullmatch(r"page-\d+\.png", n))
        if texts is None:
            texts = [""] * (rendered[-1][0] + 1 if rendered else 0)
        pages: list[tuple[str | None, str | None]] = []
        for index, text in enumerate(texts):
            if len(text.strip()) > 20:
                pages.append((text, None))
            elif os.path.exists(os.path.join(folder, f"page-{index}.png")):
                flat = os.path.join(folder, f"flat-{index}.png")
                ocr_flatten(read_image(os.path.join(folder, f"page-{index}.png")), flat)
                pages.append((None, flat))
        return pages
    if not shutil.which("pdftoppm"):
        raise RuntimeError(T("Na čítanie PDF treba poppler-utils: sudo apt install poppler-utils"))
    text = subprocess.run(["pdftotext", "-layout", "--", path, "-"], capture_output=True, timeout=300).stdout.decode("utf-8", "replace") \
        if shutil.which("pdftotext") else ""
    # Po stranách (pdftotext ich delí znakom \f), ako na macOS a Windowse: v zmiešanom PDF sa naskenované
    # strany rozpoznajú a strany s textom sa len prevezmú.
    texts = text.split("\f")
    if texts and not texts[-1].strip():
        texts.pop()
    if texts and all(len(t.strip()) > 20 for t in texts):
        return [(t, None) for t in texts]
    done = subprocess.run(["pdftoppm", "-r", "200", "-png", "--", path, os.path.join(folder, "page")], capture_output=True, timeout=600, check=False)
    rendered = {int(m.group(1)): os.path.join(folder, name) for name in os.listdir(folder) if (m := re.fullmatch(r"page-0*(\d+)\.png", name))}
    if done.returncode != 0 and not rendered:
        raise RuntimeError(T("„%s“ sa nedá otvoriť.") % os.path.basename(path))
    pages: list[tuple[str | None, str | None]] = []
    for number in range(1, max(len(texts), max(rendered, default=0)) + 1):
        page_text = texts[number - 1] if number <= len(texts) else ""
        if len(page_text.strip()) > 20 or number not in rendered:
            pages.append((page_text, None))
        else:
            pages.append((None, rendered[number]))
    return pages


def recognize_text(paths: list[str]) -> list[str]:
    """Text z obrázkov a PDF: každý súbor dostane vedľa seba „meno.txt“. To isté ako na macOS (tam framework Vision)."""
    made, empty = [], []
    for path in paths:
        with tempfile.TemporaryDirectory(prefix="rsc-ocr-") as folder:
            if is_pdf(path):
                pages = ocr_pdf_pages(path, folder)
            else:
                png = os.path.join(folder, "image.png")
                ocr_flatten(read_image(path), png)  # otočenie podľa EXIF, HEIC, formáty, ktoré tesseract nečíta
                pages = [(None, png)]
            pngs = [png for text, png in pages if png]
            recognized = iter(ocr_images(pngs) if pngs else [])
            text = "\n\n".join(t if t is not None else next(recognized) for t, _ in pages).strip()
        name = os.path.basename(path)
        if not text:
            empty.append(name)
            continue
        target = free_path(os.path.dirname(path), os.path.splitext(name)[0], "txt")
        with open(target, "x", encoding="utf-8") as handle:
            handle.write(text + "\n")
        made.append(target)
    if not made and empty:
        raise RuntimeError(T("V súboroch sa nenašiel žiadny text: %s") % ", ".join(empty[:5]))
    return made


def rotate_images(paths: list[str], degrees: int) -> list[str]:
    from PySide6.QtGui import QTransform
    for path in paths:
        image = read_image(path).transformed(QTransform().rotate(degrees), Qt.TransformationMode.SmoothTransformation)
        ext = os.path.splitext(path)[1][1:].lower()
        key = {"jpg": "jpeg", "jpeg": "jpeg", "jpe": "jpeg", "png": "png", "heic": "heic", "heif": "heic",
               "tif": "tiff", "tiff": "tiff"}.get(ext)
        # Zápis do vlastného dočasného priečinka vedľa súboru a až potom výmena: pri chybe (aj pri formáte, ktorý
        # sa nedá zapísať) ostane originál celý a podstrčený súbor či odkaz s predvídateľným menom nič nezmení.
        real = os.path.realpath(path)
        sweep_stale_work(os.path.dirname(real))
        work = tempfile.mkdtemp(prefix=".rsc-rotate-", dir=os.path.dirname(real))
        temp = os.path.join(work, "image." + (ext or "png"))
        try:
            if key:
                write_image(image, temp, key, 95)
            elif not image.save(temp) or not os.path.getsize(temp):
                raise RuntimeError(T("„%s“ sa nepodarilo previesť.") % os.path.basename(path))
            try:
                shutil.copymode(real, temp)
            except OSError:
                pass
            os.replace(temp, real)
        finally:
            shutil.rmtree(work, ignore_errors=True)
    return paths


def connection_hint(message: str) -> str:
    """Bežné chyby ssh po ľudsky; prázdne, keď správa nie je o spojení ani prihlásení (napr. chýbajúci priečinok)."""
    m = message.lower()
    if "host key verification failed" in m or "remote host identification has changed" in m:
        return T("Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.")
    if "timed out" in m:
        return T("Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.")
    if "connection refused" in m:
        return T("Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.")
    if "no route to host" in m or "network is unreachable" in m:
        return T("Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.")
    if any(k in m for k in ("could not resolve hostname", "name or service not known", "nodename nor servname")):
        return T("Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.")
    # ssh pri zlom prihlásení vypíše spôsoby v zátvorke; „Permission denied (13)“ je zákaz na priečinok, nie prihlásenie.
    if re.search(r"permission denied \((publickey|password|keyboard-interactive|gssapi|hostbased)", m) \
            or "permission denied, please" in m or "too many authentication failures" in m:
        return T("Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.")
    if any(k in m for k in ("connection closed", "connection reset", "broken pipe")):
        return T("Server spojenie nečakane ukončil.")
    return ""


PACK_FORMATS = ("zip", "7z", "tar.gz")  # ZIP prvý: rozbalí ho každý systém bez ďalších programov


def seven_zip_writer() -> list[str] | None:
    """Čím sa dá zapísať 7z: 7-Zip (LZMA2, ako ho poznajú ľudia), inak bsdtar (libarchive, na Windowse pribalený)."""
    if ON_WINDOWS:
        for var in ("ProgramFiles", "ProgramFiles(x86)"):
            seven = os.path.join(os.environ.get(var, ""), "7-Zip", "7z.exe")
            if os.environ.get(var) and os.path.isfile(seven):
                return [seven]
        folder = os.environ.get("RSC_TOOLS_DIR") or (str(Path(ENGINE).parent / "tools" / "usr" / "bin") if ENGINE else "")
        bsdtar = os.path.join(folder, "bsdtar.exe")
        return [bsdtar] if folder and os.path.isfile(bsdtar) else None
    seven = shutil.which("7zz") or shutil.which("7z") or shutil.which("7za")
    if seven:
        return [seven]
    bsdtar = shutil.which("bsdtar")
    return [bsdtar] if bsdtar else None


def sweep_stale_work(folder: str) -> None:
    """Pracovné priečinky .rsc-pack-* a .rsc-rotate-* staršie ako deň: zvyšky rýchlych akcií, ktoré prerušilo
    ukončenie appky. Len priečinky (nie odkazy) vlastnené týmto používateľom."""
    limit = time.time() - 86400
    try:
        entries = list(os.scandir(folder))
    except OSError:
        return
    for entry in entries:
        if not entry.name.startswith((".rsc-pack-", ".rsc-rotate-")):
            continue
        try:
            info = entry.stat(follow_symlinks=False)
        except OSError:
            continue
        if stat.S_ISDIR(info.st_mode) and info.st_mtime < limit and (ON_WINDOWS or info.st_uid == os.getuid()):
            shutil.rmtree(entry.path, ignore_errors=True)


def place_free(source: str, folder: str, base: str, ext: str) -> str:
    """Presunie hotový súbor na voľné meno tak, aby nič neprepísal (ani cez podstrčený odkaz s rovnakým menom):
    na Windowse rename prepisovať nevie, inde sa robí pevný odkaz a zdroj sa zmaže. Disk bez pevných odkazov
    (FAT, niektoré sieťové) dostane obyčajný presun na meno overené tesne predtým."""
    for _ in range(100):
        target = free_path(folder, base, ext)
        try:
            if ON_WINDOWS:
                os.rename(source, target)
            else:
                os.link(source, target, follow_symlinks=False)
                os.remove(source)
            return target
        except FileExistsError:
            continue
        except OSError:
            if ON_WINDOWS or os.path.lexists(target):
                raise
            os.rename(source, target)
            return target
    raise RuntimeError(T("Súbor sa nepodarilo uložiť do „%s“.") % folder)


def make_archive(paths: list[str], kind: str = "zip") -> str:
    """Zbalí súbory a priečinky vedľa nich ako na macOS: jedna položka → „meno.zip“, viac → „Archív.zip“.
    Mená idú v UTF-8, odkazy sa uložia ako odkazy (na Windowse sa nasledujú, slučky sa preskočia), skryté súbory
    sa balia tiež, vlastník (meno účtu) sa neukladá. ZIP a tar.gz robí Python, 7z 7-Zip alebo bsdtar. Archív vzniká
    v skrytom priečinku vedľa a hotový dostane voľné meno cez place_free."""
    folder = os.path.dirname(paths[0])
    names = [os.path.basename(p) for p in paths]
    base = names[0] if len(names) == 1 else T("Archív")
    sweep_stale_work(folder)
    work = tempfile.mkdtemp(prefix=".rsc-pack-", dir=folder)
    built = os.path.join(work, "archive." + kind)

    def add(archive: zipfile.ZipFile, path: str, name: str, parents: frozenset) -> None:
        if os.path.islink(path) and not ON_WINDOWS:
            info = zipfile.ZipInfo(name, time.localtime(os.lstat(path).st_mtime)[:6])
            info.create_system = 3
            info.external_attr = (stat.S_IFLNK | 0o777) << 16
            archive.writestr(info, os.readlink(path))
        elif os.path.isdir(path):
            real = os.path.realpath(path)
            archive.write(path, name)
            if real in parents:  # odkaz alebo junction späť na nadradený priečinok
                return
            for entry in sorted(os.listdir(path)):
                add(archive, os.path.join(path, entry), name + "/" + entry, parents | {real})
        else:
            archive.write(path, name)

    def anonymous(info: tarfile.TarInfo) -> tarfile.TarInfo:
        info.uid = info.gid = 0
        info.uname = info.gname = ""
        return info

    try:
        if kind == "zip":
            with zipfile.ZipFile(built, "w", zipfile.ZIP_DEFLATED, strict_timestamps=False) as archive:
                for path, name in zip(paths, names):
                    add(archive, path, name, frozenset())
        elif kind == "tar.gz":
            with tarfile.open(built, "w:gz", format=tarfile.PAX_FORMAT) as archive:
                for path, name in zip(paths, names):
                    archive.add(path, name, filter=anonymous)
        else:
            tool = seven_zip_writer()
            if not tool:
                raise RuntimeError(T("Na %s treba balík %s") % (T("balenie do 7z"), "7zip"))
            if os.path.basename(tool[0]).lower().startswith("bsdtar"):
                # Meno začínajúce „@“ by bsdtar bral ako archív na pribalenie: dostane „./“, -s ho z archívu odstráni.
                command = tool + ["-c", "--format", "7zip", "--options", "7zip:compression=lzma2", "--uid", "0", "--gid", "0",
                                  "--uname", "", "--gname", "", "-s", r"|^\./||", "-f", built, "--"] \
                    + [("./" + n if n.startswith("@") else n) for n in names]
            else:
                # -spd: „*“ a „?“ v mene súboru nie sú maska (inak by „foto*“ pribalilo aj iné súbory).
                command = tool + ["a", "-t7z", "-mx=5", "-y", "-bd", "-spd"] + ([] if ON_WINDOWS else ["-snl"]) + ["--", built] + names
            done = subprocess.run(command, cwd=folder, capture_output=True, text=True, errors="replace", **NO_WINDOW)
            if done.returncode != 0 or not os.path.isfile(built):
                detail = (done.stderr or done.stdout).strip()
                raise RuntimeError(T("Archív %s sa nepodarilo vytvoriť.") % "7z" + ("\n\n" + detail[-800:] if detail else ""))
        return place_free(built, folder, base, kind)
    finally:
        shutil.rmtree(work, ignore_errors=True)


def make_pdf(paths: list[str]) -> str:
    """Spojí obrázky, PDF a dokumenty do jedného súboru pomenovaného po prvom (PDF cez pdfunite alebo qpdf,
    dokumenty cez LibreOffice alebo Microsoft Office)."""
    first = paths[0]
    target = free_path(os.path.dirname(first), os.path.splitext(os.path.basename(first))[0], "pdf")
    if any(is_office(p) for p in paths):
        folder = office_work_dir(paths)
        try:
            converted = [office_to_pdf(p, folder) if is_office(p) else p for p in paths]
            if len(converted) == 1:
                shutil.copyfile(converted[0], target)
                return target
            # Výsledok sa skladá pod pôvodným menom (prvého súboru), dočasné PDF len vstupujú.
            merged = make_pdf(converted)
            if merged != target:
                shutil.move(merged, target)  # nie os.replace: cieľ môže byť na inom disku než pracovný priečinok
            return target
        finally:
            shutil.rmtree(folder, ignore_errors=True)
    if not any(is_pdf(p) for p in paths):
        images_to_pdf((read_image(p) for p in paths), target)  # po jednom: sto fotiek naraz by zabralo gigabajty
        return target
    tool = shutil.which("pdfunite") or shutil.which("qpdf")
    if not tool and not pdf_library():
        raise RuntimeError(T("Na spájanie PDF treba pdfunite (balík poppler-utils) alebo qpdf."))
    with tempfile.TemporaryDirectory(prefix="rsc-pdf-") as folder:
        parts = []
        for i, path in enumerate(paths):
            if is_pdf(path):
                parts.append(path)
            else:
                part = os.path.join(folder, f"{i}.pdf")
                images_to_pdf([read_image(path)], part)
                parts.append(part)
        if not tool:
            # Bez pdfunite a qpdf (Windows): pribalená knižnica pypdf.
            try:
                writer = pdf_library().PdfWriter()
                for part in parts:
                    writer.append(part)
                with open(target, "wb") as out:
                    writer.write(out)
            except Exception as error:  # noqa: BLE001 – poškodené PDF a pod.
                if os.path.exists(target):
                    os.remove(target)
                raise RuntimeError(T("PDF sa nepodarilo zapísať do „%s“.") % os.path.dirname(target) + f" {error}"[:200]) from error
            return target
        command = [tool, *parts, target] if tool.endswith("pdfunite") else [tool, "--empty", "--pages", *parts, "--", target]
        result = subprocess.run(command, capture_output=True, text=True)
        if result.returncode != 0 or not os.path.exists(target):
            raise RuntimeError(T("PDF sa nepodarilo zapísať do „%s“.") % os.path.dirname(target) + " " + result.stderr.strip()[:200])
    return target


class ConvertDialog(QDialog):
    """Okno „Konvertovať obrázok“: formát, kvalita, veľkosť (rovnaké ako na macOS). Voľby sa pamätajú."""

    def __init__(self, parent, count: int):
        super().__init__(parent)
        from PySide6.QtWidgets import QSlider
        self.setWindowTitle(T("Konvertovať obrázky (%d)") % count if count > 1 else T("Konvertovať obrázok"))
        layout = QVBoxLayout(self)
        info = QLabel(T("Nové súbory vzniknú vedľa originálov, originály ostanú."))
        info.setWordWrap(True)
        layout.addWidget(info)
        form = QFormLayout()
        self.format = QComboBox()
        heic = heic_writable() or apt_installer() is not None
        for key, title, _, _ in CONVERT_FORMATS:
            self.format.addItem(title if key != "heic" or heic_writable()
                                else title + (T(" (Windows ho uložiť nevie)") if ON_WINDOWS else T(" (doinštaluje sa)")), key)
            if key == "heic" and not heic:
                self.format.model().item(self.format.count() - 1).setEnabled(False)
        saved = Prefs.text("convertFormat", "jpeg")
        index = self.format.findData(saved)
        self.format.setCurrentIndex(index if index >= 0 and self.format.model().item(index).isEnabled() else 0)
        self.slider = QSlider(Qt.Orientation.Horizontal)
        self.slider.setRange(10, 100)
        try:
            quality = int(Prefs.text("convertQuality", "85"))
        except ValueError:
            quality = 85
        self.slider.setValue(quality if 1 <= quality <= 100 else 85)
        self.slider.setTickInterval(10)
        self.slider.setTickPosition(QSlider.TickPosition.TicksBelow)
        self.value = QLabel()
        self.value.setMinimumWidth(48)
        row = QHBoxLayout()
        row.addWidget(self.slider)
        row.addWidget(self.value)
        self.hint = QLabel()
        self.hint.setStyleSheet("color: palette(mid);")
        self.size = QComboBox()
        for side in CONVERT_SIZES:
            self.size.addItem(T("Najviac %d px na dlhšej strane") % side if side else T("Pôvodná veľkosť"), side)
        try:
            index = self.size.findData(int(Prefs.text("convertMaxSide", "0")))
        except ValueError:
            index = 0
        self.size.setCurrentIndex(max(0, index))
        form.addRow(T("Formát:"), self.format)
        form.addRow(T("Kvalita:"), row)
        form.addRow("", self.hint)
        form.addRow(T("Veľkosť:"), self.size)
        layout.addLayout(form)
        buttons = QDialogButtonBox()
        buttons.addButton(T("Konvertovať"), QDialogButtonBox.ButtonRole.AcceptRole)
        buttons.addButton(QDialogButtonBox.StandardButton.Cancel)
        buttons.accepted.connect(self.accept)
        buttons.rejected.connect(self.reject)
        layout.addWidget(buttons)
        for signal in (self.format.currentIndexChanged, self.slider.valueChanged, self.size.currentIndexChanged):
            signal.connect(self.refresh)
        self.refresh()

    def options(self) -> tuple[str, int, int]:
        return self.format.currentData(), self.slider.value(), self.size.currentData()

    def refresh(self, *_) -> None:
        key, quality, _ = self.options()
        lossy = key in ("jpeg", "heic")
        self.slider.setEnabled(lossy)
        self.value.setText(f"{quality} %")
        self.value.setEnabled(lossy)
        title = self.format.currentText()
        self.hint.setText(T("Pri formáte %s sa kvalita nenastavuje (ukladá sa bez strát).") % title if not lossy
                          else T("Vysoká kvalita, väčší súbor.") if quality >= 90
                          else T("Bežná kvalita, rozdiel pri pozeraní takmer nevidno.") if quality >= 70
                          else T("Menší súbor, môže byť vidieť straty."))

    def accept(self) -> None:
        key, quality, side = self.options()
        Prefs.set("convertFormat", key)
        Prefs.set("convertQuality", str(quality))
        Prefs.set("convertMaxSide", str(side))
        super().accept()


# MARK: - Nastavenia -------------------------------------------------------------------------------

class Prefs:
    """Voľby z okna Nastavenia (tie isté kľúče ako na macOS)."""
    DEFAULTS = {"askBeforeOverwrite": True, "queueTransfers": False, "checkForUpdates": True, "showMenuBarIcon": True,
                "saveServerPasswords": True}

    @staticmethod
    def flag(key: str) -> bool:
        value = Favorites.settings().value(key)
        if value is None:
            return Prefs.DEFAULTS.get(key, False)
        return value if isinstance(value, bool) else str(value).lower() in ("true", "1")

    @staticmethod
    def text(key: str, default: str = "") -> str:
        value = Favorites.settings().value(key)
        return value if isinstance(value, str) else default

    @staticmethod
    def set(key: str, value) -> None:
        Favorites.settings().setValue(key, value)

    @staticmethod
    def when_busy() -> str:
        """Čo s novým prenosom, keď už iný beží: "ask", "queue" alebo "now" (ako na macOS). Staré nastavenie
        „Prenosy spúšťať po jednom (fronta)“ sa prenesie ako „do fronty“."""
        value = Prefs.text("whenBusy")
        if value in ("ask", "queue", "now"):
            return value
        return "queue" if Prefs.flag("queueTransfers") else "ask"


class Recents:
    """Naposledy použité ciele prenosov (ten istý kľúč ako na macOS). Uchováva sa najviac 20, v ponuke miest
    nad panelom sa ukazuje toľko, koľko je v Nastaveniach; 0 = nezobrazovať a nepamätať si ich."""
    KEY = "recentDestinations"
    CHOICES = (0, 3, 5, 10, 15, 20)

    @staticmethod
    def limit() -> int:
        try:
            return int(Favorites.settings().value("recentLimit", 5))
        except (TypeError, ValueError):
            return 5

    @staticmethod
    def stored() -> list[str]:
        value = Favorites.settings().value(Recents.KEY) or []
        return [value] if isinstance(value, str) else [str(v) for v in value]

    @staticmethod
    def items() -> list[str]:
        return Recents.stored()[:Recents.limit()]

    @staticmethod
    def record(destination: str) -> None:
        if Recents.limit() <= 0 or not destination:
            return
        recents = [destination] + [d for d in Recents.stored() if d != destination]
        Favorites.settings().setValue(Recents.KEY, recents[:Recents.CHOICES[-1]])

    @staticmethod
    def set_limit(count: int) -> None:
        Favorites.settings().setValue("recentLimit", count)
        if count <= 0:  # vypnuté = nepamätať si: doterajšie sa zmažú, aby neostali uložené potichu
            Recents.clear()

    @staticmethod
    def clear() -> None:
        Favorites.settings().remove(Recents.KEY)


def apply_language() -> None:
    """Jazyk okna aj jadra: premenná RSYNCCOMMANDER_LANG, potom Nastavenia, inak jazyk systému."""
    global SLOVAK, LANG_CODE
    chosen = Prefs.text("language", "system")
    forced = os.environ.get("RSYNCCOMMANDER_LANG") or (chosen if chosen in LANGUAGES else None)
    LANG_CODE = language_code(forced or os.environ.get("LANGUAGE") or os.environ.get("LANG") or _system_language())
    SLOVAK = LANG_CODE == "sk"
    ENGINE_LANGUAGE[1] = LANG_CODE


_SETUP_MUTEX = None
_SYSTEM_PALETTE: QPalette | None = None


class MessageBoxFit(QObject):
    """Každé okno so správou (QMessageBox) dostane pri dlhšom texte rozumnú šírku a výšku podľa zalomeného textu:
    Qt mu nastavuje pevnú veľkosť a výšku zalomeného textu občas spočíta pre inú šírku, takže posledný riadok
    odreže (videné na KDE s Breeze)."""
    WIDTH = 420

    def eventFilter(self, watched, event) -> bool:  # noqa: N802
        if event.type() == QEvent.Type.Show and isinstance(watched, _QtMessageBox):
            labels = [label for label in watched.findChildren(_QtLabel)
                      if label.objectName() in ("qt_msgbox_label", "qt_msgbox_informativelabel") and label.text()]
            layout = watched.layout()
            if (isinstance(layout, QGridLayout) and not watched.property("rscFitted")
                    and sum(len(label.text()) for label in labels) > 120):
                watched.setProperty("rscFitted", True)
                screen = watched.screen().availableGeometry().width() if watched.screen() else 1280
                # Distančný prvok cez celú šírku: jediná šírka, ktorú QMessageBox pri výpočte veľkosti rešpektuje.
                layout.addItem(QSpacerItem(min(self.WIDTH, max(240, screen // 2 - 200)), 0,
                                           QSizePolicy.Policy.Minimum, QSizePolicy.Policy.Minimum),
                               layout.rowCount(), 0, 1, layout.columnCount())
            QTimer.singleShot(0, lambda box=watched, labels=labels: self._fit(box, labels))
        return False

    @staticmethod
    def _fit(box: QMessageBox, labels: list) -> None:
        try:
            missing = sum(max(0, label.heightForWidth(label.width()) - label.height())
                          for label in labels if label.wordWrap())
            if missing > 0:
                box.setFixedSize(box.width(), box.height() + missing)
        except RuntimeError:  # okno sa medzitým zavrelo
            pass


def apply_appearance() -> None:
    """Vzhľad okien: podľa systému, svetlý alebo tmavý."""
    global _SYSTEM_PALETTE
    app = QApplication.instance()
    if _SYSTEM_PALETTE is None:
        _SYSTEM_PALETTE = QPalette(app.palette())
    choice = Prefs.text("appearance", "system")
    scheme = {"light": Qt.ColorScheme.Light, "dark": Qt.ColorScheme.Dark}.get(choice, Qt.ColorScheme.Unknown)
    try:
        app.styleHints().setColorScheme(scheme)
    except AttributeError:  # staršie Qt
        pass
    if choice == "system":
        app.setPalette(_SYSTEM_PALETTE)
        return
    dark = choice == "dark"
    if (app.palette().window().color().lightness() < 128) == dark:
        return
    # Štýl systému farby sám neprepol: paleta sa nastaví ručne.
    colors = ({"Window": "#2b2b2b", "WindowText": "#e6e6e6", "Base": "#1e1e1e", "AlternateBase": "#262626", "Text": "#e6e6e6",
               "Button": "#353535", "ButtonText": "#e6e6e6", "ToolTipBase": "#353535", "ToolTipText": "#e6e6e6",
               "PlaceholderText": "#8c8c8c", "Highlight": "#3daee9", "HighlightedText": "#ffffff", "Link": "#5aa9e6"}
              if dark else
              {"Window": "#efefef", "WindowText": "#202020", "Base": "#ffffff", "AlternateBase": "#f5f5f5", "Text": "#202020",
               "Button": "#e9e9e9", "ButtonText": "#202020", "ToolTipBase": "#ffffff", "ToolTipText": "#202020",
               "PlaceholderText": "#7a7a7a", "Highlight": "#3daee9", "HighlightedText": "#ffffff", "Link": "#2a6fb0"})
    palette = QPalette()
    for role, color in colors.items():
        palette.setColor(getattr(QPalette.ColorRole, role), QColor(color))
    app.setPalette(palette)


class Themes:
    """Farby a písmo panelov. Bez témy vyzerá okno ako bežná aplikácia systému."""
    # Farby klasických správcov súborov z čias DOS-u (16-farebná paleta) – tie isté ako na macOS.
    PRESETS = (
        ("norton", "Norton / Volkov Commander",
         {"background": "0000AA", "text": "55FFFF", "folder": "FFFFFF", "secondary": "55FFFF", "selection": "00AAAA",
          "selectionText": "000000", "monospaced": True, "header": "FFFF55", "classic": True}),
        ("mono", "Zelený terminál",
         {"background": "000000", "text": "33FF66", "folder": "AAFFBB", "secondary": "22AA44", "selection": "33FF66",
          "selectionText": "000000", "monospaced": True}),
        ("amber", "Jantárový terminál",
         {"background": "1A1000", "text": "FFB000", "folder": "FFD060", "secondary": "B37B00", "selection": "FFB000",
          "selectionText": "1A1000", "monospaced": True}),
        ("paper", "Papier",
         {"background": "FBF7EC", "text": "2B2B2B", "folder": "1F4E8C", "secondary": "8A8272", "selection": "D9C9A3",
          "selectionText": "000000", "monospaced": False}),
    )
    COLOR_KEYS = ("background", "text", "folder", "selection", "selectionText", "secondary")

    @staticmethod
    def current_id() -> str:
        return Prefs.text("themeID", "system")

    @staticmethod
    def valid(theme) -> bool:
        return isinstance(theme, dict) and all(
            isinstance(theme.get(k), str) and re.fullmatch(r"[0-9A-Fa-f]{6}", theme[k]) for k in Themes.COLOR_KEYS)

    @staticmethod
    def custom() -> dict:
        try:
            theme = json.loads(Prefs.text("themeCustom", ""))
        except ValueError:
            theme = None
        return theme if Themes.valid(theme) else dict(Themes.PRESETS[0][2])

    @staticmethod
    def has_custom() -> bool:
        return bool(Prefs.text("themeCustom", ""))

    @staticmethod
    def current() -> dict | None:
        chosen = Themes.current_id()
        if chosen == "custom":
            return Themes.custom()
        return next((dict(theme) for key, _title, theme in Themes.PRESETS if key == chosen), None)


# Editory, ktoré ponúkajú Nastavenia, ak sú nainštalované.
EDITORS = (("Kate", "kate"), ("KWrite", "kwrite"), ("GNOME Text Editor", "gnome-text-editor"), ("gedit", "gedit"),
           ("Visual Studio Code", "code"), ("VSCodium", "codium"), ("Sublime Text", "subl"), ("Geany", "geany"),
           ("Mousepad", "mousepad"), ("Pluma", "pluma"), ("Xed", "xed"))


def editor_command(command: str) -> list[str] | None:
    """Príkaz editora rozdelený na časti, ak taký program v systéme je."""
    try:
        # Na Windowse je v cestách spätná lomka – tú delenie po unixovom spôsobe berie ako únikový znak.
        parts = [part.strip('"') for part in shlex.split(command, posix=False)] if ON_WINDOWS else shlex.split(command)
    except ValueError:
        return None
    return parts if parts and shutil.which(parts[0]) else None


# MARK: - Heslá k serverom ---------------------------------------------------------------------------

class WindowsCredentials:
    """Heslá k serverom v Správcovi poverení Windowsu (ako Kľúčenka na macOS). Položka: „Rsync Commander: user@server“."""

    @staticmethod
    def _target(account: str) -> str:
        return f"Rsync Commander: {account}"

    @staticmethod
    def _api():
        import ctypes
        from ctypes import wintypes

        class CREDENTIAL(ctypes.Structure):
            _fields_ = [("Flags", wintypes.DWORD), ("Type", wintypes.DWORD), ("TargetName", wintypes.LPWSTR),
                        ("Comment", wintypes.LPWSTR), ("LastWritten", wintypes.FILETIME),
                        ("CredentialBlobSize", wintypes.DWORD), ("CredentialBlob", ctypes.POINTER(ctypes.c_ubyte)),
                        ("Persist", wintypes.DWORD), ("AttributeCount", wintypes.DWORD), ("Attributes", ctypes.c_void_p),
                        ("TargetAlias", wintypes.LPWSTR), ("UserName", wintypes.LPWSTR)]

        advapi = ctypes.WinDLL("advapi32", use_last_error=True)
        advapi.CredReadW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD,
                                     ctypes.POINTER(ctypes.POINTER(CREDENTIAL))]
        advapi.CredReadW.restype = wintypes.BOOL
        advapi.CredWriteW.argtypes = [ctypes.POINTER(CREDENTIAL), wintypes.DWORD]
        advapi.CredWriteW.restype = wintypes.BOOL
        advapi.CredDeleteW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD]
        advapi.CredDeleteW.restype = wintypes.BOOL
        advapi.CredFree.argtypes = [ctypes.c_void_p]
        return ctypes, advapi, CREDENTIAL

    @staticmethod
    def get(account: str) -> str | None:
        try:
            ctypes, advapi, CREDENTIAL = WindowsCredentials._api()
            found = ctypes.POINTER(CREDENTIAL)()
            if not advapi.CredReadW(WindowsCredentials._target(account), 1, 0, ctypes.byref(found)):  # 1 = CRED_TYPE_GENERIC
                return None
            try:
                blob = ctypes.string_at(found.contents.CredentialBlob, found.contents.CredentialBlobSize)
                return blob.decode("utf-16-le") or None
            finally:
                advapi.CredFree(found)
        except (OSError, AttributeError, UnicodeDecodeError):
            return None

    @staticmethod
    def set(account: str, password: str) -> bool:
        try:
            ctypes, advapi, CREDENTIAL = WindowsCredentials._api()
            blob = password.encode("utf-16-le")
            buffer = (ctypes.c_ubyte * len(blob)).from_buffer_copy(blob)
            entry = CREDENTIAL()
            entry.Type = 1               # CRED_TYPE_GENERIC
            entry.TargetName = WindowsCredentials._target(account)
            entry.CredentialBlobSize = len(blob)
            entry.CredentialBlob = ctypes.cast(buffer, ctypes.POINTER(ctypes.c_ubyte))
            entry.Persist = 2            # CRED_PERSIST_LOCAL_MACHINE: len tento počítač, nesynchronizuje sa
            entry.UserName = account
            return bool(advapi.CredWriteW(ctypes.byref(entry), 0))
        except (OSError, AttributeError):
            return False

    @staticmethod
    def delete(account: str) -> bool:
        try:
            _, advapi, _ = WindowsCredentials._api()
            return bool(advapi.CredDeleteW(WindowsCredentials._target(account), 1, 0))
        except (OSError, AttributeError):
            return False

    @staticmethod
    def accounts() -> list[str]:
        """Účty všetkých položiek „Rsync Commander: …“ tohto používateľa."""
        try:
            ctypes, advapi, CREDENTIAL = WindowsCredentials._api()
            from ctypes import wintypes
            advapi.CredEnumerateW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD),
                                              ctypes.POINTER(ctypes.POINTER(ctypes.POINTER(CREDENTIAL)))]
            advapi.CredEnumerateW.restype = wintypes.BOOL
            count = wintypes.DWORD()
            found = ctypes.POINTER(ctypes.POINTER(CREDENTIAL))()
            if not advapi.CredEnumerateW("Rsync Commander: *", 0, ctypes.byref(count), ctypes.byref(found)):
                return []
            try:
                prefix = WindowsCredentials._target("")
                return [found[i].contents.TargetName[len(prefix):] for i in range(count.value)
                        if found[i].contents.TargetName and found[i].contents.TargetName.startswith(prefix)]
            finally:
                advapi.CredFree(found)
        except (OSError, AttributeError):
            return []


PASSWORD_OFF = ("off", "no", "false", "0", "never")


def windows_program_data() -> Path:
    """%ProgramData% priamo od Windowsu (SHGetKnownFolderPath), nie z premennej prostredia – tú si môže bežný
    používateľ nastaviť sám a obísť tak zákaz správcu alebo podstrčiť cestu do príkazu so správcovskými právami."""
    try:
        import ctypes
        import uuid as _uuid
        from ctypes import wintypes
        folder_id = (ctypes.c_byte * 16).from_buffer_copy(_uuid.UUID("62AB5D82-FDC1-4DC3-A9DD-070D1D495D97").bytes_le)
        path = ctypes.c_wchar_p()
        shell32 = ctypes.WinDLL("shell32")
        shell32.SHGetKnownFolderPath.argtypes = [ctypes.c_void_p, wintypes.DWORD, wintypes.HANDLE, ctypes.POINTER(ctypes.c_wchar_p)]
        if shell32.SHGetKnownFolderPath(ctypes.byref(folder_id), 0, None, ctypes.byref(path)) == 0 and path.value:
            result = Path(path.value)
            ctypes.windll.ole32.CoTaskMemFree(path)
            return result
    except (OSError, AttributeError, ValueError):
        pass
    return Path(r"C:\ProgramData")


def policy_path() -> Path:
    return (windows_program_data() / "Rsync Commander" / "policy.conf") if ON_WINDOWS \
        else Path("/etc/rsync-commander/policy.conf")


def machine_passwords_allowed() -> bool:
    """Zákaz správcu pre celý počítač: riadok „saved-passwords = off“ v policy.conf (súbor patrí rootovi/správcovi)."""
    try:
        lines = policy_path().read_text(encoding="utf-8-sig").splitlines()
    except (OSError, ValueError):
        return True
    for line in lines:
        name, sep, value = line.split("#", 1)[0].partition("=")
        if sep and name.strip().lower() == "saved-passwords" and value.strip().lower() in PASSWORD_OFF:
            return False
    return True


def personal_passwords_allowed() -> bool:
    """Osobné nastavenie „Ukladať heslá k serverom“ – vypnúť si ho môže každý sám, bez správcu."""
    return Prefs.flag("saveServerPasswords")


def saved_passwords_allowed() -> bool:
    """Uložené heslá k serverom sa použijú, len keď ich nezakázal správca (policy.conf), používateľ (Nastavenia)
    ani premenná RSCC_SAVED_PASSWORDS=off. Inak sa heslo nečíta ani neukladá (rovnako ako rscc a jadro)."""
    if os.environ.get("RSCC_SAVED_PASSWORDS", "").strip().lower() in PASSWORD_OFF:
        return False
    return personal_passwords_allowed() and machine_passwords_allowed()


def _windows_owner_sid(path) -> str | None:
    """Vlastník súboru alebo priečinka ako SID (S-1-5-32-544 = Administrators) – None, keď sa nedá zistiť."""
    import ctypes
    from ctypes import wintypes
    advapi32 = ctypes.WinDLL("advapi32")
    kernel32 = ctypes.WinDLL("kernel32")
    owner, descriptor = ctypes.c_void_p(), ctypes.c_void_p()
    advapi32.GetNamedSecurityInfoW.argtypes = [wintypes.LPCWSTR, ctypes.c_int, wintypes.DWORD, ctypes.POINTER(ctypes.c_void_p),
                                               ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
    if advapi32.GetNamedSecurityInfoW(str(path), 1, 1, ctypes.byref(owner), None, None, None, ctypes.byref(descriptor)) != 0:
        return None
    text = wintypes.LPWSTR()
    try:
        if not advapi32.ConvertSidToStringSidW(owner, ctypes.byref(text)):
            return None
        value = text.value
        kernel32.LocalFree(text)
        return value
    finally:
        kernel32.LocalFree(descriptor)


def write_windows_policy(path, value: str) -> None:
    """Zapíše policy.conf s právami správcu tak, aby ho bežný používateľ nemohol vopred podstrčiť ani neskôr zmeniť.
    Do ProgramData môžu zakladať priečinky všetci: priečinok, ktorý je odkazom (junction) alebo nepatrí správcom,
    sa odsunie bokom (premenuje sa len samotný odkaz, jeho cieľ ostane nedotknutý) a založí sa nový. Priečinok
    dostane vlastníka Administrators a práva len pre správcov a SYSTEM (čítať môžu všetci); súbor sa zapíše nanovo,
    aj keby tam niekto medzitým nejaký vložil. SID namiesto mien skupín – fungujú v každom jazyku Windowsu."""
    folder = path.parent
    try:
        info = os.lstat(folder)
    except FileNotFoundError:
        info = None
    if info is not None:
        reparse = getattr(info, "st_file_attributes", 0) & 0x400   # FILE_ATTRIBUTE_REPARSE_POINT (junction, odkaz)
        if reparse or not stat.S_ISDIR(info.st_mode) or _windows_owner_sid(folder) not in ("S-1-5-32-544", "S-1-5-18"):
            os.rename(folder, folder.with_name(folder.name + ".untrusted-" + secrets.token_hex(4)))
            info = None
    if info is None:
        os.mkdir(folder)   # bez exist_ok: keby ho medzitým niekto založil, zlyhá
    flags = {"creationflags": 0x08000000}   # CREATE_NO_WINDOW
    subprocess.run(["icacls", str(folder), "/setowner", "*S-1-5-32-544", "/L"], capture_output=True, check=True, **flags)
    subprocess.run(["icacls", str(folder), "/inheritance:r", "/grant:r", "*S-1-5-32-544:(OI)(CI)F",
                    "*S-1-5-18:(OI)(CI)F", "*S-1-5-32-545:(OI)(CI)RX", "/L"], capture_output=True, check=True, **flags)
    if os.path.lexists(path):
        os.remove(path)
    with open(path, "x", encoding="ascii", newline="\n") as handle:
        handle.write(f"# Rsync Commander\nsaved-passwords = {value}\n")


def write_machine_policy(value: str) -> int:
    """Povýšený beh z Nastavení (Windows): --set-machine-passwords on|off. Bez práv správcu sa nič nemení."""
    if value not in ("on", "off"):
        return 2
    try:
        import ctypes
        if not ctypes.windll.shell32.IsUserAnAdmin():
            return 5
        write_windows_policy(policy_path(), value)
    except (AttributeError, OSError, subprocess.SubprocessError):
        return 1
    return 0


def run_elevated_self(arguments: str) -> int | None:
    """Spustí tento Rsync Commander s právami správcu (okno UAC ukáže Rsync Commander, nie PowerShell) a počká
    na koniec. Vráti návratový kód, None = používateľ v UAC odmietol."""
    import ctypes
    from ctypes import wintypes

    class ShellExecuteInfo(ctypes.Structure):
        _fields_ = [("cbSize", wintypes.DWORD), ("fMask", ctypes.c_ulong), ("hwnd", wintypes.HWND),
                    ("lpVerb", wintypes.LPCWSTR), ("lpFile", wintypes.LPCWSTR), ("lpParameters", wintypes.LPCWSTR),
                    ("lpDirectory", wintypes.LPCWSTR), ("nShow", ctypes.c_int), ("hInstApp", wintypes.HINSTANCE),
                    ("lpIDList", ctypes.c_void_p), ("lpClass", wintypes.LPCWSTR), ("hkeyClass", wintypes.HKEY),
                    ("dwHotKey", wintypes.DWORD), ("hIconOrMonitor", wintypes.HANDLE), ("hProcess", wintypes.HANDLE)]
    info = ShellExecuteInfo()
    info.cbSize = ctypes.sizeof(info)
    info.fMask = 0x00000040 | 0x00000400   # SEE_MASK_NOCLOSEPROCESS | SEE_MASK_FLAG_NO_UI
    info.lpVerb = "runas"
    info.lpFile = sys.executable
    info.lpParameters = arguments
    info.nShow = 0
    if not ctypes.windll.shell32.ShellExecuteExW(ctypes.byref(info)):
        return None if ctypes.GetLastError() == 1223 else 1   # ERROR_CANCELLED
    ctypes.windll.kernel32.WaitForSingleObject(info.hProcess, 300_000)
    code = wintypes.DWORD()
    ctypes.windll.kernel32.GetExitCodeProcess(info.hProcess, ctypes.byref(code))
    ctypes.windll.kernel32.CloseHandle(info.hProcess)
    return code.value


def set_machine_passwords(allowed: bool) -> str | None:
    """Zmení zákaz pre celý počítač s právami správcu (Linux pkexec, Windows UAC). Zapisuje sa len pevný text.
    Vráti None pri úspechu, inak text chyby ("" = používateľ zrušil)."""
    value = "on" if allowed else "off"
    if ON_WINDOWS:
        # Povýši sa samotná appka (okno UAC ukáže Rsync Commander) a zapíše policy.conf bezpečne (write_windows_policy).
        script = "" if getattr(sys, "frozen", False) else subprocess.list2cmdline([str(Path(__file__).resolve())]) + " "
        code = run_elevated_self(script + f"--set-machine-passwords {value}")
        if code is None:
            return ""   # UAC zrušené
        return None if machine_passwords_allowed() == allowed else f"exit {code}"
    if True:
        command = (f"mkdir -p /etc/rsync-commander && printf '# Rsync Commander\\nsaved-passwords = {value}\\n' "
                   "> /etc/rsync-commander/policy.conf && chmod 644 /etc/rsync-commander/policy.conf")
        try:
            done = subprocess.run(["pkexec", "/bin/sh", "-c", command], capture_output=True, text=True, timeout=300)
        except (OSError, subprocess.SubprocessError) as error:
            return str(error)
        if done.returncode in (126, 127) and not done.stderr.strip():
            return ""   # okno na heslo správcu zrušené
    return None if machine_passwords_allowed() == allowed else (done.stderr.strip() or f"exit {done.returncode}")


class Secrets:
    """Heslá k serverom v peňaženke systému (KWallet, GNOME Keyring) cez secret-tool. Účet je `user@server`.
    API kľúče k AI sú v tej istej peňaženke s účtom „ai-api:…“ – mazanie hesiel k serverom ich nechá tak."""
    TOOL = "secret-tool"
    SERVICE = "Rsync Commander"
    # Meno appky vo verziách 2.5 a 2.6: heslo uložené pod ním sa pri prvom použití presunie pod súčasné.
    OLD_SERVICE = "RS Commander"

    @staticmethod
    def available() -> bool:
        if not saved_passwords_allowed():
            return False
        return ON_WINDOWS or shutil.which(Secrets.TOOL) is not None

    @staticmethod
    def _run(arguments: list[str], text: str | None = None) -> tuple[int, str]:
        try:
            done = subprocess.run([Secrets.TOOL, *arguments], input=text, capture_output=True, text=True, timeout=30,
                                  stdin=None if text is not None else subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            return 1, ""
        return done.returncode, done.stdout

    @staticmethod
    def get(account: str) -> str | None:
        if ON_WINDOWS:
            return WindowsCredentials.get(account)
        for service in (Secrets.SERVICE, Secrets.OLD_SERVICE):
            code, output = Secrets._run(["lookup", "service", service, "account", account])
            output = output[:-1] if output.endswith("\n") else output
            if code == 0 and output:
                if service == Secrets.OLD_SERVICE and Secrets.set(account, output):
                    Secrets._run(["clear", "service", Secrets.OLD_SERVICE, "account", account])
                return output
        return None

    @staticmethod
    def exists(account: str) -> bool:
        return Secrets.get(account) is not None

    @staticmethod
    def set(account: str, password: str) -> bool:
        if not password or "\n" in password:
            return False
        if ON_WINDOWS:
            return WindowsCredentials.set(account, password)
        return Secrets._run(["store", f"--label=Rsync Commander: {account}", "service", Secrets.SERVICE, "account", account],
                            password)[0] == 0

    @staticmethod
    def server_accounts() -> list[str]:
        """Účty uložených hesiel k serverom tohto používateľa (bez API kľúčov k AI)."""
        if ON_WINDOWS:
            accounts = WindowsCredentials.accounts()
        else:
            accounts = []
            for service in (Secrets.SERVICE, Secrets.OLD_SERVICE):
                code, output = Secrets._run(["search", "--all", "service", service])
                accounts += re.findall(r"^attribute\.account = (.+)$", output, re.M) if code == 0 else []
        return sorted({a for a in accounts if not a.startswith("ai-api:")})

    @staticmethod
    def delete_server_passwords() -> int:
        removed = 0
        for account in Secrets.server_accounts():
            if ON_WINDOWS:
                removed += WindowsCredentials.delete(account)
            else:
                for service in (Secrets.SERVICE, Secrets.OLD_SERVICE):
                    code, _ = Secrets._run(["clear", "service", service, "account", account])
                    removed += code == 0
        return removed

    @staticmethod
    def delete(account: str) -> bool:
        if ON_WINDOWS:
            return WindowsCredentials.delete(account)
        Secrets._run(["clear", "service", Secrets.OLD_SERVICE, "account", account])
        return Secrets._run(["clear", "service", Secrets.SERVICE, "account", account])[0] == 0


HOME_PREFIX = re.compile(r"^(?:/Users/[^/]+|/home/[^/]+|[A-Za-z]:[\\/]Users[\\/][^\\/]+)(?=$|[\\/])(.*)$")


def local_home_path(path: str, home: str) -> str:
    """Cesta v domovskom priečinku na inom počítači (`/Users/meno/…` na macOS, `/home/meno/…` na Linuxe,
    `C:\\Users\\meno\\…` na Windowse) preložená na domovský priečinok `home` tu. Iné cesty ostanú."""
    match = HOME_PREFIX.match(path)
    if not match:
        return path
    rest = match.group(1).replace("\\", "/")
    return os.path.normpath(home + rest) if ON_WINDOWS else home + rest


def environment_dict() -> dict[str, str]:
    """Prostredie z `engine_environment` pre subprocess. Položky bez mena (Windows si tak pamätá priečinky
    diskov: „=C:=C:\\…“) sa vynechajú – nový proces by s nimi vôbec nevznikol."""
    return dict(line.split("=", 1) for line in engine_environment().toStringList() if line.find("=") > 0)


def askpass_script() -> str | None:
    """Malý skript, cez ktorý ssh zavolá toto okno v režime `--askpass` (heslo z peňaženky alebo otázka v okne)."""
    folder = data_dir()
    path = folder / "askpass.sh"
    program = [sys.executable] if getattr(sys, "frozen", False) else [sys.executable, str(Path(__file__).resolve())]
    if ON_WINDOWS:
        # Skript spúšťa sh z MSYS2 (pribalený k ssh): cesty s lomkami, aby v nich spätná lomka nič neznamenala.
        program = [part.replace("\\", "/") for part in program]
    script = f"#!/bin/sh\nexec {' '.join(shlex.quote(part) for part in program)} --askpass \"$1\"\n"
    try:
        folder.mkdir(parents=True, exist_ok=True)
        if not path.exists() or path.read_text(encoding="utf-8") != script:
            path.write_text(script, encoding="utf-8")
        path.chmod(0o700)
    except OSError:
        return None
    return str(path).replace("\\", "/") if ON_WINDOWS else str(path)


def askpass_account(host: str, prompt: str) -> str | None:
    """Účet, ku ktorému sa smie vydať uložené heslo. Text výzvy môže pri niektorých spôsoboch prihlásenia určiť
    server, preto len na presnú výzvu, ktorú ssh samo skladá pre tento server („user@server's password:“)."""
    trimmed = prompt.strip()
    if not host:
        return None
    if "@" in host:
        return host if trimmed == f"{host}'s password:" else None
    expected = f"@{host}'s password:"
    return host if trimmed.endswith(expected) and " " not in trimmed[:-len(expected)] else None


def askpass_main(prompt: str) -> int:
    """Režim `--askpass`: ssh sa pýta na heslo, heslo ku kľúču alebo potvrdenie kľúča servera. Odpoveď ide na výstup."""
    host = os.environ.get("RSC_HOST", "")
    app = QApplication(sys.argv[:1])
    app.setApplicationName("Rsync Commander")
    app.setDesktopFileName("rsync-commander")
    apply_language()
    trimmed = prompt.strip()

    if "(yes/no" in prompt:
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Dôverovať tomuto serveru?"))
        box.setInformativeText(prompt)
        yes = box.addButton(T("Áno, pripojiť"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
        box.setWindowFlag(Qt.WindowType.WindowStaysOnTopHint)
        box.exec()
        print("yes" if box.clickedButton() is yes else "no")
        return 0

    account = askpass_account(host, trimmed)
    can_store = account is not None and Secrets.available()
    # Značka pre tento beh ssh: keď sa ssh s tým istým účtom pýta znova, uložené heslo server neprijal.
    runtime = runtime_dir()
    marker = runtime / f"rsc-askpass-{user_tag()}-{os.getppid()}-{hashlib.sha256((account or '').encode()).hexdigest()[:16]}"
    rejected = False
    if can_store:
        stored = Secrets.get(account)
        try:
            recent = time.time() - marker.stat().st_mtime < 120
        except OSError:
            recent = False
        if stored is not None and not recent:
            try:
                marker.touch(mode=0o600)
            except OSError:
                pass
            print(stored)
            return 0
        rejected = stored is not None

    dialog = QDialog()
    dialog.setWindowTitle("Rsync Commander")
    dialog.setWindowFlag(Qt.WindowType.WindowStaysOnTopHint)
    if account:
        title = T("Heslo pre %s") % host
    elif trimmed.lower().startswith("enter passphrase for key"):
        title = T("Heslo ku kľúču")
    else:
        title = T("Server %s sa pýta") % host
    heading = QLabel(title)
    font = heading.font()
    font.setBold(True)
    heading.setFont(font)
    text = QLabel((T("Uložené heslo server neprijal.") + "\n" if rejected else "") + prompt)
    text.setWordWrap(True)
    field = QLineEdit()
    field.setEchoMode(QLineEdit.EchoMode.Password)
    save = QCheckBox(T("Uložiť do peňaženky systému"))
    save.setChecked(rejected)
    buttons = QDialogButtonBox(QDialogButtonBox.StandardButton.Ok | QDialogButtonBox.StandardButton.Cancel)
    buttons.accepted.connect(dialog.accept)
    buttons.rejected.connect(dialog.reject)
    layout = QVBoxLayout(dialog)
    layout.addWidget(heading)
    layout.addWidget(text)
    layout.addWidget(field)
    if can_store:
        layout.addWidget(save)
    layout.addWidget(buttons)
    dialog.resize(420, dialog.sizeHint().height())
    field.setFocus()
    if dialog.exec() != QDialog.DialogCode.Accepted:
        return 1
    password = field.text()
    if can_store and save.isChecked():
        Secrets.set(account, password)
        try:
            marker.touch(mode=0o600)
        except OSError:
            pass
    print(password)
    return 0


# MARK: - Aktualizácie -------------------------------------------------------------------------------

class UpdateCheck:
    """Kontrola novej verzie. Jediné spojenie okna mimo vašich serverov: jedna anonymná otázka na verejné API
    GitHubu (číslo posledného vydania). Sťahuje sa až po kliknutí na Aktualizovať teraz (Windows: SelfUpdate,
    Linux z apt repozitára: AptUpdate). Dá sa vypnúť v Nastaveniach."""
    PAGE = "https://github.com/Lacike007/rsync-commander/releases/latest"
    API = "https://api.github.com/repos/Lacike007/rsync-commander/releases/latest"

    @staticmethod
    def parts(version: str) -> list[int]:
        """Čísla verzie: "v2.10.1" → [2, 10, 1]; čokoľvek za číslami (napr. "-beta") sa nepočíta."""
        text = version.strip()
        text = text[1:] if text[:1] in ("v", "V") else text
        return [int(re.match(r"\d*", part).group() or 0) for part in text.split(".")] if text else []

    @staticmethod
    def is_newer(candidate: str, current: str) -> bool:
        a, b = UpdateCheck.parts(candidate), UpdateCheck.parts(current)
        size = max(len(a), len(b))
        a, b = a + [0] * (size - len(a)), b + [0] * (size - len(b))
        return a > b

    @staticmethod
    def tag_version(tag) -> str | None:
        if not isinstance(tag, str) or not 0 < len(tag) <= 20 or not re.fullmatch(r"[A-Za-z0-9.\-]+", tag):
            return None
        return tag[1:] if tag.startswith("v") else tag

    @staticmethod
    def fetch() -> str | None:
        """Číslo posledného vydania; None = nepodarilo sa."""
        request = urllib.request.Request(UpdateCheck.API, headers={"Accept": "application/vnd.github+json",
                                                                   "User-Agent": "RsyncCommander"})
        try:
            with urllib.request.urlopen(request, timeout=15) as response:  # noqa: S310 – pevná adresa https
                if response.status != 200:
                    return None
                return UpdateCheck.tag_version(json.loads(response.read(1024 * 1024)).get("tag_name"))
        except (OSError, ValueError, AttributeError):
            return None


class AptUpdate:
    """Linux nainštalovaný z apt repozitára (balík .deb): aktualizácia cez apt. Aktualizuje sa len balík
    rsync-commander – nikdy celý systém. Heslo pýta systém (pkexec).
    Ručná inštalácia (tar.gz, install.sh) ostáva pri stránke vydania."""
    PACKAGE = "rsync-commander"
    SOURCES = "/etc/apt/sources.list.d/rsync-commander.sources"
    LIB = "/usr/lib/rsync-commander"
    LAUNCHER = "/usr/bin/rsync-commander"
    MANUAL = "sudo apt update && sudo apt install --only-upgrade rsync-commander"

    @staticmethod
    def installed_version() -> str | None:
        """Verzia balíka podľa dpkg; None = balík nie je nainštalovaný."""
        try:
            done = subprocess.run(["dpkg-query", "-W", "-f=${Status}\t${Version}", AptUpdate.PACKAGE],
                                  capture_output=True, text=True, timeout=10)
        except (OSError, subprocess.SubprocessError):
            return None
        status, _, version = done.stdout.partition("\t")
        return version.strip() or None if done.returncode == 0 and status.endswith(" installed") else None

    @staticmethod
    def available() -> bool:
        """Toto okno beží z balíka (/usr/lib/rsync-commander), repozitár je zapnutý a je pkexec aj apt-get."""
        if ON_WINDOWS or sys.platform == "darwin" or HERE != Path(AptUpdate.LIB):
            return False
        return (os.path.isfile(AptUpdate.SOURCES) and bool(shutil.which("pkexec")) and os.path.exists("/usr/bin/apt-get")
                and AptUpdate.installed_version() is not None)

    @staticmethod
    def command() -> list[str]:
        """Jedno okno na heslo pre oba kroky; pevný text bez čohokoľvek z vonku. Obnovia sa zoznamy všetkých
        repozitárov (ako v Discoveri) – obnova len nášho by rozbila háčiky distribúcie (KDE neon si po nej hľadá
        svoje pripnutia). Keď cudzí repozitár zlyhá, inštalácia aj tak beží; či pribudla nová verzia, overí okno.
        Upravený súbor repozitára (conffile) ostane, ako ho má používateľ."""
        script = ("export DEBIAN_FRONTEND=noninteractive; cd /; /usr/bin/apt-get update; "
                  "/usr/bin/apt-get install --only-upgrade -y -o Dpkg::Options::=--force-confold "
                  f"{AptUpdate.PACKAGE}")
        return ["pkexec", "/bin/sh", "-c", script]

    @staticmethod
    def relaunch_arguments(pid: int, launcher: str | None = None) -> list[str]:
        """Spustí novú verziu až po skončení tejto (inak by ju zachytila ešte bežiaca appka)."""
        return ["/bin/sh", "-c", 'while kill -0 "$0" 2>/dev/null; do sleep 0.2; done; exec "$1"',
                str(pid), launcher or AptUpdate.LAUNCHER]

    @staticmethod
    def relaunch(window, launcher: str | None = None) -> None:
        """Zavrie appku a spustí ju znova (novú verziu z disku)."""
        arguments = AptUpdate.relaunch_arguments(os.getpid(), launcher)
        started = QProcess.startDetached(arguments[0], arguments[1:])
        if started[0] if isinstance(started, tuple) else started:
            window.quit_app()


class UpdateFailed(Exception):
    """Aktualizácia sa nedá dokončiť; text je pre používateľa."""


class SelfUpdate:
    """Aktualizácia jedným klikom na Windowse (ako v SiteChecku).

    Pri každom vydaní je v ňom malý manifest (verzia, názov inštalátora, jeho SHA-256) podpísaný kľúčom Ed25519,
    ktorý má len vydavateľ (scripts/release/update-manifest.sh). Appka manifest stiahne, overí podpis verejným
    kľúčom, ktorý nesie v sebe, potom stiahne inštalátor a spustí ho len vtedy, keď sedí jeho SHA-256. Kto by
    ovládol účet na GitHube, cudzí inštalátor tak nepodvrhne. Súbor, ktorý stiahne sama appka, nenesie značku
    „stiahnuté z internetu“, takže SmartScreen sa nepýta. Inštalátor beží potichu, appku zavrie a znova spustí.
    """
    PUBLIC_KEY = "9bbca8eb2b5735f6ece3b524115ad201f64504799a8eaeca9372c02846c87d52"
    BASE = "https://github.com/Lacike007/rsync-commander/releases"
    MANIFEST = "rsync-commander-update.json"
    PREFIX = "rsc-update-"
    MAX_BYTES = 400_000_000
    SETUP_ARGS = ["/SILENT", "/SUPPRESSMSGBOXES", "/NORESTART", "/CLOSEAPPLICATIONS", "/RELAUNCH"]
    SETUP_NAME = re.compile(r"rsync-commander-[0-9]+(\.[0-9]+){1,3}-windows-x64-setup\.exe")

    @staticmethod
    def _test() -> bool:
        """Skúšky (RSC_UPDATE_TEST=1) môžu použiť vlastný kľúč a server na tomto počítači – inak nič z prostredia."""
        return os.environ.get("RSC_UPDATE_TEST") == "1"

    @staticmethod
    def base() -> str:
        custom = os.environ.get("RSC_UPDATE_BASE", "") if SelfUpdate._test() else ""
        return custom.rstrip("/") if custom and SelfUpdate.allowed_url(custom) else SelfUpdate.BASE

    @staticmethod
    def public_key() -> str:
        return (os.environ.get("RSC_UPDATE_PUBKEY") if SelfUpdate._test() else None) or SelfUpdate.PUBLIC_KEY

    @staticmethod
    def allowed_url(url: str) -> bool:
        parts = urllib.parse.urlsplit(url)
        return parts.scheme == "https" or (SelfUpdate._test() and parts.scheme == "http"
                                           and parts.hostname in ("127.0.0.1", "localhost"))

    @staticmethod
    def available() -> bool:
        """Len zabalená appka na Windowse nainštalovaná inštalátorom (vedľa nej je jeho odinštalátor)."""
        return ON_WINDOWS and bool(getattr(sys, "frozen", False)) and (Path(sys.executable).parent / "unins000.exe").is_file()

    @staticmethod
    def fetch(url: str, limit: int, sink=None, progress=None, cancelled=None) -> bytes:
        """Stiahne `url` (len https, aj po presmerovaní). Bez `sink` vráti obsah, inak ho píše do `sink`."""
        if not SelfUpdate.allowed_url(url):
            raise UpdateFailed(T("Adresa aktualizácie nie je zabezpečená (https)."))
        request = urllib.request.Request(url, headers={"User-Agent": f"RsyncCommander/{VERSION}"})
        try:
            with urllib.request.urlopen(request, timeout=30) as response:  # noqa: S310 – overené vyššie
                if not SelfUpdate.allowed_url(response.geturl()):
                    raise UpdateFailed(T("Adresa aktualizácie nie je zabezpečená (https)."))
                total = int(response.headers.get("Content-Length") or 0)
                if total > limit:
                    raise UpdateFailed(T("Súbor aktualizácie je príliš veľký."))
                chunks, done = [], 0
                while True:
                    if cancelled and cancelled():
                        raise UpdateFailed(T("Aktualizácia bola zrušená."))
                    chunk = response.read(1 << 16)
                    if not chunk:
                        break
                    done += len(chunk)
                    if done > limit:
                        raise UpdateFailed(T("Súbor aktualizácie je príliš veľký."))
                    if sink is None:
                        chunks.append(chunk)
                    else:
                        sink(chunk)
                    if progress:
                        progress(done, total)
                return b"".join(chunks)
        except UpdateFailed:
            raise
        except (OSError, ValueError) as error:
            raise UpdateFailed(T("Aktualizáciu sa nepodarilo stiahnuť: %s") % error) from error

    @staticmethod
    def verify(manifest: bytes, signature: bytes, key_hex: str) -> dict | None:
        """Obsah manifestu, ak podpis sedí a údaje dávajú zmysel; inak None."""
        try:
            from cryptography.exceptions import InvalidSignature
            from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
            Ed25519PublicKey.from_public_bytes(bytes.fromhex(key_hex)).verify(
                base64.b64decode(signature.strip(), validate=True), manifest)
            data = json.loads(manifest.decode("utf-8"))
        except (InvalidSignature, ValueError, ImportError, UnicodeDecodeError):
            return None
        version = data.get("version") if isinstance(data, dict) else None
        setup = (data.get("files") or {}).get("windows") if isinstance(data, dict) else None
        digest = (data.get("sha256") or {}).get("windows") if isinstance(data, dict) else None
        if (data.get("app") != "rsync-commander" or not isinstance(version, str) or UpdateCheck.tag_version(version) != version
                or not isinstance(setup, str) or not SelfUpdate.SETUP_NAME.fullmatch(setup)
                or not isinstance(digest, str) or not re.fullmatch(r"[0-9a-f]{64}", digest)):
            return None
        return {"version": version, "setup": setup, "sha256": digest}

    @staticmethod
    def prepare(progress=None, cancelled=None) -> tuple[str, Path]:
        """Stiahne a overí najnovší inštalátor. Vráti (verzia, cesta k inštalátoru)."""
        base = SelfUpdate.base()
        manifest = SelfUpdate.fetch(f"{base}/latest/download/{SelfUpdate.MANIFEST}", 64 * 1024)
        signature = SelfUpdate.fetch(f"{base}/latest/download/{SelfUpdate.MANIFEST}.sig", 4 * 1024)
        info = SelfUpdate.verify(manifest, signature, SelfUpdate.public_key())
        if info is None:
            raise UpdateFailed(T("Podpis aktualizácie nesedí – nič sa neinštaluje. Stiahnite si ju zo stránky vydania."))
        if not UpdateCheck.is_newer(info["version"], VERSION):
            raise UpdateFailed(T("Rsync Commander %s je aktuálny.") % VERSION)
        folder = Path(tempfile.mkdtemp(prefix=SelfUpdate.PREFIX))
        setup = folder / info["setup"]
        digest = hashlib.sha256()
        try:
            with open(setup, "wb") as out:
                def sink(chunk: bytes) -> None:
                    digest.update(chunk)
                    out.write(chunk)
                SelfUpdate.fetch(f"{base}/download/v{info['version']}/{info['setup']}", SelfUpdate.MAX_BYTES,
                                 sink, progress, cancelled)
            if digest.hexdigest() != info["sha256"]:
                raise UpdateFailed(T("Stiahnutý inštalátor nesedí s podpísaným kontrolným súčtom – nič sa neinštaluje."))
        except BaseException:
            shutil.rmtree(folder, ignore_errors=True)
            raise
        return info["version"], setup

    @staticmethod
    def launch(setup: Path) -> None:
        """Spustí inštalátor potichu; appku zavrie on (/CLOSEAPPLICATIONS) a po inštalácii ju znova spustí."""
        flags = 0x00000008 | 0x00000200   # DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP
        subprocess.Popen([str(setup), *SelfUpdate.SETUP_ARGS], cwd=str(setup.parent), close_fds=True,  # noqa: S603
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         creationflags=flags if ON_WINDOWS else 0)


# MARK: - Import z FileZilly -------------------------------------------------------------------------

class FileZilla:
    """Prenos uložených miest z FileZilly (Site Manager) do obľúbených."""

    @staticmethod
    def site_manager() -> Path:
        if ON_WINDOWS:
            return Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming") / "FileZilla" / "sitemanager.xml"
        return Path.home() / ".config" / "filezilla" / "sitemanager.xml"

    @staticmethod
    def decode_remote_dir(raw: str) -> str | None:
        """FileZilla ukladá cestu ako "1 0 4 home 3 web": typ, dĺžka prefixu, potom dvojice dĺžka + časť."""
        position = 0

        def read_int() -> int | None:
            nonlocal position
            match = re.compile(r"\d+").match(raw, position)
            if not match:
                return None
            position = match.end() + (1 if raw[match.end():match.end() + 1] == " " else 0)
            return int(match.group())

        def read_text(length: int) -> str | None:
            nonlocal position
            if position + length > len(raw):
                return None
            text = raw[position:position + length]
            position += length
            position += 1 if raw[position:position + 1] == " " else 0
            return text
        if not raw or read_int() is None:
            return None
        prefix = read_int()
        if prefix is None:
            return None
        if prefix > 0:
            read_text(prefix)
        parts = []
        while position < len(raw):
            length = read_int()
            part = read_text(length) if length is not None else None
            if part is None:
                return None
            parts.append(part)
        return "/" + "/".join(parts)

    @staticmethod
    def load(path: Path) -> list[dict]:
        sites = []
        for element in ElementTree.parse(path).getroot().iter("Server"):
            def text(name: str) -> str:
                return (element.findtext(name) or "").strip()
            password = None
            node = element.find("Pass")
            if node is not None and node.text:
                if node.get("encoding") == "base64":
                    try:
                        password = base64.b64decode(node.text.strip()).decode("utf-8")
                    except ValueError:
                        password = None
                else:
                    password = node.text
            site = {"name": text("Name"), "host": text("Host"), "port": int(text("Port")) if text("Port").isdigit() else 22,
                    "protocol": int(text("Protocol")) if text("Protocol").isdigit() else 0, "user": text("User"),
                    "password": password, "key": text("Keyfile") or None, "folder": FileZilla.decode_remote_dir(text("RemoteDir"))}
            if site["host"]:
                sites.append(site)
        return sites

    @staticmethod
    def run(include_passwords: bool, path: Path | None = None) -> dict:
        outcome = {"imported": [], "updated": [], "skipped": [], "warnings": [], "passwords": 0}
        try:
            sites = FileZilla.load(path or FileZilla.site_manager())
        except (OSError, ElementTree.ParseError) as error:
            outcome["warnings"].append(str(error))
            return outcome
        for site in sites:
            label = site["name"] or site["host"]
            if site["protocol"] != 1:
                # 0 = FTP, 3/4 = FTPS, ostatné sú cloudové úložiská.
                kind = {0: "FTP", 3: "FTPS", 4: "FTPS", 6: "FTP"}.get(site["protocol"], f"protocol {site['protocol']}")
                outcome["skipped"].append((label, T("%s – rsync vie len SSH/SFTP") % kind))
                continue
            host = f"{site['user']}@{site['host']}" if site["user"] else site["host"]
            if not valid_host(host) or "@" in site["user"]:
                outcome["skipped"].append((label, T("neplatný názov servera alebo používateľa")))
                continue
            key = site["key"]
            if key:
                expanded = os.path.expanduser(key)
                if not os.path.isfile(expanded):
                    outcome["warnings"].append(T("%s: kľúčový súbor sa nenašiel (%s)") % (label, key))
                    key = None
                elif is_putty_key(expanded):
                    outcome["warnings"].append(T("%s: kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť") % label)
                    key = None
            Servers.remember(host, site["port"], key or Servers.key(host))
            folder = site["folder"] or ""
            if Favorites.add(f"{host}:{folder}", site["name"][:200] or None):
                outcome["imported"].append(label)
            else:
                outcome["updated"].append(label)
            if include_passwords and site["password"] and Secrets.available() and Secrets.set(host, site["password"]):
                outcome["passwords"] += 1
        return outcome


def is_putty_key(path: str) -> bool:
    try:
        with open(path, "rb") as handle:
            return handle.read(20).startswith(b"PuTTY-User-Key-File")
    except OSError:
        return False


# MARK: - Model zoznamu -----------------------------------------------------------------------------

# Ťahanie medzi panelmi: cesty po riadkoch (aj zo servera či z archívu, kde adresa súboru neexistuje).
PATHS_MIME = "application/x-rsynccommander-paths"


def dragged_paths(mime: QMimeData) -> list[str]:
    if mime.hasFormat(PATHS_MIME):
        # Zoznam ciest ako JSON: meno súboru s novým riadkom (na Linuxe povolené) by inak pridalo ďalší zdroj
        # prenosu, napr. „x⏎/home/ja/.ssh“.
        try:
            paths = json.loads(bytes(mime.data(PATHS_MIME)).decode("utf-8"))
        except ValueError:
            return []
        return [p for p in paths if isinstance(p, str) and p] if isinstance(paths, list) else []
    # Cesty v tvare systému („C:\\a“, nie „C:/a“), aby sa dali porovnávať s cestami panelov.
    return [os.path.normpath(url.toLocalFile()) for url in mime.urls() if url.isLocalFile()]


def same_names(paths: list[str]) -> str | None:
    """Názov, ktorý je medzi cestami viackrát (položky z rôznych priečinkov virtuálneho panela), alebo None."""
    seen: set[str] = set()
    for path in paths:
        name = os.path.basename(path.rstrip("/\\")) or path
        if name.lower() in seen:
            return name
        seen.add(name.lower())
    return None


@dataclass
class Entry:
    name: str
    path: str
    is_dir: bool
    size: int | None = None
    mtime: int | None = None
    is_parent: bool = False


class FileModel(QAbstractTableModel):
    COLUMNS = ("Názov", "Veľkosť", "Zmenené")

    def __init__(self) -> None:
        super().__init__()
        # all_entries: všetko v priečinku; entries: čo prešlo filtrom a je vidieť.
        self.all_entries: list[Entry] = []
        self.entries: list[Entry] = []
        self.filter_text = ""
        self.parent_entry: Entry | None = None
        self.local = True
        self.icons = QFileIconProvider()
        self.folder_icon = themed("folder", self.icons.icon(QFileIconProvider.IconType.Folder))
        self.file_icon = themed("text-x-generic", self.icons.icon(QFileIconProvider.IconType.File))
        self.up_icon = QIcon.fromTheme("go-up", QApplication.style().standardIcon(QStyle.StandardPixmap.SP_FileDialogToParent))
        self.sort_column, self.sort_order = 0, Qt.SortOrder.AscendingOrder
        self._mime_icons: dict[str, QIcon] = {}
        self._mimes = QMimeDatabase()
        # Spočítané veľkosti priečinkov (cesta → bajty) a priečinky, ktoré sa práve počítajú.
        self.folder_sizes: dict[str, int] = {}
        self.sizing: set[str] = set()
        # Téma panelov (farby a písmo); bez nej bežný vzhľad systému.
        self.theme: dict | None = None
        self.theme_fonts: tuple | None = None

    def set_theme(self, theme: dict | None) -> None:
        self.theme = theme
        self.theme_fonts = None
        if theme:
            font = (QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont) if theme.get("monospaced", True)
                    else QApplication.font())
            bold = type(font)(font)
            bold.setBold(True)
            self.theme_fonts = (font, bold)
        if self.rowCount():
            self.dataChanged.emit(self.index(0, 0), self.index(self.rowCount() - 1, self.columnCount() - 1))

    def shown_size(self, entry: Entry) -> int | None:
        return entry.size if not entry.is_dir else self.folder_sizes.get(entry.path)

    def sizes_changed(self) -> None:
        self.layoutAboutToBeChanged.emit()
        if self.sort_column == 1:
            self._sort()
        self.layoutChanged.emit()

    @property
    def rows(self) -> list[Entry]:
        return ([self.parent_entry] if self.parent_entry else []) + self.entries

    def set_entries(self, entries: list[Entry], parent: str | None, local: bool) -> None:
        self.beginResetModel()
        self.local = local
        self.all_entries = entries
        self.parent_entry = Entry("..", parent, True, is_parent=True) if parent is not None else None
        self._sort()
        self.endResetModel()

    def set_filter(self, text: str) -> None:
        if text == self.filter_text:
            return
        self.beginResetModel()
        self.filter_text = text
        self._sort()
        self.endResetModel()

    def rowCount(self, parent=QModelIndex()) -> int:  # noqa: N802 (Qt)
        return 0 if parent.isValid() else len(self.rows)

    def columnCount(self, parent=QModelIndex()) -> int:  # noqa: N802
        return 3

    def headerData(self, section, orientation, role=Qt.ItemDataRole.DisplayRole):  # noqa: N802
        if orientation == Qt.Orientation.Horizontal and role == Qt.ItemDataRole.DisplayRole:
            return T(self.COLUMNS[section])
        return None

    def _icon(self, entry: Entry) -> QIcon:
        if entry.is_parent:
            return self.up_icon
        if entry.is_dir:
            return self.folder_icon
        # Podľa prípony (rovnako lokálne aj na serveri); ikony sa pamätajú, aby sa zoznam kreslil rýchlo.
        ext = entry.name.rsplit(".", 1)[-1].lower() if "." in entry.name else ""
        if ext not in self._mime_icons:
            mime = self._mimes.mimeTypeForFile(entry.name, QMimeDatabase.MatchMode.MatchExtension)
            icon = themed(mime.iconName())
            if icon.isNull():
                icon = themed(mime.genericIconName(), self.file_icon)
            self._mime_icons[ext] = icon
        return self._mime_icons[ext]

    def flags(self, index):
        base = Qt.ItemFlag.ItemIsEnabled | Qt.ItemFlag.ItemIsSelectable
        if index.isValid() and index.row() < len(self.rows) and not self.rows[index.row()].is_parent:
            base |= Qt.ItemFlag.ItemIsDragEnabled
        return base

    def supportedDragActions(self):  # noqa: N802
        return Qt.DropAction.CopyAction | Qt.DropAction.MoveAction

    def mimeTypes(self):  # noqa: N802
        return [PATHS_MIME, "text/uri-list"]

    def mimeData(self, indexes):  # noqa: N802
        rows = sorted({index.row() for index in indexes})
        entries = [self.rows[r] for r in rows if r < len(self.rows) and not self.rows[r].is_parent]
        data = QMimeData()
        data.setData(PATHS_MIME, json.dumps([e.path for e in entries], ensure_ascii=False).encode())
        # Obyčajné priečinky aj ako adresy súborov, aby sa dali pustiť do Dolphinu či na plochu.
        if self.local:
            data.setUrls([QUrl.fromLocalFile(e.path) for e in entries])
        return data

    def data(self, index, role=Qt.ItemDataRole.DisplayRole):
        if not index.isValid():
            return None
        entry = self.rows[index.row()]
        column = index.column()
        if role == Qt.ItemDataRole.DisplayRole:
            if column == 0:
                return entry.name
            if column == 1:
                classic = bool(self.theme and self.theme.get("classic"))
                if entry.is_parent:
                    return "▶UP--DIR◀" if classic else ""
                if entry.path in self.sizing:
                    return "…"
                size = self.shown_size(entry)
                if size is not None:
                    return human_size(size)
                return "▶SUB-DIR◀" if classic and entry.is_dir else "—"
            if column == 2 and entry.mtime:
                return QLocale().toString(QDateTime.fromSecsSinceEpoch(entry.mtime), QLocale.FormatType.ShortFormat)
        elif role == Qt.ItemDataRole.DecorationRole and column == 0:
            return self._icon(entry)
        elif role == Qt.ItemDataRole.TextAlignmentRole and column == 1:
            return int(Qt.AlignmentFlag.AlignRight | Qt.AlignmentFlag.AlignVCenter)
        elif role == Qt.ItemDataRole.ToolTipRole and column == 0 and not entry.is_parent:
            return plain(entry.path)
        elif role == Qt.ItemDataRole.ForegroundRole and self.theme:
            if column == 0:
                return QColor("#" + self.theme["folder" if entry.is_dir or entry.is_parent else "text"])
            return QColor("#" + self.theme["secondary"])
        elif role == Qt.ItemDataRole.FontRole and self.theme_fonts:
            return self.theme_fonts[1 if column == 0 and entry.is_dir else 0]
        elif role == Qt.ItemDataRole.SizeHintRole and column in (1, 2):
            # Veľkosť a dátum celé: štýl Windows 11 má okolo textu viac miesta, než ráta „podľa obsahu“
            # (dátum sa inak orezal na „13. 12. 2026 1…“).
            text = self.data(index, Qt.ItemDataRole.DisplayRole) or ""
            font = self.theme_fonts[0] if self.theme_fonts else QApplication.font()
            return QSize(QFontMetrics(font).horizontalAdvance(text) + 24, QFontMetrics(font).height() + 8)
        return None

    def sort(self, column, order=Qt.SortOrder.AscendingOrder) -> None:
        self.layoutAboutToBeChanged.emit()
        # Označenie a kurzor sa držia položiek, nie čísel riadkov: inak by po kliknutí na hlavičku
        # ostalo označené to, čo sa na ten riadok práve presunulo, a F8 či F5 by mierili inam.
        old = self.persistentIndexList()
        held = [self.entries[i.row()] if 0 <= i.row() < len(self.entries) else None for i in old]
        self.sort_column, self.sort_order = column, order
        self._sort()
        rows = {id(entry): row for row, entry in enumerate(self.entries)}
        self.changePersistentIndexList(old, [self.index(rows[id(e)], i.column()) if e is not None and id(e) in rows else QModelIndex()
                                             for i, e in zip(old, held)])
        self.layoutChanged.emit()

    def _sort(self) -> None:
        reverse = self.sort_order == Qt.SortOrder.DescendingOrder
        def name_key(entry: Entry):
            return entry.name.casefold()

        if self.sort_column == 1:
            key = lambda e: (self.shown_size(e) or 0, name_key(e))  # noqa: E731
        elif self.sort_column == 2:
            key = lambda e: (e.mtime or 0, name_key(e))  # noqa: E731
        else:
            key = name_key
        needle = folded(self.filter_text.strip())
        shown = [e for e in self.all_entries if needle in folded(e.name)] if needle else self.all_entries
        folders = sorted([e for e in shown if e.is_dir], key=key, reverse=reverse)
        files = sorted([e for e in shown if not e.is_dir], key=key, reverse=reverse)
        self.entries = folders + files


# MARK: - Panel --------------------------------------------------------------------------------------

class PaneTable(QTableView):
    keyPressed = Signal(object)
    focused = Signal()
    dropped = Signal(list, int, bool)

    def __init__(self) -> None:
        super().__init__()
        self.setDragEnabled(True)
        self.setAcceptDrops(True)
        self.setDragDropMode(QAbstractItemView.DragDropMode.DragDrop)
        self.setDefaultDropAction(Qt.DropAction.CopyAction)
        self.setDropIndicatorShown(False)

    # Ťahanie myšou: bežne kópia, so Shiftom presun (ako v Dolphine).
    def _offer(self, event) -> None:
        if not dragged_paths(event.mimeData()):
            event.ignore()
            return
        move = bool(event.keyboardModifiers() & Qt.KeyboardModifier.ShiftModifier)
        event.setDropAction(Qt.DropAction.MoveAction if move else Qt.DropAction.CopyAction)
        event.accept()

    def dragEnterEvent(self, event) -> None:  # noqa: N802
        self._offer(event)

    def dragMoveEvent(self, event) -> None:  # noqa: N802
        self._offer(event)

    def dropEvent(self, event) -> None:  # noqa: N802
        sources = dragged_paths(event.mimeData())
        if not sources:
            event.ignore()
            return
        move = bool(event.keyboardModifiers() & Qt.KeyboardModifier.ShiftModifier)
        index = self.indexAt(event.position().toPoint())
        # Vždy ako kópia: zdroj pri presune zmaže až rsync po overení, nie ten, kto ťahal.
        event.setDropAction(Qt.DropAction.CopyAction)
        event.accept()
        row = index.row() if index.isValid() else -1
        # Až po skončení ťahania – prenos môže ukázať potvrdzovacie okno.
        QTimer.singleShot(0, lambda: self.dropped.emit(sources, row, move))

    def keyPressEvent(self, event) -> None:  # noqa: N802
        self.keyPressed.emit(event)
        if not event.isAccepted():
            return
        super().keyPressEvent(event)

    def focusInEvent(self, event) -> None:  # noqa: N802
        self.focused.emit()
        super().focusInEvent(event)


class Pane(QWidget):
    activated = Signal()
    pathChanged = Signal()
    command = Signal(str)
    transferRequested = Signal(list, str, bool)
    sendRequested = Signal(list, str)
    loadFinished = Signal()
    connectFailed = Signal(str, str)

    def __init__(self, window: "MainWindow", name: str) -> None:
        super().__init__()
        self.window_ref = window
        self.name = name
        self.path = ""
        self.show_hidden = False
        # Karty: každá má svoj priečinok a vlastnú históriu (späť / dopredu).
        self.tabs: list[dict] = [{"path": "", "back": [], "forward": []}]
        self.tab_index = 0
        self.size_run = 0
        self.process: QProcess | None = None
        # Virtuálny panel: (názov, celé cesty) – výsledky hľadania alebo duplicity ako zoznam v paneli.
        self.virtual: tuple[str, list[str]] | None = None
        self.loading = False
        self.error: str | None = None
        self.pending_select: set[str] = set()

        def tool(icon: QIcon, tip: str, text: str = "") -> QToolButton:
            button = QToolButton()
            if icon.isNull():
                button.setText(text)
            else:
                button.setIcon(icon)
            button.setToolTip(tip)
            button.setFocusPolicy(Qt.FocusPolicy.NoFocus)
            return button

        style = self.style()
        # Poradie ako na macOS: hore, obľúbené, server, cesta, filter, „…“.
        up = tool(QIcon.fromTheme("go-up", style.standardIcon(QStyle.StandardPixmap.SP_ArrowUp)), T("O úroveň vyššie (Backspace)"))
        up.clicked.connect(self.go_up)
        self.favorites_button = tool(QIcon.fromTheme("folder", style.standardIcon(QStyle.StandardPixmap.SP_DirIcon)),
                                     T("Obľúbené priečinky a disky"))
        self.favorites_button.setPopupMode(QToolButton.ToolButtonPopupMode.InstantPopup)
        self.favorites_button.setStyleSheet("QToolButton::menu-indicator { image: none; }")
        self.favorites_menu = QMenu(self)
        self.favorites_menu.setToolTipsVisible(True)
        self.favorites_menu.aboutToShow.connect(self._fill_favorites)
        self.favorites_button.setMenu(self.favorites_menu)
        connect = tool(QIcon.fromTheme("globe", QIcon.fromTheme("network-server")), T("Pripojiť sa k serveru alebo sieťovému priečinku"), "@")
        connect.clicked.connect(lambda: self.command.emit("connect"))
        self.path_field = QLineEdit()
        self.path_field.setPlaceholderText(T("/cesta alebo user@server:/cesta"))
        self.path_field.returnPressed.connect(self._path_entered)
        filter_button = tool(QIcon.fromTheme("view-filter"), T("Filtrovať názvy v tomto priečinku (Ctrl+F)"), "≡")
        filter_button.clicked.connect(lambda: self.toggle_filter())
        choose = tool(QIcon(), T("Vybrať priečinok…"), "…")
        choose.clicked.connect(self.choose_folder)

        top = QHBoxLayout()
        top.setContentsMargins(0, 0, 0, 0)
        top.setSpacing(6)
        for widget in (up, self.favorites_button, connect):
            top.addWidget(widget)
        top.addWidget(self.path_field, 1)
        top.addWidget(filter_button)
        top.addWidget(choose)

        self.filter_field = QLineEdit()
        self.filter_field.setPlaceholderText(T("Filtrovať názvy v tomto priečinku"))
        self.filter_field.setClearButtonEnabled(True)
        self.filter_field.textChanged.connect(self._filter_changed)
        self.filter_field.returnPressed.connect(lambda: self.table.setFocus())
        self.filter_field.hide()
        close_filter = QShortcut(QKeySequence("Escape"), self.filter_field, activated=lambda: self.toggle_filter(False))
        close_filter.setContext(Qt.ShortcutContext.WidgetShortcut)

        self.model = FileModel()
        self.table = PaneTable()
        self.table.setModel(self.model)
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setSelectionMode(QAbstractItemView.SelectionMode.ExtendedSelection)
        self.table.setShowGrid(False)
        self.table.setSortingEnabled(True)
        self.table.sortByColumn(0, Qt.SortOrder.AscendingOrder)
        self.table.verticalHeader().hide()
        self.table.verticalHeader().setDefaultSectionSize(self.fontMetrics().height() + 8)
        self.table.setAlternatingRowColors(True)
        self.table.setWordWrap(False)
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        header = self.table.horizontalHeader()
        header.setSectionResizeMode(0, QHeaderView.ResizeMode.Stretch)
        header.setSectionResizeMode(1, QHeaderView.ResizeMode.ResizeToContents)
        header.setSectionResizeMode(2, QHeaderView.ResizeMode.ResizeToContents)
        header.setHighlightSections(False)
        header.setDefaultAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignVCenter)
        self.table.setIconSize(QSize(18, 18))
        self.table.dropped.connect(self._dropped)
        self.sizesReady.connect(self._sizes_ready)
        self.quickDone.connect(self._quick_done)
        self.load_attempt = 0
        self.table.doubleClicked.connect(lambda _: self.open_current())
        self.table.keyPressed.connect(self._key)
        self.table.focused.connect(self.activated.emit)
        self.table.selectionModel().selectionChanged.connect(lambda *_: self.update_footer())
        self.table.setContextMenuPolicy(Qt.ContextMenuPolicy.CustomContextMenu)
        self.table.customContextMenuRequested.connect(self._context_menu)

        self.footer = QLabel()
        self.footer.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)

        layout = QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(4)
        self.tab_bar = QTabBar()
        self.tab_bar.setExpanding(True)
        self.tab_bar.setTabsClosable(True)
        self.tab_bar.setDrawBase(False)
        self.tab_bar.setElideMode(Qt.TextElideMode.ElideMiddle)
        self.tab_bar.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.tab_bar.tabBarClicked.connect(lambda index: QTimer.singleShot(0, lambda: self._tab_clicked(index)))
        self.tab_bar.tabCloseRequested.connect(lambda index: QTimer.singleShot(0, lambda: self.close_tab(index)))
        self.tab_bar.hide()
        self.flash_timer = QTimer(self)
        self.flash_timer.setSingleShot(True)
        self.flash_timer.timeout.connect(self.update_footer)
        # Sledovanie zobrazeného priečinka: súbor, ktorý doň uloží iná appka (stiahnutie z prehliadača), sa objaví
        # sám. Len lokálne priečinky; servery a archívy sa nesledujú.
        self.watcher = QFileSystemWatcher(self)
        self.watcher.directoryChanged.connect(self._folder_changed)
        self.watched = ""
        self.watch_timer = QTimer(self)
        self.watch_timer.setSingleShot(True)
        self.watch_timer.timeout.connect(self._auto_refresh)
        self.watch_cost = 0.0          # koľko ms trvalo posledné tiché obnovenie – veľký priečinok sa obnovuje redšie
        self.quiet: tuple | None = None  # (priečinok, meno pod kurzorom, riadok kurzora, posun zoznamu) pri tichom obnovení
        self.load_started = 0.0

        layout.addLayout(top)
        layout.addWidget(self.tab_bar)
        layout.addWidget(self.filter_field)
        layout.addWidget(self.table, 1)
        layout.addWidget(self.footer)
        self.apply_theme()

    def apply_theme(self) -> None:
        """Farby a písmo panela podľa zvolenej témy; bez témy bežný vzhľad systému."""
        theme = Themes.current()
        self.model.set_theme(theme)
        if not theme:
            self.table.setStyleSheet("")
            self.table.setAlternatingRowColors(True)
            return
        background, text, selection, selected = (f"#{theme[k]}" for k in ("background", "text", "selection", "selectionText"))
        header = "#" + (theme.get("header") or theme["folder"])
        classic = bool(theme.get("classic"))
        family = "font-family: monospace;" if theme.get("monospaced", True) else ""
        # Dvojitý rámik a zvislé čiary medzi stĺpcami patria len ku klasickej téme (správcovia z DOS-u).
        line = f"border-right: 1px solid {text};" if classic else ""
        self.table.setAlternatingRowColors(False)
        self.table.setStyleSheet(f"""
            QTableView {{ background: {background}; color: {text}; selection-background-color: {selection};
                         selection-color: {selected}; border: {'3px double' if classic else '1px solid'} {text}; {family} }}
            QTableView::item {{ border: none; {line} }}
            QTableView::item:selected {{ background: {selection}; color: {selected}; }}
            QHeaderView {{ background: {background}; }}
            QHeaderView::section {{ background: {background}; color: {header}; border: none; {line}
                                   padding: 3px 6px; font-weight: bold; {family} }}
            QTableCornerButton::section {{ background: {background}; border: none; }}
        """)

    # Stav

    @property
    def remote(self) -> bool:
        return is_remote(self.path)

    @property
    def archive(self) -> str | None:
        return None if self.remote else archive_root(self.path)

    @property
    def plain(self) -> bool:
        return not self.remote and self.archive is None and self.virtual is None

    @property
    def is_virtual(self) -> bool:
        """Virtuálny panel: položky z rôznych priečinkov (výsledky hľadania, duplicity) – pracuje sa s nimi ako
        v priečinku; Backspace alebo „..“ sa vráti do priečinka `path`, z ktorého sa hľadalo. Ako na macOS."""
        return self.virtual is not None

    def show_virtual(self, title: str, folder: str, paths: list[str]) -> None:
        self.navigate(folder)
        self.virtual = (title, list(paths))
        self.path_field.setText("🔍 " + title)
        self.update_watch()
        self.load()
        self.pathChanged.emit()

    def virtual_renamed(self, old: str, new: str) -> None:
        if self.virtual:
            self.virtual = (self.virtual[0], [new if p == old else p for p in self.virtual[1]])
            self.reload()

    def _load_virtual(self) -> None:
        """Položky virtuálneho panela, ktoré ešte existujú (po zmazaní či presune zmiznú)."""
        base = self.path.rstrip(os.sep) + os.sep
        entries, seen = [], set()
        for path in self.virtual[1]:
            if path in seen:
                continue
            seen.add(path)
            try:
                info = os.lstat(path)
            except OSError:
                continue
            name = path[len(base):] if path.startswith(base) else path
            is_dir = os.path.isdir(path)
            entries.append(Entry(name, path, is_dir, None if is_dir else info.st_size, int(info.st_mtime)))
        keep = self.pending_select or {e.name for e in self.selected_entries()}
        self.loading, self.error, self.quiet = False, None, None
        self.model.set_entries(entries, self.path, False)
        self.table.sortByColumn(self.model.sort_column, self.model.sort_order)
        self._select(keep)
        if not keep and len(self.model.rows) > 1:
            selection = self.table.selectionModel()
            selection.setCurrentIndex(self.model.index(1, 0), selection.SelectionFlag.NoUpdate)
        self.pending_select = set()
        self.update_footer()
        self.loadFinished.emit()

    def selected_entries(self) -> list[Entry]:
        rows = sorted({index.row() for index in self.table.selectionModel().selectedRows()})
        return [self.model.rows[r] for r in rows if r < len(self.model.rows) and not self.model.rows[r].is_parent]

    def current_entry(self) -> Entry | None:
        index = self.table.currentIndex()
        if not index.isValid() or index.row() >= len(self.model.rows):
            return None
        return self.model.rows[index.row()]

    def set_active(self, active: bool) -> None:
        font = self.path_field.font()
        font.setBold(active)
        self.path_field.setFont(font)

    # Navigácia

    @property
    def back(self) -> list[str]:
        return self.tabs[self.tab_index]["back"]

    def navigate(self, raw: str, select: set[str] | None = None, remember: bool = True) -> None:
        self.virtual = None
        # Priečinok, ktorého názov sa končí medzerou, sa musí dať otvoriť: orezáva sa len to, čo ako priečinok neexistuje.
        target = raw.lstrip() if is_remote(raw.lstrip()) or os.path.isdir(os.path.expanduser(raw)) else raw.strip()
        if not is_remote(target):
            target = os.path.normpath(os.path.expanduser(target)) if target else str(Path.home())
        tab = self.tabs[self.tab_index]
        if remember and self.path and target != self.path:
            tab["back"].append(self.path)
            del tab["back"][:-50]
            tab["forward"].clear()
        if target != self.path:
            # Spočítané veľkosti patria k priečinku, ktorý opúšťame.
            self.size_run += 1
            self.model.folder_sizes.clear()
            self.model.sizing.clear()
        tab["path"] = target
        if target != self.path and self.filter_field.text():
            self.filter_field.clear()
        self.path = target
        self.path_field.setText(target)
        self.pending_select = select or set()
        self.refresh_tabs()
        self.update_watch()
        self.load()
        self.pathChanged.emit()

    # Sledovanie priečinka

    def update_watch(self) -> None:
        """Sleduje práve zobrazený lokálny priečinok (iný predtým pustí). Volá sa aj po každom načítaní: keď
        sledovaný priečinok niekto zmaže, Qt ho sledovať prestane – po jeho návrate sa sledovanie obnoví."""
        if self.watched and self.watched not in self.watcher.directories():
            self.watched = ""
        target = self.path if self.plain and os.path.isdir(self.path) else ""
        if target == self.watched:
            return
        if self.watched:
            self.watcher.removePath(self.watched)
        self.watched = target if target and self.watcher.addPath(target) else ""

    def _folder_changed(self, _path: str) -> None:
        # Zmeny prichádzajú v dávkach (kopírovanie, rozbaľovanie): obnoví sa raz po krátkej pauze, a veľký priečinok,
        # ktorého výpis trvá dlho, primerane redšie.
        if not self.watch_timer.isActive():
            self.watch_timer.start(int(min(5000, max(400, self.watch_cost * 4))))

    def _auto_refresh(self) -> None:
        """Tiché obnovenie po zmene v priečinku: označenie, kurzor aj posun zoznamu ostanú, kde boli."""
        if not self.plain or self.path != self.watched:
            return
        busy = (self.loading or self.process is not None or QApplication.mouseButtons() != Qt.MouseButton.NoButton
                or self.table.state() == QAbstractItemView.State.EditingState)
        if busy:
            # Práve sa načítava, premenúva alebo ťahá myšou – skúsi sa o chvíľu.
            self.watch_timer.start(400)
            return
        current = self.current_entry()
        quiet = (self.path, current.name if current else None, self.table.currentIndex().row(),
                 self.table.verticalScrollBar().value())
        self.pending_select = {e.name for e in self.selected_entries()}
        self.load(quiet=quiet)

    def load(self, attempt: int = 0, quiet: tuple | None = None) -> None:
        if self.process:
            self.process.kill()
            self.process = None
        if self.virtual is not None:
            self._load_virtual()
            return
        self.load_attempt = attempt
        self.quiet, self.load_started = quiet, time.monotonic()
        self.loading, self.error = True, None
        if quiet is None:
            self.update_footer()  # tiché obnovenie nebliká s „Načítavam…“
        if not ENGINE:
            self.loading, self.error = False, T("Jadro rsynccommander sa nenašlo")
            self.update_footer()
            return
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())
        arguments = ["--list-json", self.path] + (["--hidden"] if self.show_hidden else [])
        process.finished.connect(lambda *_: self._loaded(process))
        process.finished.connect(process.deleteLater)  # inak by sa procesy zbierali, kým okno žije
        self.process = process
        process.start(ENGINE, ENGINE_LANGUAGE + arguments)

    def _loaded(self, process: QProcess) -> None:
        if process is not self.process:
            return
        try:
            process.state()
        except RuntimeError:
            return  # okno sa zatvára a Qt proces už zrušil (výpis dobehol až potom)
        self.process = None
        self.loading = False
        raw = bytes(process.readAllStandardOutput()).decode("utf-8", "replace").strip()
        try:
            answer = json.loads(raw.split("\n")[-1]) if raw else {"error": bytes(process.readAllStandardError()).decode()}
        except (json.JSONDecodeError, IndexError):
            answer = {"error": raw[:300] or "?"}
        keep = self.pending_select or {e.name for e in self.selected_entries()}
        entries = [Entry(item["name"], local_path(item["path"]), bool(item.get("dir")), item.get("size"), item.get("mtime"))
                   for item in answer.get("entries", [])]
        self.error = answer.get("error")
        if answer.get("noRsync") and self.remote:
            HOSTS_WITHOUT_RSYNC.add(split_remote(self.path)[0])
        if self.error and self.remote:
            # Server sa neozval alebo odmietol: povieme to nahlas a panel vrátime tam, kde bol.
            failed, message = self.path, self.error
            previous = next((p for p in reversed(self.back) if not is_remote(p)), str(Path.home()))
            while self.back and self.back[-1] != previous:
                self.back.pop()
            if self.back:
                self.back.pop()
            self.navigate(previous, remember=False)
            self.connectFailed.emit(failed, message)
            return
        quiet, self.quiet = self.quiet, None
        self.model.set_entries(entries, parent_of(self.path), self.plain)
        self.table.sortByColumn(self.model.sort_column, self.model.sort_order)
        if quiet and quiet[0] == self.path:
            self.watch_cost = (time.monotonic() - self.load_started) * 1000
            self._restore_view(keep, quiet[1], quiet[2], quiet[3])
        else:
            self._select(keep)
        self.pending_select = set()
        self.update_watch()
        self.update_footer()
        self.loadFinished.emit()
        # Sieťový disk (SMB, NFS cez gio) pri prvom otvorení často vráti prázdny výpis, kým sa spojenie
        # nedokončí. Prázdny alebo chybný výpis sa preto ešte niekoľkokrát zopakuje – kým sa nepohnete inam.
        delays = [400, 1000, 2000, 4000]
        if self.plain and (not entries or self.error) and self.load_attempt < len(delays):
            path, attempt = self.path, self.load_attempt
            QTimer.singleShot(delays[attempt], lambda: self.path == path and self.process is None and self.load(attempt + 1))

    def _select(self, names: set[str], scroll: bool = True) -> None:
        selection = self.table.selectionModel()
        selection.clearSelection()
        first = None
        for row, entry in enumerate(self.model.rows):
            if entry.name in names and not entry.is_parent:
                selection.select(self.model.index(row, 0), selection.SelectionFlag.Select | selection.SelectionFlag.Rows)
                first = row if first is None else first
        row = first if first is not None else 0
        if self.model.rows:
            # Len kurzor – setCurrentIndex na tabuľke by výber zrušil a nechal označený jediný riadok.
            if scroll:
                selection.setCurrentIndex(self.model.index(row, 0), selection.SelectionFlag.NoUpdate)
                self.table.scrollTo(self.model.index(row, 0))

    def _restore_view(self, names: set[str], current: str | None, row: int, scroll: int) -> None:
        """Po tichom obnovení: to isté označenie, kurzor na tom istom súbore (ak zmizol, na tom istom riadku)
        a zoznam posunutý tam, kde bol."""
        self._select(names, scroll=False)
        rows = self.model.rows
        if rows:
            at = next((i for i, e in enumerate(rows) if e.name == current and not e.is_parent), min(max(row, 0), len(rows) - 1))
            selection = self.table.selectionModel()
            selection.setCurrentIndex(self.model.index(at, 0), selection.SelectionFlag.NoUpdate)
        bar = self.table.verticalScrollBar()
        bar.setValue(scroll)
        # Rozsah posuvníka sa po výmene riadkov dopočíta až v slučke udalostí.
        QTimer.singleShot(0, lambda: bar.setValue(scroll))

    def reload(self) -> None:
        self.pending_select = {e.name for e in self.selected_entries()}
        self.load()

    def go_up(self) -> None:
        if self.virtual is not None:
            self.navigate(self.path, remember=False)
            return
        parent = parent_of(self.path)
        if parent is None:
            return
        name = os.path.basename(self.path.rstrip("/")) if not self.remote else os.path.basename(split_remote(self.path)[1].rstrip("/"))
        self.navigate(parent, {name})

    def _history_move(self, target: str) -> None:
        leaving = os.path.basename((split_remote(self.path)[1] if self.remote else self.path).rstrip("/"))
        self.navigate(target, {leaving} if leaving else None, remember=False)

    def go_back(self) -> None:
        """Alt+← – predošlý priečinok v tejto karte."""
        tab = self.tabs[self.tab_index]
        if not tab["back"]:
            QApplication.beep()
            return
        tab["forward"].append(self.path)
        self._history_move(tab["back"].pop())

    def go_forward(self) -> None:
        """Alt+→ – späť dopredu po Alt+←."""
        tab = self.tabs[self.tab_index]
        if not tab["forward"]:
            QApplication.beep()
            return
        tab["back"].append(self.path)
        self._history_move(tab["forward"].pop())

    # Karty

    @staticmethod
    def tab_title(path: str) -> str:
        if is_remote(path):
            host, rest = split_remote(path)
            return host if rest.strip("/") in ("", ".", "~") else os.path.basename(rest.rstrip("/"))
        return os.path.basename(path.rstrip("/")) or "/"

    def refresh_tabs(self) -> None:
        bar = self.tab_bar
        bar.blockSignals(True)
        while bar.count() > len(self.tabs):
            bar.removeTab(bar.count() - 1)
        while bar.count() < len(self.tabs):
            bar.addTab("")
        for index, tab in enumerate(self.tabs):
            bar.setTabText(index, self.tab_title(tab["path"]))
            bar.setTabToolTip(index, plain(tab["path"]))
        bar.setCurrentIndex(self.tab_index)
        bar.blockSignals(False)
        # Jediná karta lištu nepotrebuje.
        bar.setVisible(len(self.tabs) > 1)

    def restore_tabs(self, paths: list[str], index: int) -> None:
        if not paths:
            return
        self.tabs = [{"path": p, "back": [], "forward": []} for p in paths]
        self.tab_index = min(max(0, index), len(paths) - 1)
        self.navigate(paths[self.tab_index], remember=False)

    def new_tab(self) -> None:
        """Ctrl+T – nová karta s tým istým priečinkom."""
        self.tabs.insert(self.tab_index + 1, {"path": self.path, "back": [], "forward": []})
        self.tab_index += 1
        self.refresh_tabs()
        self.pathChanged.emit()

    def close_tab(self, index: int | None = None) -> bool:
        """Ctrl+W – zavrie kartu. Vráti False, ak je v paneli jediná."""
        if len(self.tabs) <= 1:
            return False
        index = self.tab_index if index is None else index
        if not 0 <= index < len(self.tabs):
            return False
        del self.tabs[index]
        if index == self.tab_index:
            self.select_tab(min(index, len(self.tabs) - 1))
        else:
            if index < self.tab_index:
                self.tab_index -= 1
            self.refresh_tabs()
            self.pathChanged.emit()
        return True

    def cycle_tab(self, offset: int) -> None:
        if len(self.tabs) > 1:
            self.select_tab((self.tab_index + offset) % len(self.tabs))

    def select_tab(self, index: int) -> None:
        if not 0 <= index < len(self.tabs):
            return
        self.tab_index = index
        self.navigate(self.tabs[index]["path"], remember=False)
        self.table.setFocus()

    def _tab_clicked(self, index: int) -> None:
        if index != self.tab_index:
            self.select_tab(index)
        else:
            self.table.setFocus()

    def _path_entered(self) -> None:
        self.navigate(self.path_field.text().strip())
        self.table.setFocus()

    def choose_folder(self) -> None:
        start = self.path if self.plain else str(Path.home())
        chosen = QFileDialog.getExistingDirectory(self, T("Vybrať priečinok…"), start)
        if chosen:
            self.navigate(chosen)
            self.table.setFocus()

    # Filter

    def toggle_filter(self, show: bool | None = None) -> None:
        if show is None:
            show = not self.filter_field.isVisible()
        self.filter_field.setVisible(show)
        if show:
            self.filter_field.setFocus()
            self.filter_field.selectAll()
        else:
            self.filter_field.clear()
            self.table.setFocus()

    def _filter_changed(self, text: str) -> None:
        keep = {e.name for e in self.selected_entries()}
        self.model.set_filter(text)
        self._select(keep)
        self.update_footer()

    # Schránka

    def flash(self, text: str) -> None:
        """Krátka správa v pätičke panela."""
        self.footer.setText(text)
        self.flash_timer.start(3000)

    def copy_selection(self) -> None:
        chosen = {id(entry) for entry in self.selected_entries()}
        rows = [self.model.index(row, 0) for row, entry in enumerate(self.model.rows) if id(entry) in chosen]
        if not rows:
            entry = self.current_entry()
            if entry is None or entry.is_parent:
                QApplication.beep()
                return
            rows = [self.table.currentIndex()]
        QApplication.clipboard().setMimeData(self.model.mimeData(rows))
        self.flash(T("V schránke: %d – Ctrl+V vloží kópiu, Ctrl+Shift+V presunie") % len(rows))

    def paste(self, move: bool = False) -> None:
        if self.virtual is not None:
            self.flash(T("Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok"))
            return
        if self.archive:
            self.flash(T("Archív je len na čítanie – vložiť sa doň nedá"))
            return
        sources = dragged_paths(QApplication.clipboard().mimeData())
        if not sources:
            self.flash(T("V schránke nie sú žiadne súbory"))
            return
        self.transferRequested.emit(sources, self.path, move)

    def add_open_with(self, menu: QMenu, paths: list[str]) -> None:
        """„Otvoriť pomocou“: na Linuxe aplikácie pre typ súboru (predvolená navrchu) a „Iná aplikácia…“,
        na Windowse okno systému so zoznamom aplikácií."""
        if ON_WINDOWS:
            if len(paths) == 1:
                menu.addAction(T("Otvoriť pomocou…")).triggered.connect(lambda _=False: windows_open_as(paths[0]))
            return
        submenu = menu.addMenu(T("Otvoriť pomocou"))
        apps, default = open_with_apps(paths)
        for app in apps:
            title = T("%s (predvolená)") % app["title"] if app["id"] == default else app["title"]
            action = submenu.addAction(QIcon.fromTheme(app.get("Icon", "")), title)
            action.triggered.connect(lambda _=False, a=app: open_with(a, paths))
            if app["id"] == default and len(apps) > 1:
                submenu.addSeparator()
        if apps:
            submenu.addSeparator()
        submenu.addAction(T("Iná aplikácia…")).triggered.connect(lambda _=False: self.open_with_other(paths))

    def open_with_other(self, paths: list[str]) -> None:
        program, _ = QFileDialog.getOpenFileName(self, T("Vyberte aplikáciu, v ktorej sa majú súbory otvoriť"), "/usr/bin")
        if program:
            try:
                open_with(program, paths)
            except OSError as error:
                QMessageBox.warning(self, T("Nedá sa otvoriť: %s") % os.path.basename(program), str(error))

    # Veľkosť priečinkov

    sizesReady = Signal(int, dict, str)
    quickDone = Signal(str, list, str)

    def quick_convert(self, images: list[str]) -> None:
        # Fotky HEIC z telefónu: bez libheif ich Qt neotvorí – ponúknuť doinštalovanie.
        if any(is_heic(p) for p in images) and not heic_readable():
            if ON_WINDOWS:
                offer_windows_heic(self, lambda: self.quick_convert(images))
            else:
                offer_packages(self, ["libheif-examples"], T("otvorenie obrázkov HEIC"), lambda: self.quick_convert(images))
            return
        dialog = ConvertDialog(self, len(images))
        if dialog.exec() != QDialog.DialogCode.Accepted:
            return
        key, quality, side = dialog.options()
        if key == "heic" and not heic_writable():
            offer_packages(self, ["libheif-examples"], T("ukladanie do formátu HEIC"),
                           lambda: self.run_quick(lambda: convert_images(images, key, quality, side)))
            return
        self.run_quick(lambda: convert_images(images, key, quality, side))

    def quick_pdf(self, sources: list[str]) -> None:
        offices = [p for p in sources if is_office(p)]
        # Kancelársky balík mohol pribudnúť (Flatpak, Snap) – pred hláškou o chýbajúcom sa zistí znova.
        if offices and office_missing(offices):
            office_suites(refresh=True)
        missing = office_missing(offices)
        if missing:
            if ON_WINDOWS:
                self.warn(T("Na prevod dokumentov do PDF chýba kancelársky balík"), office_missing_text(missing))
            else:
                offer_packages(self, office_packages(missing), T("prevod dokumentov do PDF"),
                               lambda: (office_suites(refresh=True), self.quick_pdf(sources)), office_others_note())
            return
        # Viac súborov s dokumentom sa spája ako PDF – na to treba nástroj na spájanie.
        if offices and len(sources) > 1 and not pdf_merge_tool():
            offer_packages(self, ["poppler-utils"], T("spájanie súborov PDF"), lambda: self.quick_pdf(sources))
            return
        if any(is_pdf(p) for p in sources) and not pdf_merge_tool():
            offer_packages(self, ["poppler-utils"], T("spájanie súborov PDF"), lambda: self.quick_pdf(sources))
            return
        if any(is_heic(p) for p in sources) and not heic_readable():
            if ON_WINDOWS:
                offer_windows_heic(self, lambda: self.quick_pdf(sources))
            else:
                offer_packages(self, ["libheif-examples"], T("otvorenie obrázkov HEIC"), lambda: self.quick_pdf(sources))
            return
        self.run_quick(lambda: [make_pdf(sources)])

    def quick_pack(self, paths: list[str], kind: str) -> None:
        if kind == "7z" and not seven_zip_writer() and not ON_WINDOWS:
            offer_packages(self, ["7zip"], T("balenie do 7z"), lambda: self.quick_pack(paths, kind))
            return
        self.run_quick(lambda: [make_archive(paths, kind)])

    def quick_rotate(self, images: list[str], degrees: int) -> None:
        if any(is_heic(p) for p in images) and not (heic_readable() and heic_writable()):
            if ON_WINDOWS:
                QMessageBox.information(self, "Rsync Commander", T("Otočiť fotku HEIC sa na Windowse nedá – Windows vie HEIC len čítať. Previesť ju do JPEG sa dá."))
            else:
                offer_packages(self, ["libheif-examples"], T("úpravu obrázkov HEIC"), lambda: self.quick_rotate(images, degrees))
            return
        self.run_quick(lambda: rotate_images(images, degrees))

    def run_quick(self, work) -> None:
        """Rýchla akcia na pozadí; potom sa panel obnoví a označí nové (alebo zmenené) súbory."""
        # Jedna naraz: dve akcie nad tými istými súbormi (napr. dvakrát Otočiť) by si prekážali.
        if self.quick_running:
            self.flash(T("Pracujem…"))
            return
        self.quick_running = True
        folder = self.path
        self.footer.setText(T("Pracujem…"))

        def run() -> None:
            try:
                self.quickDone.emit(folder, work(), "")
            except Exception as error:  # noqa: BLE001 – chyba sa ukáže v okne
                self.quickDone.emit(folder, [], str(error))
        threading.Thread(target=run, daemon=True).start()

    quick_running = False

    def _quick_done(self, folder: str, made: list, error: str) -> None:
        self.quick_running = False
        if self.path == folder:
            self.pending_select = {os.path.basename(p) for p in made}
            self.load()
        if error:
            QMessageBox.warning(self, T("Rýchla akcia sa nepodarila"), error)

    def compute_sizes(self) -> None:
        """Spočíta veľkosť označených priečinkov; bez označenia všetkých v paneli."""
        if self.archive:
            self.flash(T("Veľkosť priečinkov v archíve appka nepočíta"))
            return
        selected = [e for e in self.selected_entries() if e.is_dir]
        targets = [e for e in (selected or [e for e in self.model.entries if e.is_dir]) if e.path not in self.model.sizing]
        if not targets:
            self.flash(T("Nie je tu žiadny priečinok na spočítanie"))
            return
        self.model.sizing.update(e.path for e in targets)
        self.model.sizes_changed()
        run, paths = self.size_run, [e.path for e in targets]
        if self.remote:
            host = split_remote(self.path)[0]
            by_remote = {split_remote(p)[1]: p for p in paths}
            command = "du -sk -- " + " ".join(MainWindow._remote_arg(r) for r in by_remote)

            def work() -> None:
                code, output = self.window_ref._ssh(host, command, want_output=True, timeout=3600)
                sizes, other = {}, []
                for line in output.split("\n"):   # nie splitlines(): U+2028 v názve súboru
                    kb, _, name = line.partition("\t")
                    name = name[2:] if name.startswith("./") else name
                    if kb.strip().isdigit() and name in by_remote:
                        sizes[by_remote[name]] = int(kb.strip()) * 1024
                    else:
                        other.append(line)
                self.sizesReady.emit(run, {p: sizes.get(p) for p in paths},
                                     "" if sizes else (other[0] if other else f"ssh {code}"))
            threading.Thread(target=work, daemon=True).start()
            return

        def walk() -> None:
            for path in paths:
                total = 0
                for folder, _dirs, files in os.walk(path, onerror=lambda _e: None):
                    if run != self.size_run:
                        return
                    for name in files:
                        try:
                            info = os.lstat(os.path.join(folder, name))
                        except OSError:
                            continue
                        if stat.S_ISREG(info.st_mode):
                            total += info.st_size
                self.sizesReady.emit(run, {path: total}, "")
        threading.Thread(target=walk, daemon=True).start()

    def _sizes_ready(self, run: int, sizes: dict, problem: str) -> None:
        if run != self.size_run:
            return
        keep = {e.name for e in self.selected_entries()}
        for path, size in sizes.items():
            self.model.sizing.discard(path)
            if size is not None:
                self.model.folder_sizes[path] = size
        self.model.sizes_changed()
        self._select(keep, scroll=False)
        self.update_footer()
        if problem:
            self.flash(T("Veľkosť sa nepodarilo zistiť: %s") % problem)

    # Ťahanie myšou

    def _dropped(self, sources: list[str], row: int, move: bool) -> None:
        if self.virtual is not None:
            self.window_ref.warn(T("Do zoznamu výsledkov sa kopírovať nedá"), T("V druhom paneli otvorte priečinok, kam sa má kopírovať."))
            return
        if self.archive:
            self.window_ref.warn(T("Archív je len na čítanie"), T("Z archívu sa dá len kopírovať von."))
            return
        destination = self.path
        # Cieľ pustenia: priečinok pod kurzorom, inak priečinok otvorený v paneli.
        if 0 <= row < len(self.model.rows):
            entry = self.model.rows[row]
            if entry.is_dir and not entry.is_parent and entry.path not in sources:
                destination = entry.path
        # Pustenie tam, kde položky už sú, nič neznamená.
        if all(parent_of(source.rstrip("/")) == destination for source in sources):
            return
        self.activated.emit()
        self.transferRequested.emit(sources, destination, move)

    def open_current(self) -> None:
        # Viac označených súborov: otvorí sa najviac 20 (v archíve 5), priečinky sa preskočia (ako na macOS).
        chosen = [e for e in self.selected_entries() if not e.is_parent]
        if len(chosen) > 1 and not self.remote:
            files = [e for e in chosen if not e.is_dir]
            if self.archive:
                self.window_ref.open_from_archive([e.path for e in files[:5]])
            else:
                for e in files[:20]:
                    open_external(e.path)
            return
        entry = self.current_entry()
        if entry is None:
            return
        if entry.is_parent:
            self.go_up()
        elif entry.is_dir:
            self.navigate(entry.path)
        elif self.plain and looks_like_archive(entry.name):
            self.navigate(entry.path)
        elif self.archive:
            self.window_ref.open_from_archive([entry.path])
        elif self.remote:
            self.command.emit("edit")
        else:
            open_external(entry.path)

    # Klávesnica

    def _key(self, event) -> None:
        key, mods = event.key(), event.modifiers()
        handled = True
        if key in (Qt.Key.Key_Return, Qt.Key.Key_Enter):
            self.open_current()
        elif key == Qt.Key.Key_Backspace:
            self.go_up()
        elif key == Qt.Key.Key_Tab:
            self.command.emit("switch")
        elif key == Qt.Key.Key_Space or (key == Qt.Key.Key_Y and mods == Qt.KeyboardModifier.ControlModifier):
            self.command.emit("preview")
        elif key == Qt.Key.Key_Insert:
            index = self.table.currentIndex()
            if index.isValid():
                self.table.selectionModel().select(index, self.table.selectionModel().SelectionFlag.Toggle
                                                   | self.table.selectionModel().SelectionFlag.Rows)
                below = self.model.index(min(index.row() + 1, self.model.rowCount() - 1), 0)
                self.table.selectionModel().setCurrentIndex(below, self.table.selectionModel().SelectionFlag.NoUpdate)
        elif key == Qt.Key.Key_Left and mods & Qt.KeyboardModifier.AltModifier:
            self.go_back()
        elif key == Qt.Key.Key_Right and mods & Qt.KeyboardModifier.AltModifier:
            self.go_forward()
        elif key == Qt.Key.Key_C and mods == Qt.KeyboardModifier.ControlModifier:
            self.copy_selection()
        elif key == Qt.Key.Key_V and mods == Qt.KeyboardModifier.ControlModifier:
            self.paste()
        elif key == Qt.Key.Key_V and mods == (Qt.KeyboardModifier.ControlModifier | Qt.KeyboardModifier.ShiftModifier):
            self.paste(move=True)
        else:
            handled = False
        event.setAccepted(not handled)

    # Pätička

    def update_footer(self) -> None:
        if self.loading:
            self.footer.setText(T("Načítavam…"))
            return
        if self.error:
            self.footer.setText(T("Priečinok sa nedá načítať: %s") % self.error)
            return
        count = len(self.model.entries)
        selected = self.selected_entries()
        hidden_by_filter = len(self.model.all_entries) - count
        if selected:
            text = T("označené %d z %d") % (len(selected), count)
            total = sum(self.model.shown_size(e) or 0 for e in selected)
            if total:
                text += f" ({human_size(total)})"
        elif hidden_by_filter:
            text = T("filter: %d z %d") % (count, len(self.model.all_entries))
        else:
            text = T("položiek: %d") % count
        parts = [text]
        if self.plain:
            try:
                parts.append(T("voľné %s") % human_size(shutil.disk_usage(self.path).free))
            except OSError:
                pass
        if self.archive:
            parts.append(T("archív – len na čítanie"))
        if self.virtual is not None:
            parts.append(T("výsledky – Backspace späť do priečinka"))
        self.footer.setText(" · ".join(parts))

    # Obľúbené

    def _fill_favorites(self) -> None:
        menu = self.favorites_menu
        menu.clear()
        folders, servers = Favorites.ordered()
        home = str(Path.home())
        if not any(i["path"] == home for i in folders):
            menu.addAction(themed("user-home"), T("Domov"), lambda: self.navigate(home))
        for item in folders:
            base = themed("user-home" if item["path"] == home else "folder")
            action = menu.addAction(favorite_icon(item, base), Favorites.title(item), lambda p=item["path"]: self.navigate(p))
            action.setToolTip(plain(item["path"]))
        if servers:
            menu.addSection(T("Servery"))
            for item in servers:
                action = menu.addAction(favorite_icon(item, themed("network-server")), Favorites.title(item),
                                        lambda p=item["path"]: self.navigate(p))
                action.setToolTip(plain(item["path"]))
        disks = []
        ejectable = []
        for volume in QStorageInfo.mountedVolumes():
            root = volume.rootPath()
            if ON_WINDOWS:
                # Disky podľa písmen, aj pripojené sieťové: „Názov (C:)“ ako v Prieskumníkovi.
                if volume.isValid() and volume.isReady():
                    letter = root[:2].upper()
                    disks.append((f"{volume.name() or T('Disk')} ({letter})", os.path.normpath(root)))
                continue
            if not volume.isValid() or not volume.isReady() or root == "/" or root.startswith(("/boot", "/snap", "/run/user", "/var/lib", "/sys", "/proc", "/dev")):
                continue
            if volume.fileSystemType() in (b"tmpfs", b"squashfs", b"overlay", b"devtmpfs", b"efivarfs"):
                continue
            disks.append((volume.displayName() or root, root))
            if root.startswith(("/media/", "/run/media/", "/mnt/")):
                ejectable.append((volume.displayName() or root, root))
        # Disky zo siete pripojené cez gio (SMB, AFP, NFS).
        gvfs = MainWindow.gvfs_folder()
        if gvfs.is_dir():
            network = [(name, str(gvfs / name)) for name in sorted(os.listdir(gvfs))]
            disks += network
            ejectable += network
        # Sieťové disky, ktoré appka pripojila a ktoré sa odpojili: znova len na klik, nikdy samy.
        again = NETWORK_MOUNTS.reconnectable() if NETWORK_MOUNTS is not None else []
        if disks or again:
            menu.addSection(T("Disky"))
            for title, root in disks:
                action = menu.addAction(themed("drive-harddisk"), title, lambda p=root: self.navigate(p))
                action.setToolTip(plain(root))
            for item in again:
                action = menu.addAction(themed("network-server"), T("Pripojiť znova: %s") % item["title"],
                                        lambda i=item: (self.window_ref.set_active(self), NETWORK_MOUNTS.reconnect(i, self.window_ref)))
                action.setToolTip(plain(item["root"]))
        # Vysunutie externých a sieťových diskov cez gio (ako na macOS); na Windowse a bez gio sa ponuka nezobrazí.
        if ejectable and not ON_WINDOWS and shutil.which("gio"):
            eject_menu = menu.addMenu(themed("media-eject"), T("Vysunúť"))
            for title, root in ejectable:
                eject_menu.addAction(title, lambda t=title, p=root: self.eject_volume(t, p)).setToolTip(plain(root))
        clouds = cloud_places()
        if clouds:
            menu.addSection(T("Cloudové úložiská"))
            for title, root in clouds:
                action = menu.addAction(themed("folder-cloud", themed("folder")), title, lambda p=root: self.navigate(p))
                action.setToolTip(plain(root))
        recents = Recents.items()
        if recents:
            menu.addSection(T("Naposledy použité ciele"))
            for recent in recents:
                icon = themed("network-server" if is_remote(recent) else "folder")
                action = menu.addAction(icon, recent, lambda p=recent: self.navigate(p))  # celá cesta ako na macOS
                action.setToolTip(plain(recent))
        menu.addSeparator()
        # Ako na macOS: priečinok s menom; keď už medzi obľúbenými je, namiesto pridania sa dá odobrať.
        current = self.tab_title(self.path)
        if self.path in {i["path"] for i in Favorites.load()}:
            menu.addAction(T("✓ „%s“ už je medzi obľúbenými") % current).setEnabled(False)
            menu.addAction(T("Odobrať „%s“ z obľúbených") % current, lambda: Favorites.remove([self.path]))
        else:
            add = menu.addAction(T("Pridať „%s“ do obľúbených") % current, lambda: Favorites.add(self.path))
            add.setEnabled(self.archive is None)
        # Export a import sú v okne Upraviť obľúbené (ako na macOS).
        menu.addAction(T("Upraviť obľúbené…"), lambda: FavoritesDialog(self).exec())

    def eject_volume(self, title: str, root: str) -> None:
        """Vysunie disk cez `gio mount -e`; panely, ktoré sú na ňom, sa najprv vrátia domov, inak by bol „používaný“."""
        home = str(Path.home())
        for pane in (self.window_ref.left, self.window_ref.right):
            if not pane.remote and not pane.archive and (pane.path == root or pane.path.startswith(root.rstrip("/") + "/")):
                pane.navigate(home)
        self.footer.setText(T("Vysúvam…"))
        QApplication.processEvents()
        try:
            done = subprocess.run(["gio", "mount", "-e", root], capture_output=True, text=True, timeout=60,
                                  encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL)
            failure = "" if done.returncode == 0 else (done.stderr or done.stdout).strip() or str(done.returncode)
        except (OSError, subprocess.TimeoutExpired) as error:
            failure = str(error)
        if failure:
            self.window_ref.warn(T("Disk sa nepodarilo vysunúť"),
                                 T("%s\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.") % failure)
        else:
            self.footer.setText(T("Vysunuté: %s") % title)
        self.reload()

    def _context_menu(self, position) -> None:
        """Pravý klik, rovnaké položky ako na macOS."""
        menu = QMenu(self)
        selection = self.table.selectionModel()
        index = self.table.indexAt(position)
        clicked = index.row() if index.isValid() else -1
        # Riadok „..“ sa správa ako prázdne miesto: menu sa týka otvoreného priečinka.
        if 0 <= clicked < len(self.model.rows) and self.model.rows[clicked].is_parent:
            clicked = -1
        # Ako v Dolphine: pravý klik mimo označenia označí položku pod kurzorom.
        if clicked >= 0 and not selection.isRowSelected(clicked, QModelIndex()):
            selection.select(self.model.index(clicked, 0), selection.SelectionFlag.ClearAndSelect | selection.SelectionFlag.Rows)
            selection.setCurrentIndex(self.model.index(clicked, 0), selection.SelectionFlag.NoUpdate)
        elif clicked < 0:
            selection.clearSelection()
        self.activated.emit()

        def entry(title: str, action=None, enabled: bool = True) -> None:
            item = menu.addAction(title)
            item.setEnabled(enabled and action is not None)
            if action is not None:
                item.triggered.connect(lambda _=False: action())

        favorites = {i["path"] for i in Favorites.load()}
        if clicked < 0:
            current = self.tab_title(self.path)
            if self.path in favorites:
                entry(T("✓ „%s“ už je medzi obľúbenými") % current)
                entry(T("Odobrať „%s“ z obľúbených") % current, lambda: Favorites.remove([self.path]))
            else:
                entry(T("Pridať „%s“ do obľúbených") % current, lambda: Favorites.add(self.path), enabled=self.archive is None)
            menu.addSeparator()
            entry(T("Nový priečinok"), lambda: self.command.emit("mkdir"), enabled=self.archive is None)
            menu.exec(self.table.viewport().mapToGlobal(position))
            return

        rows = self.selected_entries()
        single_folder = len(rows) == 1 and rows[0].is_dir
        entry(T("Otvoriť"), self.open_current, enabled=not self.remote or single_folder)
        openable = [e.path for e in rows if not e.is_dir][:20]
        if self.plain and openable:
            self.add_open_with(menu, openable)
        if self.archive:
            entry(T("Archív je len na čítanie – položky skopírujete von cez F5"))
            menu.exec(self.table.viewport().mapToGlobal(position))
            return
        entry(T("Náhľad"), lambda: self.command.emit("preview"), enabled=not self.remote)
        entry(T("Ukázať v správcovi súborov"), lambda: reveal_in_file_manager([e.path for e in rows]), enabled=not self.remote)
        entry(T("Spočítať veľkosť priečinka"), self.compute_sizes, enabled=any(e.is_dir for e in rows))
        entry(T("Čo zaberá miesto…"), lambda: self.command.emit("space_usage"))
        files = [e.path for e in rows if not e.is_dir]
        images = [p for p in files if is_image(p)]
        pdf_sources = [p for p in files if is_image(p) or is_pdf(p) or is_office(p)]
        if self.plain and rows:
            quick = menu.addMenu(T("Rýchle akcie"))
            every = [e.path for e in rows]
            for kind in PACK_FORMATS:
                title = "ZIP" if kind == "zip" else kind
                quick.addAction(T("Zbaliť do %s (%d)") % (title, len(every)) if len(every) > 1 else T("Zbaliť do %s") % title) \
                    .triggered.connect(lambda _=False, kind=kind: self.quick_pack(every, kind))
            if pdf_sources:
                quick.addSeparator()
        if self.plain and pdf_sources:
            if images:
                action = quick.addAction(T("Konvertovať obrázky (%d)…") % len(images) if len(images) > 1 else T("Konvertovať obrázok…"))
                action.triggered.connect(lambda _=False: self.quick_convert(images))
            note = office_menu_note(pdf_sources)
            action = quick.addAction((T("Vytvoriť PDF z označených súborov (%d)") % len(pdf_sources) if len(pdf_sources) > 1 else T("Vytvoriť PDF"))
                                     + (" " + note if note else ""))
            action.setEnabled(not note and not (len(pdf_sources) == 1 and is_pdf(pdf_sources[0])))
            action.triggered.connect(lambda _=False: self.quick_pdf(pdf_sources))
            ocr_sources = [p for p in files if is_image(p) or is_pdf(p)]
            if ocr_sources:
                missing = not ocr_tool()
                action = quick.addAction((T("Rozpoznať text (%d)") % len(ocr_sources) if len(ocr_sources) > 1 else T("Rozpoznať text"))
                                         + (" " + T("(treba tesseract)") if missing else ""))
                action.setEnabled(not missing)
                action.triggered.connect(lambda _=False: self.run_quick(lambda: recognize_text(ocr_sources)))
            if images:
                quick.addSeparator()
                quick.addAction(T("Otočiť doľava")).triggered.connect(lambda _=False: self.quick_rotate(images, -90))
                quick.addAction(T("Otočiť doprava")).triggered.connect(lambda _=False: self.quick_rotate(images, 90))
        if self.plain and 1 <= len(files) <= 2 and len(files) == len(rows):
            entry(T("Porovnať tieto dva súbory") if len(files) == 2 else T("Porovnať s druhým panelom"),
                  lambda: self.command.emit("diff_files"))
        list_file = len(rows) == 1 and not rows[0].is_dir and Checksum.is_list_file(rows[0].name)
        entry(T("Overiť kontrolné súčty…") if list_file else T("Kontrolné súčty…"), lambda: self.command.emit("checksums"),
              enabled=bool(rows) and (not self.remote or any(not e.is_dir for e in rows)))
        if AI.show_in_menu():
            ai = menu.addMenu("AI")
            file_count = len(files)
            for title, name, enabled in ((T("Spýtať sa AI na označené súbory (%d)…") % file_count if file_count > 1 else T("Spýtať sa AI…"),
                                          "ask_ai", self.plain and file_count > 0),
                                         (T("Otvoriť AI agenta v tomto priečinku"), "ai_agent", self.plain), ("-", "", True),
                                         (T("Nastavenia AI…"), "ai_settings", True)):
                if title == "-":
                    ai.addSeparator()
                    continue
                action = ai.addAction(title)
                action.setEnabled(enabled)
                action.triggered.connect(lambda _=False, name=name: self.command.emit(name))
        servers = [i for i in Favorites.ordered()[1] if split_remote(i["path"])[0]]
        if self.plain and rows and servers:
            send = menu.addMenu(T("Odoslať na server"))
            every_path = [e.path for e in rows]
            for item in servers:
                action = send.addAction(Favorites.title(item))
                action.setToolTip(plain(item["path"]))
                action.triggered.connect(lambda _=False, target=item["path"]: self.sendRequested.emit(every_path, target))
        menu.addSeparator()
        folders = [e.path for e in rows if e.is_dir]
        new = [p for p in folders if p not in favorites]
        existing = [p for p in folders if p in favorites]
        if not folders:
            entry(T("Do obľúbených sa dajú pridať len priečinky"))
        else:
            if not new:
                entry(T("✓ Už je medzi obľúbenými"))
            if new:
                entry(T("Pridať do obľúbených (%d)") % len(new) if len(new) > 1 else T("Pridať do obľúbených"),
                      lambda: [Favorites.add(p) for p in new])
            if existing:
                entry(T("Odobrať z obľúbených (%d)") % len(existing) if len(existing) > 1 else T("Odobrať z obľúbených"),
                      lambda: Favorites.remove(existing))
        menu.addSeparator()
        entry(T("Upraviť v editore"), lambda: self.command.emit("edit"), enabled=any(not e.is_dir for e in rows))
        entry(T("Premenovať"), lambda: self.command.emit("rename"), enabled=len(rows) == 1)
        entry(T("Zmeniť dátum a atribúty…"), lambda: self.command.emit("attributes"), enabled=self.plain and bool(rows))
        entry(T("Zmazať"), lambda: self.command.emit("delete"))
        menu.addSeparator()
        entry(T("Nový priečinok"), lambda: self.command.emit("mkdir"))
        menu.exec(self.table.viewport().mapToGlobal(position))


TERMINAL_EDITORS = {"vi", "vim", "nvim", "nano", "pico", "micro", "hx", "helix", "joe", "ne", "ed", "ex", "mcedit", "kak", "emacs-nox"}
# Čo by Windows po „otvoriť“ spustil, nie zobrazil.
WINDOWS_RUNNABLE = {"exe", "com", "bat", "cmd", "scr", "pif", "cpl", "msi", "msp", "msc", "lnk", "url", "hta", "js", "jse", "vbs", "vbe",
                    "wsf", "wsh", "ps1", "psm1", "reg", "jar", "appref-ms", "application", "gadget", "inf", "scf", "chm", "hlp",
                    "appx", "msix", "appinstaller", "library-ms", "search-ms", "settingcontent-ms", "website", "py", "pyw"}


def risky_to_open(path: str) -> bool:
    """Súbor, ktorý by predvolená aplikácia systému spustila: taký sa zo servera ani z archívu sám neotvára."""
    ext = os.path.splitext(path)[1][1:].lower()
    if ON_WINDOWS:
        return ext in WINDOWS_RUNNABLE
    if ext in ("desktop", "appimage", "run", "jar"):
        return True
    return QMimeDatabase().mimeTypeForFile(path).name() in ("application/x-desktop", "application/x-executable",
                                                             "application/x-sharedlib", "application/x-pie-executable",
                                                             "application/vnd.appimage")


def open_in_editor(paths: list[str]) -> str | None:
    """Textový editor pre „Upraviť“ (F4): zvolený editor, $VISUAL / $EDITOR (okrem editorov do terminálu), Kate a spol.
    Súbor sa nikdy nespúšťa: na Windowse je poslednou možnosťou Poznámkový blok, inde predvolená aplikácia len pre text.
    Vráti správu, keď sa niečo otvoriť nedalo."""
    chosen = editor_command(Prefs.text("editor", ""))
    if chosen:
        subprocess.Popen([*chosen, *paths], start_new_session=True)
        return None
    editor = os.environ.get("VISUAL") or os.environ.get("EDITOR")
    for candidate in ([editor] if editor else []) + ["kate", "kwrite", "gedit", "gnome-text-editor"]:
        try:
            words = shlex.split(candidate)
        except ValueError:
            continue
        name = os.path.basename(words[0]).lower() if words else ""
        if not words or name in TERMINAL_EDITORS or (name == "emacs" and ("-nw" in words or "--no-window-system" in words)):
            continue
        if shutil.which(words[0]):
            subprocess.Popen([*words, *paths], start_new_session=True)
            return None
    if ON_WINDOWS:
        notepad = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "notepad.exe")
        for path in paths:
            subprocess.Popen([notepad, path])
        return None
    refused = [os.path.basename(path) for path in paths if risky_to_open(path)]
    for path in paths:
        if not risky_to_open(path):
            open_external(path)
    return T("Nenašiel sa textový editor. Vyberte ho v Nastaveniach: %s") % ", ".join(refused[:5]) if refused else None


def windows_user_sid() -> str:
    """SID prihláseného používateľa (napr. S-1-5-21-…-1001); prázdny text, keď sa nedá zistiť."""
    try:
        import ctypes
        from ctypes import wintypes
        advapi, kernel = ctypes.WinDLL("advapi32", use_last_error=True), ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.GetCurrentProcess.restype = wintypes.HANDLE
        advapi.OpenProcessToken.argtypes = [wintypes.HANDLE, wintypes.DWORD, ctypes.POINTER(wintypes.HANDLE)]
        advapi.GetTokenInformation.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
        advapi.ConvertSidToStringSidW.argtypes = [ctypes.c_void_p, ctypes.POINTER(wintypes.LPWSTR)]
        kernel.LocalFree.argtypes = [ctypes.c_void_p]
        kernel.CloseHandle.argtypes = [wintypes.HANDLE]
        token = wintypes.HANDLE()
        if not advapi.OpenProcessToken(kernel.GetCurrentProcess(), 0x0008, ctypes.byref(token)):
            return ""
        try:
            size = wintypes.DWORD()
            advapi.GetTokenInformation(token, 1, None, 0, ctypes.byref(size))
            buffer = ctypes.create_string_buffer(size.value)
            if not advapi.GetTokenInformation(token, 1, buffer, size, ctypes.byref(size)):
                return ""
            sid = ctypes.cast(buffer, ctypes.POINTER(ctypes.c_void_p))[0]  # TOKEN_USER začína ukazovateľom na SID
            text = wintypes.LPWSTR()
            if not advapi.ConvertSidToStringSidW(sid, ctypes.byref(text)):
                return ""
            value = text.value or ""
            kernel.LocalFree(text)
            return value
        finally:
            kernel.CloseHandle(token)
    except (OSError, AttributeError, ValueError):
        return ""


def cloud_places() -> list[tuple[str, str]]:
    """Cloudové úložiská na Windowse (názov, priečinok): Proton Drive, OneDrive, Google Drive, Dropbox… –
    všetko, čo si vo Windowse zaregistrovalo synchronizovaný priečinok pre prihláseného používateľa
    (Explorer ich ukazuje v ľavom paneli). Na Linuxe sú cloudové účty zo systému medzi diskami (gio)."""
    if not ON_WINDOWS:
        return []
    import winreg
    found: list[tuple[str, str]] = []
    sid = windows_user_sid().lower()
    home = os.path.normcase(str(Path.home()))
    try:
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager") as roots:
            for index in range(winreg.QueryInfoKey(roots)[0]):
                name = winreg.EnumKey(roots, index)
                try:
                    with winreg.OpenKey(roots, name + r"\UserSyncRoots") as users:
                        for position in range(winreg.QueryInfoKey(users)[1]):
                            owner, folder, _kind = winreg.EnumValue(users, position)
                            mine = owner.lower() == sid if sid else os.path.normcase(str(folder)).startswith(home)
                            if mine and isinstance(folder, str) and os.path.isdir(folder):
                                # Kľúč má tvar „Poskytovateľ!SID!účet“.
                                parts = name.split("!")
                                found.append((parts[0], parts[2] if len(parts) > 2 else "", folder))
                except OSError:
                    continue
    except OSError:
        pass
    for variable in ("OneDriveConsumer", "OneDriveCommercial", "OneDrive"):
        folder = os.environ.get(variable, "")
        if folder and os.path.isdir(folder) and all(os.path.normcase(folder) != os.path.normcase(f) for _p, _a, f in found):
            found.append(("OneDrive", "", folder))
    pretty = {"ProtonDrive": "Proton Drive", "GoogleDrive": "Google Drive", "DriveFS": "Google Drive", "iCloudDrive": "iCloud Drive"}
    result, seen = [], set()
    for provider, account, folder in found:
        if os.path.normcase(folder) in seen:
            continue
        seen.add(os.path.normcase(folder))
        title = pretty.get(provider, provider)
        several = sum(1 for p, _a, _f in found if p == provider) > 1
        result.append((f"{title} – {account}" if several and account else title, folder))
    return result


def open_external(target: str) -> None:
    """Otvorí súbor, priečinok alebo adresu v predvolenej aplikácii systému, bez pýtania.
    Na Linuxe cez xdg-open (KDE: kde-open, GNOME: gio), nie cez QDesktopServices: Qt tam ide cez portál
    OpenURI, ktorý sa pri každom otvorení pýta, čím súbor otvoriť."""
    if not ON_WINDOWS and sys.platform != "darwin":
        for tool in (["xdg-open"], ["gio", "open"]):
            if shutil.which(tool[0]):
                try:
                    subprocess.Popen([*tool, target], start_new_session=True, stdin=subprocess.DEVNULL,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    return
                except OSError:
                    continue
    QDesktopServices.openUrl(QUrl(target) if re.match(r"^[a-z][a-z0-9+.-]*://", target) else QUrl.fromLocalFile(target))


def desktop_entry(name: str) -> dict | None:
    """Názov, ikona a cesta aplikácie z jej súboru .desktop (hľadá sa v XDG priečinkoch ako to robí systém)."""
    dirs = [os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")]
    dirs += (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    dirs += ["/var/lib/flatpak/exports/share", os.path.expanduser("~/.local/share/flatpak/exports/share"), "/var/lib/snapd/desktop"]
    for base in dirs:
        # „kde-org.kde.kate.desktop“ môže byť aj v podpriečinku „kde/org.kde.kate.desktop“
        for candidate in (os.path.join(base, "applications", name), os.path.join(base, "applications", *name.split("-", 1))):
            if os.path.isfile(candidate):
                values: dict = {"path": candidate}
                language = QLocale().name()  # napr. sk_SK
                try:
                    with open(candidate, encoding="utf-8", errors="replace") as handle:
                        section = ""
                        for line in handle:
                            line = line.strip()
                            if line.startswith("["):
                                section = line
                                continue
                            if section != "[Desktop Entry]" or "=" not in line:
                                continue
                            key, value = line.split("=", 1)
                            if key in ("Name", f"Name[{language.split('_')[0]}]", f"Name[{language}]", "Icon", "NoDisplay", "Hidden"):
                                values[key] = value
                except OSError:
                    return None
                values["title"] = values.get(f"Name[{language}]") or values.get(f"Name[{language.split('_')[0]}]") or values.get("Name") or name
                return values
    return None


def open_with_apps(paths: list[str]) -> tuple[list[dict], str]:
    """Aplikácie, ktoré vedia otvoriť všetky dané súbory (podľa typu MIME), a meno predvolenej (.desktop)."""
    if ON_WINDOWS or not shutil.which("gio"):
        return [], ""
    common: list[str] | None = None
    default = ""
    for path in paths:
        mime = QMimeDatabase().mimeTypeForFile(path).name()
        try:
            text = subprocess.run(["gio", "mime", mime], capture_output=True, text=True, timeout=5).stdout
        except (OSError, subprocess.TimeoutExpired):
            return [], ""
        names, collecting = [], False
        for line in text.splitlines():
            if line.startswith("Registered applications"):
                collecting = True
            elif not line.startswith("\t"):
                collecting = False
            elif collecting:
                names.append(line.strip())
        if not default:
            try:
                default = subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True, text=True,
                                         timeout=5).stdout.strip() if shutil.which("xdg-mime") else ""
            except (OSError, subprocess.TimeoutExpired):
                default = ""
            if not default:
                match = re.search(r"Default application for .*?: (\S+)", text)
                default = match.group(1) if match else ""
        common = names if common is None else [n for n in common if n in names]
    apps = []
    for name in ([default] if default and default in (common or []) else []) + [n for n in common or [] if n != default]:
        entry = desktop_entry(name)
        if entry and entry.get("Hidden") != "true" and not any(a["title"] == entry["title"] for a in apps):
            apps.append({**entry, "id": name})
    return apps[:25], default


def open_with(app: dict | str, paths: list[str]) -> None:
    """Otvorí súbory vybranou aplikáciou: .desktop cez gio launch, inak priamo spustiteľný súbor."""
    if isinstance(app, dict):
        subprocess.Popen(["gio", "launch", app["path"], *paths], start_new_session=True, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        subprocess.Popen([app, *paths], start_new_session=True, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, **NO_WINDOW)


def windows_open_as(path: str) -> None:
    """Okno Windowsu „Otvoriť pomocou“ so zoznamom aplikácií."""
    subprocess.Popen(["rundll32.exe", "shell32.dll,OpenAs_RunDLL", path])


def windows_recycle_bin_count() -> int:
    """Počet položiek v Koši Windowsu (všetky disky)."""
    try:
        import ctypes

        class SHQUERYRBINFO(ctypes.Structure):
            _pack_ = 1 if ctypes.sizeof(ctypes.c_void_p) == 4 else 8
            _fields_ = [("cbSize", ctypes.c_ulong), ("i64Size", ctypes.c_longlong), ("i64NumItems", ctypes.c_longlong)]

        info = SHQUERYRBINFO()
        info.cbSize = ctypes.sizeof(info)
        if ctypes.WinDLL("shell32").SHQueryRecycleBinW(None, ctypes.byref(info)) != 0:
            return 0
        return int(info.i64NumItems)
    except (OSError, AttributeError):
        return 0


def windows_empty_recycle_bin() -> bool:
    try:
        import ctypes
        # SHERB_NOCONFIRMATION | SHERB_NOPROGRESSUI | SHERB_NOSOUND
        return ctypes.WinDLL("shell32").SHEmptyRecycleBinW(None, None, 0x1 | 0x2 | 0x4) == 0
    except (OSError, AttributeError):
        return False


def reveal_in_file_manager(paths: list[str]) -> None:
    """Otvorí správcu súborov (Dolphin, Nautilus…) s označenými položkami; bez neho aspoň priečinok."""
    if not paths:
        return
    if ON_WINDOWS:
        # Prieskumník vie označiť jednu položku; pri viacerých otvorí ich priečinok.
        if len(paths) == 1:
            subprocess.Popen(["explorer", "/select,", os.path.normpath(paths[0])])  # noqa: S603, S607
        else:
            open_external(os.path.dirname(paths[0]))
        return
    urls = [QUrl.fromLocalFile(p).toString() for p in paths]
    try:
        done = subprocess.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.FileManager1",
                               "--object-path", "/org/freedesktop/FileManager1",
                               "--method", "org.freedesktop.FileManager1.ShowItems",
                               "[" + ",".join("'" + u.replace("'", "%27") + "'" for u in urls) + "]", ""],
                              capture_output=True, timeout=10, check=False)
        if done.returncode == 0:
            return
    except (OSError, subprocess.TimeoutExpired):
        pass
    open_external(os.path.dirname(paths[0]))


# MARK: - Obľúbené -----------------------------------------------------------------------------------

# MARK: - Značky obľúbených ---------------------------------------------------------------------------

# Farebná značka obľúbenej položky (1…7, to isté poradie a farby ako na macOS).
FAVORITE_COLORS = (("Červená", "#FF3B30"), ("Oranžová", "#FF9500"), ("Žltá", "#FFCC00"), ("Zelená", "#34C759"),
                   ("Modrá", "#007AFF"), ("Fialová", "#AF52DE"), ("Sivá", "#8E8E93"))
# Ponuka hotových ikon (10 v riadku); pre tieto znaky nesie appka vlastný obrázok (Microsoft Fluent Emoji 3D,
# licencia MIT, Resources/Emoji), ostatné znaky kreslí písmo systému. Zoznam sedí s FavoriteMark.icons v Models.swift.
FAVORITE_ICONS = ("⭐️", "❤️", "🏠", "🏢", "💼", "📁", "📂", "🗂", "🗄", "📦",
                  "📄", "📚", "🧾", "📊", "📅", "✉️", "📌", "🔖", "🏷", "🗑",
                  "📷", "🖼", "🎬", "🎵", "🎨", "🎮", "🎓", "🎁", "🛒", "💰",
                  "🖥", "💻", "📱", "🖨", "💾", "💿", "🌐", "☁️", "🔒", "🔑",
                  "🛠", "🧰", "⚙️", "🧪", "🚀", "⚡️", "🔥", "✈️", "🌳", "☕️")


def emoji_key(icon: str) -> str:
    """Názov súboru s obrázkom: kódy znaku bez voliča U+FE0F, napr. ⭐️ → "2b50"."""
    return "-".join(f"{ord(c):x}" for c in icon if ord(c) != 0xFE0F)


def first_character(text: str) -> str:
    """Z toho, čo používateľ napísal, ostane jeden znak (emoji môže byť zložené z viacerých kódov)."""
    text = text.strip()
    if not text:
        return ""
    end = 1
    while end < len(text):
        code = ord(text[end])
        if code in (0xFE0F, 0x20E3) or 0x1F3FB <= code <= 0x1F3FF or unicodedata.combining(text[end]):
            end += 1
        elif code == 0x200D and end + 1 < len(text):
            end += 2
        elif 0x1F1E6 <= code <= 0x1F1FF and end == 1 and 0x1F1E6 <= ord(text[0]) <= 0x1F1FF:
            end += 1
        else:
            break
    return text[:end]


_EMOJI_PIXMAPS: dict[str, QPixmap | None] = {}


def emoji_pixmap(icon: str, side: int) -> QPixmap:
    """Ikona v danej veľkosti: pribalený obrázok, inak znak nakreslený písmom systému."""
    key = emoji_key(icon)
    if key not in _EMOJI_PIXMAPS:
        found = next((folder / f"{key}.png" for folder in (HERE / "emoji", HERE.parent / "Resources" / "Emoji")
                      if (folder / f"{key}.png").is_file()), None) if key else None
        _EMOJI_PIXMAPS[key] = QPixmap(str(found)) if found else None
    bundled = _EMOJI_PIXMAPS[key]
    if bundled is not None and not bundled.isNull():
        return bundled.scaled(side, side, Qt.AspectRatioMode.KeepAspectRatio, Qt.TransformationMode.SmoothTransformation)
    pixmap = QPixmap(side, side)
    pixmap.fill(Qt.GlobalColor.transparent)
    painter = QPainter(pixmap)
    font = painter.font()
    font.setPixelSize(max(6, int(side * 0.8)))
    painter.setFont(font)
    painter.setPen(QApplication.palette().text().color())
    painter.drawText(pixmap.rect(), int(Qt.AlignmentFlag.AlignCenter), icon)
    painter.end()
    return pixmap


def color_dot(color: str, side: int = 16, diameter: int = 11) -> QIcon:
    """Farebný krúžok do ponuky farieb."""
    pixmap = QPixmap(side, side)
    pixmap.fill(Qt.GlobalColor.transparent)
    painter = QPainter(pixmap)
    painter.setRenderHint(QPainter.RenderHint.Antialiasing)
    painter.setPen(Qt.PenStyle.NoPen)
    painter.setBrush(QColor(color))
    painter.drawEllipse((side - diameter) / 2, (side - diameter) / 2, diameter, diameter)
    painter.end()
    return QIcon(pixmap)


def favorite_icon(item: dict, base: QIcon) -> QIcon:
    """Ikona obľúbenej položky: vlastné emoji alebo `base`, s farebnou značkou v pravom dolnom rohu."""
    icon = item.get("icon") if isinstance(item.get("icon"), str) else ""
    index = item.get("color") if isinstance(item.get("color"), int) else 0
    tag = FAVORITE_COLORS[index - 1][1] if 1 <= index <= len(FAVORITE_COLORS) else None
    if not icon and tag is None:
        return base
    side = 32
    pixmap = QPixmap(side, side)
    pixmap.fill(Qt.GlobalColor.transparent)
    painter = QPainter(pixmap)
    painter.setRenderHint(QPainter.RenderHint.Antialiasing)
    painter.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform)
    painter.drawPixmap(0, 0, emoji_pixmap(icon, side) if icon else base.pixmap(side, side).scaled(
        side, side, Qt.AspectRatioMode.KeepAspectRatio, Qt.TransformationMode.SmoothTransformation))
    if tag:
        # Značka s tenkým lemom, aby bola čitateľná na každej ikone.
        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(QApplication.palette().window().color())
        painter.drawEllipse(side - 16, side - 16, 16, 16)
        painter.setBrush(QColor(tag))
        painter.drawEllipse(side - 14, side - 14, 12, 12)
    painter.end()
    return QIcon(pixmap)


class Favorites:
    @staticmethod
    def settings() -> QSettings:
        return QSettings("rsync-commander", "rsync-commander")

    @staticmethod
    def defaults() -> list[dict]:
        """Domov, Plocha, Dokumenty a Stiahnuté (priečinky podľa nastavenia systému)."""
        places = [str(Path.home())] + [QStandardPaths.writableLocation(kind) for kind in (
            QStandardPaths.StandardLocation.DesktopLocation, QStandardPaths.StandardLocation.DocumentsLocation,
            QStandardPaths.StandardLocation.DownloadLocation)]
        unique = [p for index, p in enumerate(places) if p and os.path.isdir(p) and p not in places[:index]]
        return [{"path": p, "name": ""} for p in unique]

    @staticmethod
    def clean(item: dict) -> dict:
        """Položka len s tým, čo k nej patrí: cesta, názov a značky (farba 1…7, ikona jeden znak)."""
        result = {"path": item["path"], "name": item.get("name") if isinstance(item.get("name"), str) else ""}
        color, icon = item.get("color"), item.get("icon")
        if isinstance(color, int) and not isinstance(color, bool) and 1 <= color <= len(FAVORITE_COLORS):
            result["color"] = color
        if isinstance(icon, str) and first_character(icon) and len(icon) <= 16 and not any(ord(c) < 32 for c in icon):
            result["icon"] = first_character(icon)
        return result

    @staticmethod
    def special_names() -> dict[str, str]:
        locate = QStandardPaths.writableLocation
        names = {locate(QStandardPaths.StandardLocation.DesktopLocation): T("Plocha"),
                 locate(QStandardPaths.StandardLocation.DocumentsLocation): T("Dokumenty"),
                 locate(QStandardPaths.StandardLocation.DownloadLocation): T("Stiahnuté"), "/": T("Počítač (/)")}
        # Domov má prednosť – v user-dirs.dirs býva Dokumenty či Hudba nastavené rovno na domovský priečinok.
        names[str(Path.home())] = T("Domov")
        return names

    @staticmethod
    def title(item: dict) -> str:
        """Vlastný názov má prednosť a zobrazí sa sám; adresa či cesta je v bubline položky."""
        path = item["path"]
        if item.get("name"):
            return item["name"]
        special = Favorites.special_names().get(path)
        if special:
            return special
        if is_remote(path):
            return path
        name = os.path.basename(path.rstrip("/")) or path
        # Pri rovnakých názvoch pomôže vidieť aj nadradený priečinok.
        parent = os.path.basename(os.path.dirname(path.rstrip("/")))
        return f"{name}  —  {parent}" if parent else name

    @staticmethod
    def ordered() -> tuple[list[dict], list[dict]]:
        """Obľúbené rozdelené na priečinky a servery, v nastavenom poradí."""
        items = Favorites.load()
        folders = [i for i in items if not is_remote(i["path"])]
        servers = [i for i in items if is_remote(i["path"])]
        if Prefs.flag("favoritesAlphabetical"):
            folders.sort(key=lambda i: folded(Favorites.title(i)))
            servers.sort(key=lambda i: folded(Favorites.title(i)))
        return folders, servers

    SCRYPT = {"n": 1 << 17, "r": 8, "p": 1}
    WEAK_BITS = 60.0

    @staticmethod
    def scrypt(password: str, salt: bytes, n: int, r: int, p: int) -> bytes:
        return hashlib.scrypt(password.encode(), salt=salt, n=n, r=r, p=p, dklen=32,
                              maxmem=128 * r * (n + p + 2) + 64 * 1024 * 1024)

    @staticmethod
    def encrypt(payload: dict, password: str, version: int = 2) -> bytes:
        """Zašifruje export tak, aby ho prečítala appka na každom systéme: kľúč cez scrypt (N = 2^17, r = 8,
        p = 1; verzia 1 cez PBKDF2-HMAC-SHA256 len pre test starších súborov), obsah AES-256-GCM."""
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        salt, nonce = os.urandom(16), os.urandom(12)
        if version == 1:
            key = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 600_000, 32)
            kdf = {"kdf": "pbkdf2-hmac-sha256", "iterations": 600_000}
        else:
            key = Favorites.scrypt(password, salt, **Favorites.SCRYPT)
            kdf = {"kdf": "scrypt", **Favorites.SCRYPT}
        sealed = AESGCM(key).encrypt(nonce, json.dumps(payload, ensure_ascii=False).encode(), f"rscommander-favorites-v{version}".encode())
        envelope = {"format": "rscommander-favorites", "version": version, **kdf,
                    "salt": base64.b64encode(salt).decode(), "data": base64.b64encode(nonce + sealed).decode()}
        return json.dumps(envelope, indent=2, sort_keys=True).encode()

    @staticmethod
    def strength_bits(password: str) -> float:
        """Orientačná sila hesla v bitoch, rovnako ako FavoritesTransfer.strengthBits na Macu."""
        pool = 0
        if any("0" <= c <= "9" for c in password): pool += 10
        if any("a" <= c <= "z" for c in password): pool += 26
        if any("A" <= c <= "Z" for c in password): pool += 26
        if any(c.isascii() and not c.isalnum() for c in password): pool += 33
        if any(not c.isascii() for c in password): pool += 100
        if not pool:
            return 0.0
        length = sum(1 for i, c in enumerate(password) if i == 0 or c != password[i - 1])
        return length * math.log2(pool)

    @staticmethod
    def collect(include_passwords: bool) -> dict:
        items = []
        for item in Favorites.load():
            entry = {k: v for k, v in Favorites.clean(item).items() if v not in ("", None)}
            if is_remote(item["path"]):
                host = split_remote(item["path"])[0]
                if Servers.port(host):
                    entry["port"] = Servers.port(host)
                if Servers.key(host):
                    entry["key"] = Servers.key(host)
                password = Secrets.get(host) if include_passwords and Secrets.available() else None
                if password:
                    entry["password"] = password
            items.append(entry)
        return {"items": items}

    @staticmethod
    def export_file(parent: QWidget) -> None:
        dialog = QDialog(parent)
        dialog.setWindowTitle(T("Exportovať obľúbené"))
        info = QLabel(T("Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať."))
        info.setWordWrap(True)
        password, again = QLineEdit(), QLineEdit()
        for field, hint in ((password, "heslo alebo číselný kód"), (again, "to isté ešte raz")):
            field.setEchoMode(QLineEdit.EchoMode.Password)
            field.setPlaceholderText(T(hint))
        secrets = QCheckBox(T("Pribaliť aj heslá k serverom uložené v peňaženke systému"))
        secrets.setEnabled(Secrets.available())
        note = QLabel(T("Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo."))
        note.setWordWrap(True)
        note.setStyleSheet("color: palette(placeholder-text)")
        buttons = QDialogButtonBox()
        buttons.addButton(T("Exportovať"), QDialogButtonBox.ButtonRole.AcceptRole).setDefault(True)
        buttons.addButton(T("Zrušiť"), QDialogButtonBox.ButtonRole.RejectRole).setAutoDefault(False)
        buttons.accepted.connect(dialog.accept)
        buttons.rejected.connect(dialog.reject)
        layout = QVBoxLayout(dialog)
        for widget in (info, password, again, secrets, note, buttons):
            layout.addWidget(widget)
        dialog.resize(460, dialog.sizeHint().height())
        while True:
            if dialog.exec() != QDialog.DialogCode.Accepted:
                return
            minimum = 8 if secrets.isChecked() else 6
            if password.text() != again.text():
                QMessageBox.warning(dialog, T("Heslá sa nezhodujú"), T("Napíšte to isté heslo do oboch polí."))
            elif len(password.text()) < minimum:
                QMessageBox.warning(dialog, T("Heslo je príliš krátke"),
                                    (T("S heslami k serverom vnútri musí mať heslo aspoň %d znakov.") if secrets.isChecked()
                                     else T("Heslo alebo kód musí mať aspoň %d znakov.")) % minimum)
            elif Favorites.strength_bits(password.text()) < Favorites.WEAK_BITS:
                box = QMessageBox(QMessageBox.Icon.Warning, T("Heslo je slabé"),
                                  T("Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou."),
                                  parent=dialog)
                box.addButton(T("Zmeniť heslo"), QMessageBox.ButtonRole.RejectRole)
                anyway = box.addButton(T("Použiť aj tak"), QMessageBox.ButtonRole.AcceptRole)
                box.exec()
                if box.clickedButton() == anyway:
                    break
            else:
                break
        target, _ = QFileDialog.getSaveFileName(parent, T("Exportovať obľúbené"), str(Path.home() / "Rsync Commander.rscfav"),
                                                "Rsync Commander (*.rscfav)")
        if not target:
            return
        target = target if target.endswith(".rscfav") else target + ".rscfav"
        try:
            data = Favorites.encrypt(Favorites.collect(secrets.isChecked()), password.text())
            descriptor = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            if hasattr(os, "fchmod"):
                os.fchmod(descriptor, 0o600)  # aj keď súbor už bol a mal voľnejšie práva
            with os.fdopen(descriptor, "wb") as handle:
                handle.write(data)
        except (OSError, ImportError) as error:
            QMessageBox.warning(parent, T("Export sa nepodaril"), str(error))
            return
        QMessageBox.information(parent, "Rsync Commander", T("Obľúbené sú uložené v súbore %s") % target)

    @staticmethod
    def load() -> list[dict]:
        raw = Favorites.settings().value("favorites")
        if raw is None:
            return Favorites.defaults()
        try:
            items = json.loads(raw) if isinstance(raw, str) else []
        except json.JSONDecodeError:
            items = []
        return [i for i in items if isinstance(i, dict) and isinstance(i.get("path"), str)]

    @staticmethod
    def save(items: list[dict]) -> None:
        Favorites.settings().setValue("favorites", json.dumps(items, ensure_ascii=False))

    @staticmethod
    def add(path: str, name: str | None = None) -> bool:
        items = Favorites.load()
        if any(i["path"] == path for i in items):
            return False
        items.append({"path": path, "name": name or ""})
        Favorites.save(items)
        return True

    @staticmethod
    def remove(paths: list[str]) -> None:
        Favorites.save([i for i in Favorites.load() if i["path"] not in paths])

    @staticmethod
    def decrypt(data: bytes, password: str) -> dict:
        """Dešifruje export z ktoréhokoľvek systému (PBKDF2-HMAC-SHA256 + AES-256-GCM, pozri FavoritesTransfer.swift)."""
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        envelope = json.loads(data)
        version = envelope.get("version")
        if envelope.get("format") != "rscommander-favorites" or version not in (1, 2):
            raise ValueError("format")
        salt = base64.b64decode(envelope["salt"])
        combined = base64.b64decode(envelope["data"])
        if not 8 <= len(salt) <= 64:
            raise ValueError("salt")
        # Parametre zo súboru len v rozumných medziach (čas, pamäť najviac 1 GB).
        if version == 1:
            iterations = int(envelope["iterations"])
            if not 100_000 <= iterations <= 5_000_000 or envelope.get("kdf") != "pbkdf2-hmac-sha256":
                raise ValueError("kdf")
            key = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, iterations, 32)
        else:
            n, r, p = int(envelope["n"]), int(envelope["r"]), int(envelope["p"])
            if (envelope.get("kdf") != "scrypt" or not (1 << 14) <= n <= (1 << 20) or n & (n - 1)
                    or not 1 <= r <= 16 or not 1 <= p <= 4 or 128 * n * r > 1 << 30):
                raise ValueError("kdf")
            key = Favorites.scrypt(password, salt, n, r, p)
        # CryptoKit: nonce (12 B) + šifrový text + tag (16 B).
        plain = AESGCM(key).decrypt(combined[:12], combined[12:], f"rscommander-favorites-v{version}".encode())
        return json.loads(plain)

    @staticmethod
    def import_file(parent: QWidget) -> None:
        path, _ = QFileDialog.getOpenFileName(parent, T("Importovať obľúbené"), str(Path.home()),
                                              "Rsync Commander (*.rscfav);;*")
        if not path:
            return
        password, ok = QInputDialog.getText(parent, "Rsync Commander", T("Heslo k súboru:"), QLineEdit.EchoMode.Password)
        if not ok:
            return
        try:
            with open(path, "rb") as handle:
                payload = Favorites.decrypt(handle.read(8 * 1024 * 1024 + 1), password)
        except Exception:  # noqa: BLE001 – zlé heslo, poškodený či cudzí súbor
            QMessageBox.warning(parent, "Rsync Commander", T("Nesprávne heslo alebo poškodený súbor."))
            return
        if not isinstance(payload, dict) or not isinstance(payload.get("items", []), list):
            QMessageBox.warning(parent, "Rsync Commander", T("Nesprávne heslo alebo poškodený súbor."))
            return
        listed = [i for i in payload.get("items", [])[:2000] if isinstance(i, dict) and isinstance(i.get("path"), str) and i["path"]]
        secrets = sum(1 for i in listed if isinstance(i.get("password"), str) and i["password"])
        confirm = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Importovať obľúbené?"), parent=parent)
        confirm.setInformativeText(T("Položiek v súbore: %d. Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.") % len(listed))
        keep = QCheckBox(T("Uložiť do peňaženky aj heslá k serverom zo súboru (%d)") % secrets)
        keep.setChecked(False)
        if secrets and Secrets.available():
            confirm.setCheckBox(keep)
        do_import = confirm.addButton(T("Importovať"), QMessageBox.ButtonRole.AcceptRole)
        confirm.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
        confirm.setDefaultButton(do_import)
        confirm.exec()
        if confirm.clickedButton() is not do_import:
            return
        save_passwords = secrets > 0 and keep.isChecked()
        added = existing = skipped = passwords = 0
        home = str(Path.home())
        for item in payload.get("items", [])[:2000]:
            raw = item.get("path") if isinstance(item, dict) else None
            if not isinstance(raw, str) or not raw or any(ord(c) < 32 for c in raw):
                skipped += 1
                continue
            # Sieťová cesta Windowsu (\\\\server\\share) sa z cudzieho súboru nepridáva: už len overenie, či existuje,
            # by sa hlásilo cudziemu serveru. Cesta z Windowsu („C:\\…“) inde nie je server „C“.
            foreign = is_windows_local(raw) and not ON_WINDOWS and local_home_path(raw, home) == raw
            if raw.startswith(("\\\\", "//")) or foreign:
                skipped += 1
                continue
            windows_path = is_windows_local(raw) and not ON_WINDOWS
            if is_remote(raw) and not windows_path:
                if not valid_host(split_remote(raw)[0]):
                    skipped += 1
                    continue
                path_here = raw
            else:
                # Priečinok v domovskom priečinku na inom počítači (macOS, Linux, Windows) sa preloží na ten tu.
                path_here = local_home_path(raw, home)
                # Len absolútna cesta (ako na macOS): relatívna by v rscc a MCP znamenala iný priečinok.
                if not os.path.isabs(path_here) or not os.path.isdir(path_here):
                    skipped += 1
                    continue
                path_here = os.path.abspath(path_here)
            name = item.get("name") if isinstance(item.get("name"), str) else ""
            if is_remote(raw) and not windows_path:
                # Port a kľúč patria k serveru; čo už je nastavené tu, sa neprepíše.
                port, key = item.get("port"), item.get("key")
                if isinstance(key, str) and key.startswith(("\\\\", "//")):
                    key = None
                if isinstance(key, str):
                    # Kľúč z iného počítača (…/.ssh/…) platí len vtedy, ak je ten istý súbor aj tu.
                    key = local_home_path(key, home)
                    key = key if os.path.isfile(os.path.expanduser(key)) else None
                Servers.remember(split_remote(raw)[0], port if isinstance(port, int) else None,
                                 key if isinstance(key, str) else None, overwrite=False)
                # Heslo zo súboru ide do peňaženky systému; čo tam už je, sa neprepíše.
                secret, host = item.get("password"), split_remote(raw)[0]
                if save_passwords and isinstance(secret, str) and secret and Secrets.available() and not Secrets.exists(host):
                    passwords += 1 if Secrets.set(host, secret) else 0
            if Favorites.add(path_here, name[:200]):
                added += 1
                # Farba a ikona zo súboru idú s položkou.
                marked = Favorites.clean({"path": path_here, "name": name[:200], "color": item.get("color"), "icon": item.get("icon")})
                Favorites.save([marked if i["path"] == path_here else i for i in Favorites.load()])
            else:
                existing += 1
        text = T("Pridané: %d, už ste mali: %d, preskočené: %d") % (added, existing, skipped)
        if passwords:
            text += "\n\n" + T("Heslá uložené do peňaženky: %d") % passwords
        elif not Secrets.available() and any(isinstance(i, dict) and i.get("password") for i in payload.get("items", [])):
            text += "\n\n" + T("Heslá k serverom zo súboru sa neuložili – chýba secret-tool. ssh sa na ne opýta.")
        QMessageBox.information(parent, "Rsync Commander", text)


class IconPalette(QWidget):
    """Paleta hotových ikon obľúbenej položky. Kliknutie zapíše znak do poľa vedľa; pole ostáva zdrojom pravdy,
    takže doň možno napísať aj znak, ktorý v palete nie je."""
    COLUMNS = 10

    def __init__(self, field: QLineEdit) -> None:
        super().__init__()
        self.field = field
        self.buttons: list[QToolButton] = []
        grid = QGridLayout(self)
        grid.setContentsMargins(0, 0, 0, 0)
        grid.setSpacing(0)
        for index, icon in enumerate(FAVORITE_ICONS):
            button = QToolButton()
            button.setIcon(QIcon(emoji_pixmap(icon, 44)))
            button.setIconSize(QSize(22, 22))
            button.setFixedSize(28, 28)
            button.setAutoRaise(True)
            button.setCheckable(True)
            button.setAccessibleName(icon)
            button.setFocusPolicy(Qt.FocusPolicy.NoFocus)
            button.clicked.connect(lambda _=False, i=icon: self.field.setText(i))
            grid.addWidget(button, index // self.COLUMNS, index % self.COLUMNS)
            self.buttons.append(button)
        self.clear = QPushButton(T("Pôvodná ikona"))
        self.clear.setAutoDefault(False)
        self.clear.clicked.connect(lambda: self.field.setText(""))
        field.textChanged.connect(lambda _text: self.refresh())
        self.refresh()

    def refresh(self) -> None:
        """Zvýrazní ikonu, ktorá je práve v poli."""
        current = emoji_key(first_character(self.field.text()))
        for button, icon in zip(self.buttons, FAVORITE_ICONS):
            button.setChecked(bool(current) and emoji_key(icon) == current)
        self.clear.setEnabled(bool(current))


class FavoriteEditDialog(QDialog):
    """Formulár na úpravu jednej obľúbenej položky: názov, miesto, pri serveri aj port a kľúč, farba a ikona."""

    def __init__(self, parent: QWidget, item: dict) -> None:
        super().__init__(parent)
        self.item = dict(item)
        self.result_item: dict | None = None
        path = item["path"]
        self.ssh = is_remote(path)
        self.setWindowTitle(T("Upraviť obľúbenú položku"))
        note = QLabel(T("Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.")
                      if self.ssh else T("Mení sa len položka v obľúbených, nie priečinok na disku."))
        note.setWordWrap(True)
        self.name, self.server, self.user, self.port, self.key, self.folder = (QLineEdit() for _ in range(6))
        self.name.setText(item.get("name") or "")
        self.name.setPlaceholderText(T("Názov v obľúbených (nepovinné)") if self.ssh else Favorites.title({"path": path}))
        self.name.setMinimumWidth(320)
        form = QFormLayout()
        form.setLabelAlignment(Qt.AlignmentFlag.AlignRight | Qt.AlignmentFlag.AlignVCenter)
        form.addRow(T("Názov:"), self.name)

        def with_chooser(field: QLineEdit, action) -> QHBoxLayout:
            button = QPushButton(T("Vybrať…"))
            button.setAutoDefault(False)
            button.clicked.connect(action)
            row = QHBoxLayout()
            row.addWidget(field, 1)
            row.addWidget(button)
            return row
        if self.ssh:
            host, folder = split_remote(path)
            login, _, machine = host.rpartition("@")
            self.server.setText(machine)
            self.user.setText(login)
            self.port.setText(str(Servers.port(host) or ""))
            self.port.setPlaceholderText("22")
            self.port.setMaximumWidth(90)
            self.key.setText(Servers.key(host) or "")
            self.key.setPlaceholderText(T("nepovinné – napr. ~/.ssh/id_ed25519"))
            self.folder.setText(folder)
            self.folder.setPlaceholderText(T("/var/www  (prázdne = domovský priečinok)"))
            form.addRow(T("Server:"), self.server)
            form.addRow(T("Používateľ:"), self.user)
            form.addRow(T("Port:"), self.port)
            form.addRow(T("Kľúčový súbor:"), with_chooser(self.key, self._choose_key))
            form.addRow(T("Priečinok:"), self.folder)
        else:
            home = str(Path.home())
            self.folder.setText("~" + path[len(home):] if path == home or path.startswith(home + "/") else path)
            form.addRow(T("Priečinok:"), with_chooser(self.folder, self._choose_folder))

        # Značka: farba a voliteľne vlastná ikona (emoji).
        self.color = QComboBox()
        self.color.addItem(T("Bez farby"))
        for title, value in FAVORITE_COLORS:
            self.color.addItem(color_dot(value), T(title))
        chosen = item.get("color") if isinstance(item.get("color"), int) else 0
        self.color.setCurrentIndex(chosen if 1 <= chosen <= len(FAVORITE_COLORS) else 0)
        self.icon = QLineEdit(item.get("icon") or "")
        self.icon.setPlaceholderText(T("pôvodná"))
        self.icon.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.icon.setFixedWidth(70)
        self.icon.setToolTip(T("Kliknite na ikonu v palete alebo napíšte vlastný znak. Prázdne pole = pôvodná ikona."))
        self.palette_ = IconPalette(self.icon)
        icon_row = QHBoxLayout()
        icon_row.addWidget(self.icon)
        icon_row.addWidget(self.palette_.clear)
        icon_row.addStretch(1)
        icon_column = QVBoxLayout()
        icon_column.addWidget(self.palette_)
        icon_column.addLayout(icon_row)
        form.addRow(T("Farba:"), self.color)
        form.addRow(T("Ikona:"), icon_column)
        form.setAlignment(self.color, Qt.AlignmentFlag.AlignLeft)

        buttons = QDialogButtonBox()
        buttons.addButton(T("Uložiť"), QDialogButtonBox.ButtonRole.AcceptRole).setDefault(True)
        buttons.addButton(T("Zrušiť"), QDialogButtonBox.ButtonRole.RejectRole).setAutoDefault(False)
        buttons.accepted.connect(self.save)
        buttons.rejected.connect(self.reject)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(20, 18, 20, 18)
        layout.addWidget(note)
        layout.addLayout(form)
        layout.addWidget(buttons)
        self.name.setFocus()

    def _choose_key(self) -> None:
        ssh_dir = Path.home() / ".ssh"
        chosen, _ = QFileDialog.getOpenFileName(self, T("Vyberte súbor so súkromným kľúčom (nie .pub)"),
                                                str(ssh_dir if ssh_dir.is_dir() else Path.home()))
        if chosen:
            home = str(Path.home())
            self.key.setText("~" + chosen[len(home):] if chosen.startswith(home + "/") else chosen)

    def _choose_folder(self) -> None:
        start = os.path.expanduser(self.folder.text().strip()) or str(Path.home())
        chosen = QFileDialog.getExistingDirectory(self, T("Priečinok:").rstrip(":"), start)
        if chosen:
            self.folder.setText(chosen)

    def fail(self, title: str, text: str = "") -> None:
        QMessageBox.warning(self, title, text)

    def save(self) -> None:
        old = self.item["path"]
        if self.ssh:
            host, login = self.server.text().strip(), self.user.text().strip()
            if not login and "@" in host:
                login, _, host = host.partition("@")
            target = f"{login}@{host}" if login else host
            if not host or not valid_host(target) or "@" in login:
                self.fail(T("Neplatný server alebo používateľ"),
                          T("Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier."))
                return
            number = self.port.text().strip()
            if number and not (number.isdigit() and 1 <= int(number) <= 65535):
                self.fail(T("Neplatný port"), T("Port je číslo od 1 do 65535. Prázdne pole znamená 22."))
                return
            key = self.key.text().strip()
            if key:
                if not os.path.isfile(os.path.expanduser(key)) or not Servers.safe_key(key):
                    self.fail(T("Kľúčový súbor sa nenašiel"), key)
                    return
                if is_putty_key(os.path.expanduser(key)):
                    self.fail(T("Kľúč je vo formáte PuTTY (.ppk)"),
                              T("ssh tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nsudo apt install putty-tools\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor."))
                    return
            location = f"{target}:{self.folder.text().strip()}"
        else:
            entered = self.folder.text().strip()
            if not entered:
                self.fail(T("Chýba priečinok"), T("Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…"))
                return
            location = os.path.normpath(os.path.expanduser(entered))
            if not os.path.isdir(location):
                self.fail(T("Priečinok sa nenašiel"), location)
                return
        if location != old and any(i["path"] == location for i in Favorites.load()):
            self.fail(T("Taká položka už v obľúbených je"), location)
            return
        if self.ssh:
            Servers.remember(target, int(number) if number else None, key or None)
        self.result_item = Favorites.clean({"path": location, "name": self.name.text().strip()[:200],
                                            "color": self.color.currentIndex(), "icon": first_character(self.icon.text())})
        self.accept()


class FavoritesDialog(QDialog):
    """Okno na úpravu obľúbených: poradie (vlastné alebo abecedné), úprava položky, odobratie, export a import.
    Priečinky a servery sú dve samostatné skupiny a položka sa posúva len v rámci svojej."""

    def __init__(self, parent: QWidget) -> None:
        super().__init__(parent)
        self.setWindowTitle(T("Upraviť obľúbené"))
        self.resize(480, 460)
        self.custom = QPushButton(T("Vlastné poradie"))
        self.alphabetical = QPushButton(T("Podľa abecedy"))
        for index, button in enumerate((self.custom, self.alphabetical)):
            button.setCheckable(True)
            button.setAutoExclusive(True)
            button.setAutoDefault(False)
            button.setChecked(Prefs.flag("favoritesAlphabetical") == bool(index))
            button.clicked.connect(lambda _=False, on=bool(index): self.set_sort(on))
        sort = QHBoxLayout()
        sort.setSpacing(0)
        sort.addWidget(self.custom)
        sort.addWidget(self.alphabetical)
        sort.addStretch(1)
        self.list = QListWidget()
        self.list.setIconSize(QSize(18, 18))
        self.list.itemDoubleClicked.connect(lambda _: self.edit())
        self.list.currentRowChanged.connect(lambda _: self.update_buttons())
        self.up, self.down = QToolButton(), QToolButton()
        self.up.setArrowType(Qt.ArrowType.UpArrow)
        self.down.setArrowType(Qt.ArrowType.DownArrow)
        self.up.setToolTip(T("Posunúť vyššie"))
        self.down.setToolTip(T("Posunúť nižšie"))
        self.up.clicked.connect(lambda: self.move(-1))
        self.down.clicked.connect(lambda: self.move(1))
        self.edit_button = QPushButton(T("Upraviť…"))
        self.edit_button.setToolTip(T("Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč"))
        self.edit_button.clicked.connect(self.edit)
        self.remove_button = QPushButton(T("Odobrať"))
        self.remove_button.setToolTip(T("Odoberie položku z obľúbených"))
        self.remove_button.clicked.connect(self.remove)
        actions = QHBoxLayout()
        for widget in (self.up, self.down, self.edit_button, self.remove_button):
            actions.addWidget(widget)
        actions.addStretch(1)
        reset = QPushButton(T("Obnoviť predvolené…"))
        reset.clicked.connect(self.reset)
        export = QPushButton(T("Exportovať…"))
        export.setToolTip(T("Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom"))
        export.clicked.connect(lambda: Favorites.export_file(self))
        importing = QPushButton(T("Importovať…"))
        importing.setToolTip(T("Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)"))
        importing.clicked.connect(lambda: (Favorites.import_file(self), self.reload()))
        done = QPushButton(T("Hotovo"))
        done.clicked.connect(self.accept)
        bottom = QHBoxLayout()
        for widget in (reset, export, importing):
            bottom.addWidget(widget)
        bottom.addStretch(1)
        bottom.addWidget(done)
        for button in (self.edit_button, self.remove_button, reset, export, importing):
            button.setAutoDefault(False)
        done.setDefault(True)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addLayout(sort)
        layout.addWidget(self.list, 1)
        layout.addLayout(actions)
        layout.addSpacing(8)
        layout.addLayout(bottom)
        self.reload()

    def reload(self, select: str | None = None) -> None:
        folders, servers = Favorites.ordered()
        self.list.clear()
        for title, items, base in ((T("Priečinky"), folders, "folder"), (T("Servery"), servers, "network-server")):
            if not items:
                continue
            header = QListWidgetItem(title, self.list)
            header.setFlags(Qt.ItemFlag.NoItemFlags)
            font = header.font()
            font.setBold(True)
            header.setFont(font)
            for item in items:
                row = QListWidgetItem(favorite_icon(item, themed(base)), Favorites.title(item), self.list)
                row.setToolTip(plain(item["path"]))
                row.setData(Qt.ItemDataRole.UserRole, item["path"])
                if item["path"] == select:
                    self.list.setCurrentItem(row)
        self.update_buttons()

    def selected(self) -> str | None:
        item = self.list.currentItem()
        return item.data(Qt.ItemDataRole.UserRole) if item else None

    def group(self, path: str) -> list[str]:
        """Skupina (priečinky alebo servery), do ktorej položka patrí, v uloženom poradí."""
        return [i["path"] for i in Favorites.load() if is_remote(i["path"]) == is_remote(path)]

    def update_buttons(self) -> None:
        path = self.selected()
        members = self.group(path) if path and not Prefs.flag("favoritesAlphabetical") else []
        index = members.index(path) if path in members else -1
        self.up.setEnabled(index > 0)
        self.down.setEnabled(0 <= index < len(members) - 1)
        self.edit_button.setEnabled(path is not None)
        self.remove_button.setEnabled(path is not None)

    def set_sort(self, alphabetical: bool) -> None:
        Prefs.set("favoritesAlphabetical", alphabetical)
        self.reload(self.selected())

    def move(self, offset: int) -> None:
        path = self.selected()
        members = self.group(path) if path else []
        if path not in members or not 0 <= members.index(path) + offset < len(members):
            return
        neighbour = members[members.index(path) + offset]
        items = Favorites.load()
        a = next(i for i, item in enumerate(items) if item["path"] == path)
        b = next(i for i, item in enumerate(items) if item["path"] == neighbour)
        items[a], items[b] = items[b], items[a]
        Favorites.save(items)
        self.reload(path)

    def edit(self) -> None:
        path = self.selected()
        item = next((i for i in Favorites.load() if i["path"] == path), None)
        if item is None:
            return
        dialog = FavoriteEditDialog(self, item)
        self.edit_dialog = dialog
        if dialog.exec() == QDialog.DialogCode.Accepted and dialog.result_item:
            self.apply_edit(path, dialog.result_item)

    def apply_edit(self, old: str, new: dict) -> None:
        Favorites.save([new if i["path"] == old else i for i in Favorites.load()])
        self.reload(new["path"])

    def remove(self) -> None:
        path = self.selected()
        if path:
            Favorites.remove([path])
            self.reload()

    def reset(self) -> None:
        box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander", T("Obnoviť predvolené obľúbené?"), parent=self)
        box.setInformativeText(T("V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú."))
        go = box.addButton(T("Obnoviť predvolené"), QMessageBox.ButtonRole.DestructiveRole)
        box.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() is go:
            Favorites.settings().remove("favorites")
            self.reload()


# MARK: - Sieťové disky -------------------------------------------------------------------------------

# Súborové systémy zo siete v /proc/self/mountinfo (SMB, NFS, SSHFS, gvfs, AFP, WebDAV…).
# Rovnaký zoznam ako NetworkVolumes.networkTypes v jadre (Sources/RsyncCommander/NetworkVolumes.swift).
NETWORK_FSTYPES = {"cifs", "smb3", "smbfs", "nfs", "nfs4", "afpfs", "davfs", "webdav", "ncpfs", "ceph", "glusterfs",
                   "fuse.sshfs", "fuse.gvfsd-fuse", "fuse.afpfs", "fuse.davfs", "fuse.davfs2", "fuse.smbnetfs",
                   "fuse.curlftpfs", "fuse.rclone", "fuse.s3fs", "fuse.glusterfs", "9p"}


def is_network_fstype(fstype: str, source: str = "") -> bool:
    """Sieťový súborový systém: typ zo zoznamu, nfs*, alebo obyčajný „fuse“ s adresou http(s):// ako zdrojom (WebDAV cez FUSE)."""
    if fstype in NETWORK_FSTYPES or fstype.startswith("nfs"):
        return True
    return fstype == "fuse" and source.lower().startswith(("http://", "https://"))


# Priečinky v gvfs, ktoré sú zo siete (nie telefón cez MTP ani fotoaparát).
GVFS_NETWORK_PREFIXES = ("smb-share:", "smb-server:", "afp-volume:", "afp-server:", "nfs:", "sftp:", "ftp:", "ftps:",
                         "dav:", "davs:", "dav+sd:", "davs+sd:", "google-drive:", "onedrive:")
# Voľba v Nastaveniach: pri odchode panela zo sieťového disku ponúknuť jeho vysunutie (predvolene vypnutá).
OFFER_EJECT_KEY = "offerEjectNetworkDisk"


def unescape_mount(text: str) -> str:
    """Osmičkové zápisy \\NNN z tabuľky diskov (\\040 medzera, \\012 nový riadok, \\134 spätná lomka)."""
    return re.sub(r"\\([0-7]{3})", lambda m: chr(int(m.group(1), 8)), text)


def parse_mountinfo(text: str) -> list[tuple[str, str, str]]:
    """(prípojný bod, typ súborového systému, odkiaľ je pripojený) z textu /proc/self/mountinfo, v poradí tabuľky
    (pri viacerých záznamoch na tom istom mieste je viditeľný posledný)."""
    mounts = []
    for line in text.splitlines():
        left, separator, right = line.partition(" - ")
        fields, tail = left.split(), right.split()
        if not separator or len(fields) < 5 or not tail:
            continue
        mounts.append((unescape_mount(fields[4]), tail[0], unescape_mount(tail[1]) if len(tail) > 1 else ""))
    return mounts


def system_mounts() -> list[tuple[str, str, str]]:
    try:
        return parse_mountinfo(Path("/proc/self/mountinfo").read_text(encoding="utf-8", errors="surrogateescape"))
    except OSError:
        return []


def mount_source(mount: tuple) -> str:
    return mount[2] if len(mount) > 2 else ""


# Súborový systém nerozlišuje veľkosť písmen: Windows (aj macOS) áno, Linux nie.
NET_CASE_INSENSITIVE = sys.platform in ("win32", "darwin")


def same_point(a: str, b: str) -> bool:
    """Rovnaký prípojný bod (vo Windowse bez ohľadu na veľkosť písmen a smer lomiek)."""
    if NET_CASE_INSENSITIVE:
        return a.replace("/", "\\").lower().rstrip("\\") == b.replace("/", "\\").lower().rstrip("\\")
    return a == b


def normalized_host(host: str) -> str:
    """Názov servera bez rozdielu v tvare: malé písmená, bez „.local“ a „._smb._tcp.local“ (nas = NAS.local =
    NAS._smb._tcp.local). IP adresy ostávajú presné (prípony sa ich netýkajú)."""
    name = host.lower().rstrip(".")
    for suffix in ("._smb._tcp.local", "._afpovertcp._tcp.local", ".local"):
        if name.endswith(suffix) and len(name) > len(suffix):
            return name[:-len(suffix)]
    return name


def network_identity(source: str) -> str:
    """„server|zdieľanie“ z toho, odkiaľ je disk pripojený (//používateľ@server/zdieľanie, server:/export,
    používateľ@server:/cesta, \\\\server\\zdieľanie, smb://…): server malými písmenami a bez používateľa, zdieľanie
    vo Windowse malými. Prázdna, keď tvar nepoznáme (vtedy sa server neporovnáva)."""
    text = (source or "").strip()
    if text.startswith("\\\\"):
        text = text.replace("\\", "/")
    host = share = ""
    if text.startswith("//"):
        host, _, share = text[2:].partition("/")
    elif "://" in text:
        host, _, share = text.split("://", 1)[1].partition("/")
    elif text and not text.startswith("/") and ":" in text and "/" not in text.split(":", 1)[0]:
        host, _, share = text.partition(":")
    else:
        return ""
    host = host.rsplit("@", 1)[-1]
    if not host.startswith("[") and re.fullmatch(r".*:\d+", host):
        host = host.rsplit(":", 1)[0]
    share = urllib.parse.unquote(share).strip("/")
    if not host:
        return ""
    return normalized_host(host) + "|" + (share.lower() if NET_CASE_INSENSITIVE else share)


def gvfs_identity(name: str) -> str:
    """Server a zdieľanie z názvu priečinka v gvfs (smb-share:server=nas,share=data; sftp:host=nas,user=ja)."""
    values = dict(part.split("=", 1) for part in name.partition(":")[2].split(",") if "=" in part)
    host = normalized_host(urllib.parse.unquote(values.get("server") or values.get("host") or ""))
    share = urllib.parse.unquote(values.get("share") or "").strip("/")
    return f"{host}|{share.lower() if NET_CASE_INSENSITIVE else share}" if host else ""


def _wnet_get_connection(drive: str) -> str | None:
    """WNetGetConnectionW: vzdialený názov sieťového písmena („\\\\server\\zdieľanie“), "" keď písmeno nie je pripojené
    (ERROR_NOT_CONNECTED), None keď sa to zistiť nepodarilo (chyba API). Pýta sa len Windows na to, čo už pozná – na
    server sa nesiaha."""
    try:
        import ctypes
        size = ctypes.c_ulong(1024)
        buffer = ctypes.create_unicode_buffer(1024)
        code = ctypes.WinDLL("mpr").WNetGetConnectionW(drive, buffer, ctypes.byref(size))
        if code == 0:
            return buffer.value
        return "" if code == 2250 else None
    except (OSError, AttributeError, ValueError):
        return None


def _wnet_connections() -> list[tuple[str, str]] | None:
    """Existujúce pripojenia diskov (RESOURCE_CONNECTED): [(písmeno alebo "", „\\\\server\\zdieľanie“)]; None, keď sa
    zoznam zistiť nepodarilo (chyba API). Windows ich pozná sám, na server sa nesiaha."""
    found: list[tuple[str, str]] = []
    try:
        import ctypes
        from ctypes import wintypes

        class NETRESOURCE(ctypes.Structure):
            _fields_ = [("dwScope", wintypes.DWORD), ("dwType", wintypes.DWORD), ("dwDisplayType", wintypes.DWORD),
                        ("dwUsage", wintypes.DWORD), ("lpLocalName", wintypes.LPWSTR), ("lpRemoteName", wintypes.LPWSTR),
                        ("lpComment", wintypes.LPWSTR), ("lpProvider", wintypes.LPWSTR)]

        mpr = ctypes.WinDLL("mpr")
        handle = wintypes.HANDLE()
        # RESOURCE_CONNECTED = 1, RESOURCETYPE_DISK = 1
        opened = mpr.WNetOpenEnumW(1, 1, 0, None, ctypes.byref(handle))
        if opened == 1222:               # ERROR_NO_NETWORK: žiadna sieť, teda ani pripojenia
            return found
        if opened != 0:
            return None
        try:
            while True:
                count = wintypes.DWORD(0xFFFFFFFF)
                size = wintypes.DWORD(65536)
                buffer = ctypes.create_string_buffer(size.value)
                code = mpr.WNetEnumResourceW(handle, ctypes.byref(count), buffer, ctypes.byref(size))
                if code == 259:          # ERROR_NO_MORE_ITEMS
                    break
                if code != 0:
                    return None
                items = ctypes.cast(buffer, ctypes.POINTER(NETRESOURCE))
                for index in range(count.value):
                    found.append((items[index].lpLocalName or "", items[index].lpRemoteName or ""))
        finally:
            mpr.WNetCloseEnum(handle)
    except (OSError, AttributeError, ValueError):
        return None
    return found


def windows_connection(root: str, connections: list | None = None) -> str | None:
    """Windows: vzdialený názov (\\\\server\\zdieľanie), keď už existuje pripojenie na tento koreň (sieťové písmeno
    alebo zdieľanie UNC), "" keď pripojenie nie je, None keď sa to zistiť nepodarilo (chyba API – nerozhodnuté).
    Rozhoduje sa len podľa pripojení, ktoré Windows pozná – nikdy sa nesiaha na server
    (os.path.isdir na \\\\host\\zdieľanie by ho vyvolal). `connections`: [(písmeno, vzdialený názov)] pre testy."""
    if not root:
        return ""
    if not root.startswith("\\\\") and len(root) == 2 and root[1] == ":":
        if connections is None:
            return _wnet_get_connection(root)
        return next((remote for local, remote in connections if local.upper() == root.upper()), "")
    wanted = root.replace("/", "\\").rstrip("\\").lower()
    known = _wnet_connections() if connections is None else connections
    if known is None:
        return None
    for _local, remote in known:
        if remote.replace("/", "\\").rstrip("\\").lower() == wanted:
            return remote
    return ""


def windows_identity(root: str, connections: list | None = None) -> str:
    """Windows: server a zdieľanie z existujúceho pripojenia (písmeno aj UNC); bez pripojenia ""."""
    remote = windows_connection(root, connections)
    return network_identity(remote) if remote else ""


def path_under(path: str, root: str) -> bool:
    """Cesta je koreň sám alebo niečo v ňom (vo Windowse bez ohľadu na veľkosť písmen a smer lomiek)."""
    if not path or not root:
        return False
    if ON_WINDOWS or root.startswith("\\\\") or (len(root) == 2 and root[1] == ":"):
        path, root = path.replace("/", "\\").lower(), root.replace("/", "\\").lower().rstrip("\\")
        return path == root or path.startswith(root + "\\")
    if NET_CASE_INSENSITIVE:
        path, root = path.lower(), root.lower()
    root = root.rstrip("/") or "/"
    return path == root or path.startswith(root.rstrip("/") + "/")


def _drive_type(drive: str) -> int:
    """GetDriveTypeW: 4 = DRIVE_REMOTE (sieťové písmeno)."""
    try:
        import ctypes
        return int(ctypes.windll.kernel32.GetDriveTypeW(drive.rstrip("\\") + "\\"))
    except (OSError, AttributeError, ValueError):
        return 0


def windows_network_root(path: str, drive_type=None) -> str | None:
    """Windows: \\\\server\\zdieľanie z cesty UNC (aj \\\\?\\UNC\\…), alebo sieťové písmeno disku („Z:“)."""
    text = path.replace("/", "\\")
    if text.lower().startswith("\\\\?\\unc\\"):
        text = "\\\\" + text[8:]
    elif text.startswith(("\\\\?\\", "\\\\.\\")):
        text = text[4:]
    if text.startswith("\\\\"):
        parts = [p for p in text[2:].split("\\") if p]
        return "\\\\" + parts[0] + "\\" + parts[1] if len(parts) >= 2 else None
    drive = text[:2]
    if len(drive) == 2 and drive[1] == ":" and drive[0].isalpha() and (drive_type or _drive_type)(drive) == 4:
        return drive.upper()
    return None


def _network_root_of(path: str, mounts: list) -> str | None:
    """Koreň podľa reťazca cesty (bez rozbaľovania odkazov)."""
    gvfs = str(MainWindow.gvfs_folder())
    if path_under(path, gvfs) and path != gvfs:
        name = Path(os.path.relpath(path, gvfs)).parts[0]
        return os.path.join(gvfs, name) if name.startswith(GVFS_NETWORK_PREFIXES) else None
    # Najdlhší prípojný bod; pri rovnakom (pripojené cez seba) je viditeľný posledný záznam tabuľky.
    best = None
    for mount in mounts:
        if path_under(path, mount[0]) and (best is None or len(mount[0]) >= len(best[0])):
            best = mount
    if best is None or not is_network_fstype(best[1], mount_source(best)):
        return None
    if best[1] == "fuse.gvfsd-fuse":
        # gvfs na inom mieste než XDG_RUNTIME_DIR: koreň je priečinok zdieľania pod ním.
        rest = os.path.relpath(path, best[0])
        return os.path.join(best[0], Path(rest).parts[0]) if rest != "." else None
    return best[0]


def resolved_path(path: str) -> str:
    """Cesta bez odkazov; časť, ktorá neexistuje (cieľ prenosu, odkaz na zmiznutý disk), sa pripojí (ako Swift resolved)."""
    try:
        return os.path.realpath(path)
    except (OSError, ValueError):
        return path


def network_root(path: str, mounts: list | None = None) -> str | None:
    """Koreň sieťového disku, na ktorom leží lokálna cesta, inak None. Linux: prípojný bod z mountinfo (cifs, nfs,
    sshfs…), pri gvfs priečinok zdieľania; Windows: \\\\server\\zdieľanie alebo sieťové písmeno. Odkazy sa rozbaľujú
    (s prístupom na disk) až vtedy, keď cesta podľa reťazca leží na lokálnom disku."""
    if not isinstance(path, str) or not path or is_remote(path):
        return None
    if ON_WINDOWS:
        return windows_network_root(path)
    path = os.path.normpath(os.path.abspath(os.path.expanduser(path)))
    mounts = system_mounts() if mounts is None else mounts
    root = _network_root_of(path, mounts)
    if root is None:
        real = resolved_path(path)
        if real != path:
            root = _network_root_of(real, mounts)
    return root


def network_roots_for(paths: list, mounts: list | None = None) -> list[str]:
    mounts = (system_mounts() if not ON_WINDOWS else []) if mounts is None else mounts
    roots: list[str] = []
    for path in paths:
        root = network_root(path, mounts)
        if root and root not in roots:
            roots.append(root)
    return roots


def _on_network_or_auto(path: str, mounts: list) -> bool:
    """Leží cesta podľa reťazca na sieťovom disku (alebo na autofs, ktorého stat by disk pripojil)? Bez prístupu na disk."""
    if _network_root_of(path, mounts) is not None:
        return True
    return any(m[1] == "autofs" and path_under(path, m[0]) for m in mounts)


def link_resolved(path: str, mounts: list, hops: int = 0) -> str:
    """Cesta s rozbalenými odkazmi po jednom (lstat a readlink len na lokálnych častiach): zastaví sa, len čo časť cesty
    leží na sieťovom disku alebo autofs – na nedostupný server sa tak nikdy nesiahne (realpath by mohol visieť)."""
    # „..“ sa rieši až počas prechodu, keď je časť pred ním už bez odkazov (ako realpath); normpath by ho zložil skôr.
    expanded = os.path.expanduser(path)
    absolute = expanded if expanded.startswith("/") else os.getcwd() + "/" + expanded
    parts = [p for p in absolute.split("/") if p and p != "."]
    current = ""
    for index, part in enumerate(parts):
        if part == "..":
            current = os.path.dirname(current) if current else ""
            current = "" if current == "/" else current
            continue
        nxt = current + "/" + part
        rest = "/".join(parts[index + 1:])
        if _on_network_or_auto(nxt, mounts):
            # Ďalej sa na disk nesiaha; zvyšok sa len textovo vyčistí („..“), nech „/mnt/nas/../x“ nie je pod /mnt/nas.
            return posixpath.normpath(nxt + ("/" + rest if rest else ""))
        try:
            is_link = hops < 40 and stat.S_ISLNK(os.lstat(nxt).st_mode)
            target = os.readlink(nxt) if is_link else ""
        except OSError:
            is_link = False
        if is_link:
            base = target if target.startswith("/") else (current or "/") + "/" + target
            return link_resolved(base + ("/" + rest if rest else ""), mounts, hops + 1)
        current = nxt
    return current or "/"


def lies_under(path: str, root: str, mounts: list | None = None) -> bool:
    """Leží lokálna cesta pod koreňom (aj cez odkaz na zmiznutý disk, vo Windowse bez ohľadu na veľkosť písmen)?
    Najprv len podľa reťazcov; odkazy sa rozbaľujú (prístup na disk) až keď reťazec nerozhodol a cesta ani koreň neležia
    na sieti – zaseknutý server tak nezablokuje okno (volá sa z vlákna okna pri uspaní a zmene siete)."""
    if not isinstance(path, str) or not path or is_remote(path):
        return False
    if ON_WINDOWS:
        return path_under(path, root)
    plain = os.path.normpath(os.path.abspath(os.path.expanduser(path)))
    if path_under(plain, root):
        return True
    mounts = system_mounts() if mounts is None else mounts
    if _on_network_or_auto(plain, mounts):
        return False
    real = link_resolved(plain, mounts)
    if path_under(real, root):
        return True
    if any(same_point(m[0], root) for m in mounts) or _on_network_or_auto(root, mounts):
        return False
    real_root = link_resolved(root, mounts)
    return path_under(plain, real_root) or path_under(real, real_root)


def gvfs_lists(root: str, gvfs_mount: tuple) -> bool:
    """Je zdieľanie vo výpise priečinka gvfs? Len výpis priečinka gvfs (názov musí byť v ňom) – prístup na samotné
    zdieľanie by mohol gvfs pripojiť."""
    try:
        return os.path.basename(root) in os.listdir(gvfs_mount[0])
    except OSError:
        return False


def visible_mount(root: str, mounts: list) -> tuple | None:
    """Záznam tabuľky, ktorý je na mieste koreňa viditeľný (posledný), a pri gvfs záznam priečinka gvfs."""
    found = None
    for mount in mounts:
        if mount[0] == root:
            found = mount
        elif mount[1] == "fuse.gvfsd-fuse" and os.path.dirname(root) == mount[0] and found is None:
            found = mount
    return found


AUTOMOUNT_RETRY = 60.0     # najviac jeden pokus za túto dobu na koreň
AUTOMOUNT_WAIT = 3.0       # ako dlho sa čaká na stat (volá sa z vlákna okna)
_automount_tried: dict[str, tuple[float, threading.Thread]] = {}
_automount_lock = threading.Lock()
_automount_clock = time.monotonic


def _automount_touch(root: str) -> None:
    try:
        os.stat(root)
    except OSError:
        pass


def trigger_automount(root: str) -> bool:
    """Jeden stat koreňa spustí automount, ktorý si systém sám nastavil (autofs, systemd x-systemd.automount); čaká
    najviac 3 s. Pokus sa pre koreň opakuje najviac raz za 60 s a nový sa nezačne, kým predchádzajúci stat ešte visí
    (zaseknutý server). Vráti True, keď sa stat naozaj spustil."""
    now = _automount_clock()
    with _automount_lock:
        old = _automount_tried.get(root)
        if old is not None and (old[1].is_alive() or now - old[0] < AUTOMOUNT_RETRY):
            return False
        worker = threading.Thread(target=lambda: _automount_touch(root), daemon=True)
        _automount_tried[root] = (now, worker)
        worker.start()
    worker.join(AUTOMOUNT_WAIT)
    return True


def resolve_root(root: str, mounts: list | None = None, reread=None, trigger=None) -> tuple[bool | None, str]:
    """(je koreň pripojený sieťový disk, server a zdieľanie na jeho mieste). Linux: podľa mountinfo; pri gvfs musí byť
    zdieľanie vo výpise priečinka gvfs. Ak je na mieste koreňa autofs (automount), jeden stat koreňa ho spustí
    a tabuľka sa prečíta znova – až potom sa rozhodne (chýba / iný server). Windows: podľa existujúcich pripojení;
    keď ich Windows nevie vypísať, je výsledok (None, "") = nerozhodnuté."""
    if ON_WINDOWS:
        remote = windows_connection(root)
        if remote is None:
            return None, ""
        return bool(remote), network_identity(remote) if remote else ""
    own = mounts is None
    mounts = system_mounts() if own else mounts
    mount = visible_mount(root, mounts)
    if mount is not None and mount[1] == "autofs":
        (trigger or trigger_automount)(root)
        mounts = reread() if reread else (system_mounts() if own else mounts)
        mount = visible_mount(root, mounts)
    if mount is None or not is_network_fstype(mount[1], mount_source(mount)):
        return False, ""
    if mount[1] == "fuse.gvfsd-fuse":
        if mount[0] != root and not gvfs_lists(root, mount):
            return False, ""
        return True, gvfs_identity(os.path.basename(root))
    return True, network_identity(mount_source(mount))


def network_root_mounted(root: str, mounts: list | None = None, reread=None, trigger=None) -> bool:
    """Je koreň stále pripojený sieťový disk? Linux podľa mountinfo (pri gvfs výpis priečinka gvfs, automount sa
    spustí jedným stat), Windows podľa existujúcich pripojení (na server sa nesiaha)."""
    return resolve_root(root, mounts, reread, trigger)[0] is True


def current_identity(root: str, mounts: list | None = None, reread=None) -> str:
    """Server a zdieľanie, ktoré sú teraz pripojené na mieste koreňa (prázdne = nepripojené, neznáme alebo Windows
    to nevie zistiť). Keď je na mieste koreňa autofs a stat ho pripojí, tabuľka sa prečíta znova (`reread`, predvolene
    z systému), aby sa server uložil."""
    return resolve_root(root, mounts, reread or (system_mounts if not ON_WINDOWS else None))[1]


def merge_network_roots(paths: list, stored_roots: list | None = None, stored_sources: dict | None = None,
                        mounts: list | None = None, adopt: bool = False, reread=None) -> tuple[list, dict]:
    """Korene a servery sieťových diskov prenosu: nájdené teraz zlúčené so zapamätanými, ktoré ostávajú, kým pod nimi
    niektorá cesta leží (aj keď disk práve nie je pripojený, cez odkaz na zmiznutý disk, alebo s inou veľkosťou písmen).
    Už zapamätaný server sa neprepíše (okrem `adopt`: používateľ prenos uložil sám)."""
    mounts = (system_mounts() if not ON_WINDOWS else []) if mounts is None else mounts
    roots = network_roots_for(paths, mounts)
    for root in stored_roots or []:
        if isinstance(root, str) and root and not any(same_point(root, r) for r in roots) \
                and any(lies_under(p, root, mounts) for p in paths):
            roots.append(root)
    old = {k: v for k, v in (stored_sources or {}).items() if isinstance(k, str) and isinstance(v, str)}
    sources = {}
    for root in roots:
        now = current_identity(root, mounts, reread)
        before = next((v for k, v in old.items() if same_point(k, root)), "")
        value = now if (adopt and now) else (before or now)
        if value:
            sources[root] = value
    return roots, sources


def network_problem(roots: list, mounts: list | None = None, sources: dict | None = None, running: bool = False,
                    reread=None, trigger=None) -> str | None:
    """Text chyby, keď niektorý zapamätaný sieťový disk prenosu už nie je pripojený, alebo je na jeho mieste iný server
    (running: prenos už beží a zastavuje sa); inak None."""
    for root in roots or []:
        if not (isinstance(root, str) and root):
            continue
        mounted, identity = resolve_root(root, mounts, reread, trigger)
        if not mounted:      # aj nerozhodnuté (None): stráž zlyhá na bezpečnú stranu
            return (T("Sieťový disk %s medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.") if running
                    else T("Sieťový disk %s nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.")) % root
        wanted = next((v for k, v in (sources or {}).items() if isinstance(k, str) and same_point(k, root)), "")
        if wanted and identity != wanted:
            return (T("Na mieste sieťového disku %s je teraz pripojený iný server – prenos sa zastavil.") if running
                    else T("Na mieste sieťového disku %s je teraz pripojený iný server – prenos sa nespustil.")) % root
    return None


def network_roots_arguments(roots: list, sources: dict | None = None) -> list[str]:
    """Voľba jadra --network-roots: zapamätané korene a servery ako JSON {"koreň": "server|zdieľanie"}. Jadro ich overí
    samo pred štartom aj medzi fázami (pred spustením ďalšieho rsyncu) a zlúči s tým, čo nájde samo."""
    wanted = {r: next((v for k, v in (sources or {}).items() if isinstance(k, str) and same_point(k, r)), "")
              for r in roots or [] if isinstance(r, str) and r}
    return ["--network-roots", json.dumps(wanted, ensure_ascii=False)] if wanted else []


def network_guard(roots: list, mounts: list | None = None, sources: dict | None = None) -> str | None:
    """Text chyby pred štartom (nepripojený /mnt/nas je obyčajný prázdny priečinok na tomto počítači – prenos by
    zapisoval naň); inak None."""
    return network_problem(roots, mounts, sources)


def network_title(root: str) -> str:
    """Krátky názov sieťového disku: server/zdieľanie z názvu v gvfs, inak cesta."""
    name = os.path.basename(root.rstrip("/\\"))
    server, share = re.search(r"server=([^,]+)", name), re.search(r"share=([^,]+)", name)
    if server and share:
        return f"{urllib.parse.unquote(server.group(1))}/{urllib.parse.unquote(share.group(1))}"
    return root


def gvfs_claim(new: list, host: str, share: str = "") -> str | None:
    """Z nových priečinkov v gvfs ten, ktorý pripojila appka: server (server=/host= v názve) je ten, ku ktorému sa
    používateľ pripájal, a zdieľanie, ak je zadané; musí to byť práve jeden, inak sa nič nezaberie."""
    wanted_host = normalized_host(host)
    found = []
    new = [name for name in new if name.startswith(GVFS_NETWORK_PREFIXES)]
    for name in new:
        values = dict(part.split("=", 1) for part in name.partition(":")[2].split(",") if "=" in part)
        server = normalized_host(urllib.parse.unquote(values.get("server") or values.get("host") or ""))
        if server != wanted_host:
            continue
        if share and "share" in values and urllib.parse.unquote(values["share"]).lower() != share.lower():
            continue
        found.append(name)
    return found[0] if len(new) == 1 and len(found) == 1 else None


def claim_after_mount(output: str, new: list, host: str, share: str = "") -> str | None:
    """Disk, ktorý si appka zoberie po „gio mount“. Keď gio hlási „already mounted“, pripojil ho niekto iný – appka si ho
    nezoberie (a pri uspaní ho neodpojí)."""
    if "already mounted" in output:
        return None
    return gvfs_claim(new, host, share)


MOUNT_SCHEMES = ("smb", "afp", "nfs", "cifs", "ssh", "sftp", "dav", "davs", "webdav", "webdavs")


def valid_mount_args(args) -> bool:
    """Argumenty pripojenia (schéma, server, používateľ, port, priečinok): len sieťová schéma, rozumný názov servera
    (nie voľba príkazu ani adresa s heslom), bez riadiacich znakov."""
    if not isinstance(args, (tuple, list)) or len(args) != 5:
        return False
    scheme, host, user, port, folder = args
    if not (isinstance(scheme, str) and scheme in MOUNT_SCHEMES and isinstance(host, str)
            and re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._\-]*|\[[0-9A-Fa-f:.]+\]", host)):
        return False
    if not isinstance(user, str) or re.search(r"[\s@:/\\\x00-\x1f]", user) or user.startswith("-"):
        return False
    if port is not None and not (isinstance(port, int) and not isinstance(port, bool) and 0 < port < 65536):
        return False
    return isinstance(folder, str) and not re.search(r"[\x00-\x1f\x7f]", folder) and "://" not in folder


class NetworkMounts(QObject):
    """Sieťové disky, ktoré pripojila táto appka (nie iné programy). Pri uspaní a pri zmene siete ich odpojí – na cudzej
    sieti by sa systém pri ďalšom prístupe prihlásil k serveru s rovnakou adresou a poslal mu odtlačok hesla. Sama ich
    znova nepripojí; v ponuke Disky je „Pripojiť znova“."""

    def __init__(self, window: "MainWindow") -> None:
        super().__init__(window)
        self.window_ = window
        # root, title, args (scheme, host, user, port, folder), state ("mounted" / "unmounted"), pending
        self.items: list[dict] = []
        # Panely sa presúvajú domov kvôli odpojeniu – vtedy sa nepýta, či disk vysunúť.
        self.quiet = False
        self.delay_lock: subprocess.Popen | None = None
        self.net_state = None
        self.poll_timer: QTimer | None = None
        self._watch_sleep()
        self._watch_network()

    # Evidencia

    def remember(self, root: str, title: str, args: tuple) -> None:
        self.items = [i for i in self.items if i["root"] != root and i["args"] != args]
        self.items.append({"root": root, "title": title, "args": tuple(args), "state": "mounted", "pending": False})
        self._hold_delay()

    def mounted(self) -> list[dict]:
        return [i for i in self.items if i["state"] == "mounted"]

    def sync_gone(self, mounts: list | None = None) -> None:
        """Disk, ktorý appka pripojila a ktorý zmizol mimo appky (niekto ho odpojil, sieť spadla), sa označí za odpojený.
        Inak by sa neskorší disk na tom istom mieste (pripojený niekým iným, iný server) mohol omylom odpojiť.
        Windows: podľa existujúcich pripojení, na server sa nesiaha."""
        for item in self.items:
            if item["state"] != "mounted":
                continue
            mounted, identity = resolve_root(item["root"], mounts)
            if mounted is None:      # Windows nevie pripojenia vypísať: stav sa nemení
                continue
            host = normalized_host(item["args"][1]) if len(item["args"]) > 1 and isinstance(item["args"][1], str) else ""
            # Iný server na tom istom mieste: nie je to disk appky.
            if not mounted or (identity and host and identity.split("|", 1)[0] != host):
                item["state"], item["pending"] = "unmounted", False
        if not self.mounted():
            self._release_delay()

    def reconnectable(self, mounts: list | None = None) -> list[dict]:
        """Odpojené appkou alebo zmiznuté (už nie sú v mountinfo, resp. medzi pripojeniami Windows)."""
        self.sync_gone(mounts)
        return [item for item in self.items if item["state"] == "unmounted"]

    def reconnect(self, item: dict, window: "MainWindow") -> None:
        """Ručne, jedným klikom: to isté pripojenie ako prvýkrát (argumenty sa znova overia)."""
        if valid_mount_args(item.get("args")):
            window.mount_share(*item["args"])

    # Kto disk používa

    @staticmethod
    def windows() -> list:
        return [w for w in QApplication.topLevelWidgets() if isinstance(w, MainWindow)]

    def used_by_transfer(self, root: str) -> bool:
        mounts = [] if ON_WINDOWS else system_mounts()
        for window in self.windows():
            for job in window.transfers.active + window.transfers.queue:
                paths = [p for p in [job.destination, *job.sources] if not is_remote(p)]
                if any(same_point(root, r) for r in job.network_roots) or any(lies_under(p, root, mounts) for p in paths):
                    return True
        return False

    def used_by_pane(self, root: str, skip=None) -> bool:
        mounts = [] if ON_WINDOWS else system_mounts()
        for window in self.windows():
            for pane in (window.left, window.right):
                if pane is not skip and not pane.remote and lies_under(pane.path, root, mounts):
                    return True
        return False

    # Odpojenie

    @staticmethod
    def unmount_command(root: str) -> str:
        """Odpojí disk; vráti text chyby alebo ""."""
        if ON_WINDOWS:
            try:
                import ctypes
                code = ctypes.WinDLL("mpr").WNetCancelConnection2W(root, 0, False)
                return "" if code == 0 else ctypes.FormatError(code)
            except (OSError, AttributeError) as error:
                return str(error)
        try:
            done = subprocess.run(["gio", "mount", "-u", root], capture_output=True, text=True, timeout=10,
                                  encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL)
            return "" if done.returncode == 0 else (done.stderr or done.stdout).strip() or str(done.returncode)
        except (OSError, subprocess.TimeoutExpired) as error:
            return str(error)

    def unmount(self, root: str) -> str:
        """Panely na disku sa vrátia domov (inak by bol „používaný“), potom sa disk odpojí."""
        self.quiet = True
        try:
            for window in self.windows():
                for pane in (window.left, window.right):
                    if not pane.remote and path_under(pane.path, root):
                        pane.navigate(str(Path.home()))
        finally:
            self.quiet = False
        failure = self.unmount_command(root)
        for item in self.items:
            if item["root"] == root and not failure:
                item["state"], item["pending"] = "unmounted", False
        if not self.mounted():
            self._release_delay()
        return failure

    def release(self, reason: str) -> None:
        """Uspanie („sleep“) alebo zmena siete („network“): odpojí disky appky; ten, ktorý používa prenos, po jeho konci."""
        self.sync_gone()   # disk, ktorý medzitým zmizol, už nie je náš
        done, later = [], []
        for item in self.mounted():
            if self.used_by_transfer(item["root"]):
                item["pending"] = True
                later.append(item["title"])
            elif not self.unmount(item["root"]):
                done.append(item["title"])
        notes = []
        if done:
            notes.append((T("Počítač zaspáva – odpojené sieťové disky: %s") if reason == "sleep"
                          else T("Sieť sa zmenila – odpojené sieťové disky: %s")) % plain(", ".join(done)))
        if later:
            notes.append(T("%s sa odpojí, keď skončí prenos, ktorý ho používa.") % plain(", ".join(later)))
        if notes:
            for window in self.windows():
                window.status(" ".join(notes))

    def transfers_changed(self) -> None:
        """Po prenose: odložené odpojenie, keď už disk nič nepoužíva."""
        for item in self.mounted():
            if item["pending"] and not self.used_by_transfer(item["root"]) and not self.unmount(item["root"]):
                for window in self.windows():
                    window.status(T("Sieťový disk %s je odpojený.") % plain(item["title"]))

    # Uspanie

    def _watch_sleep(self) -> None:
        """Linux: signál PrepareForSleep od logind na systémovej zbernici (Windows: MainWindow.nativeEvent)."""
        if ON_WINDOWS:
            return
        try:
            from PySide6.QtDBus import QDBusConnection
            bus = QDBusConnection.systemBus()
            if bus.isConnected() and bus.connect("org.freedesktop.login1", "/org/freedesktop/login1",
                                                 "org.freedesktop.login1.Manager", "PrepareForSleep", self,
                                                 SLOT("prepare_for_sleep(bool)")):
                return
        except (ImportError, RuntimeError, TypeError):
            pass
        # Bez QtDBus (balíky PySide6 z distribúcie ho často nemajú): ten istý signál cez gdbus monitor (glib, ako gio).
        if not shutil.which("gdbus"):
            return
        self.sleep_monitor = QProcess(self)
        self.sleep_buffer = b""
        self.sleep_monitor.readyReadStandardOutput.connect(self._sleep_lines)
        self.sleep_monitor.start("gdbus", ["monitor", "--system", "--dest", "org.freedesktop.login1",
                                           "--object-path", "/org/freedesktop/login1"])
        atexit.register(self._kill_monitor)

    def _kill_monitor(self) -> None:
        """Pri ukončení: objekt Qt už nemusí existovať."""
        try:
            self.sleep_monitor.kill()
        except (RuntimeError, AttributeError):
            pass

    def _sleep_lines(self) -> None:
        # Riadok sa môže rozdeliť medzi dve čítania: spracujú sa len celé riadky, zvyšok počká.
        self.sleep_buffer += bytes(self.sleep_monitor.readAllStandardOutput())
        *lines, self.sleep_buffer = self.sleep_buffer.split(b"\n")
        self.sleep_buffer = self.sleep_buffer[-4096:]
        for raw in lines:
            line = raw.decode("utf-8", "replace")
            # /org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)
            if "login1.Manager.PrepareForSleep (" in line:
                self.prepare_for_sleep("(true" in line)

    @Slot(bool)
    def prepare_for_sleep(self, going: bool) -> None:
        if going:
            self.release("sleep")
            self._release_delay()
        else:
            self._hold_delay()

    def _hold_delay(self) -> None:
        """Kým má appka pripojený sieťový disk, logind pred uspaním chvíľu počká (zámok „delay“), aby ho stihla odpojiť."""
        if ON_WINDOWS or self.delay_lock is not None or not self.mounted() or not shutil.which("systemd-inhibit"):
            return
        try:
            self.delay_lock = subprocess.Popen(
                ["systemd-inhibit", "--what=sleep", "--who=Rsync Commander", "--mode=delay",
                 "--why=" + T("Odpojenie sieťových diskov pred uspaním"), "cat"],
                # Zámok drží, kým je otvorený vstup: keď appka zomrie, rúra sa zatvorí a „cat“ (aj zámok) skončí.
                stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if not getattr(self, "exit_hook", False):
                self.exit_hook = True
                atexit.register(self._exit_release)
        except OSError:
            self.delay_lock = None

    def _exit_release(self) -> None:
        try:
            self._release_delay()
        except RuntimeError:
            pass   # objekt Qt je už zničený

    def _release_delay(self) -> None:
        lock, self.delay_lock = self.delay_lock, None
        if lock is not None:
            try:
                if lock.stdin:
                    lock.stdin.close()
                lock.terminate()
                lock.wait(timeout=3)
            except subprocess.TimeoutExpired:
                lock.kill()
            except (OSError, RuntimeError):
                pass

    # Zmena siete

    def _watch_network(self) -> None:
        """QNetworkInformation (dostupnosť, druh pripojenia), ak sa načíta; inak každých 10 s adresy rozhraní."""
        try:
            from PySide6.QtNetwork import QNetworkInformation
            loaded = (QNetworkInformation.loadDefaultBackend() if hasattr(QNetworkInformation, "loadDefaultBackend")
                      else QNetworkInformation.load(QNetworkInformation.Feature.Reachability))
            info = QNetworkInformation.instance() if loaded else None
        except (ImportError, RuntimeError, AttributeError):
            info = None
        if info is not None:
            self.net_state = (info.reachability(), info.transportMedium())
            info.reachabilityChanged.connect(lambda *_: self._network_info(info))
            info.transportMediumChanged.connect(lambda *_: self._network_info(info))
            return
        self.net_state = self.interfaces()
        self.poll_timer = QTimer(self)
        self.poll_timer.setInterval(10000)
        self.poll_timer.timeout.connect(self._poll)
        self.poll_timer.start()

    def _network_info(self, info) -> None:
        state = (info.reachability(), info.transportMedium())
        old, self.net_state = self.net_state, state
        # Prvý známy stav (z „Unknown“) nie je zmena.
        if old is None or old == state or old[0] == type(old[0]).Unknown:
            return
        self.release("network")

    @staticmethod
    def interfaces() -> tuple:
        """Predvolená trasa, adresa, z ktorej ide spojenie von, a zapnuté rozhrania s adresami IPv4 (IPv6 sa pri
        súkromných adresách mení samo)."""
        found: list = [("route", NetworkMounts.default_route()), ("source", NetworkMounts.source_address())]
        try:
            from PySide6.QtNetwork import QAbstractSocket, QNetworkInterface
        except ImportError:
            return tuple(found)   # balíky z distribúcie často nemajú QtNetwork
        for interface in QNetworkInterface.allInterfaces():
            flags = interface.flags()
            if not flags & QNetworkInterface.InterfaceFlag.IsUp or flags & QNetworkInterface.InterfaceFlag.IsLoopBack:
                continue
            addresses = sorted(e.ip().toString() for e in interface.addressEntries()
                               if e.ip().protocol() == QAbstractSocket.NetworkLayerProtocol.IPv4Protocol)
            if addresses:
                found.append((interface.name(), tuple(addresses)))
        return tuple(found)

    @staticmethod
    def default_route() -> str:
        """Linux: rozhranie a brána predvolenej trasy z /proc/net/route (inde "")."""
        try:
            for line in Path("/proc/net/route").read_text().splitlines()[1:]:
                fields = line.split()
                if len(fields) > 2 and fields[1] == "00000000":
                    return f"{fields[0]} {fields[2]}"
        except OSError:
            pass
        return ""

    @staticmethod
    def source_address() -> str:
        """Adresa tohto počítača smerom von (UDP bez odoslania paketu); bez siete ""."""
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
                probe.connect(("192.0.2.1", 9))
                return probe.getsockname()[0]
        except OSError:
            return ""

    def _poll(self) -> None:
        self.sync_gone()
        state = self.interfaces()
        old, self.net_state = self.net_state, state
        if old is not None and old != state:
            self.release("network")


NETWORK_MOUNTS: NetworkMounts | None = None


# MARK: - Prenosy ------------------------------------------------------------------------------------

@dataclass(eq=False)
class Job:
    mode: str
    destination: str
    sources: list[str]
    flags: list[str]
    title: str
    # Stav v zozname prenosov: queued, running, paused, succeeded, failed, cancelled.
    state: str = "queued"
    text: str = ""
    percent: int | None = None
    log: str = ""
    # Bežiaci proces jadra a jeho rozčítaný výstup.
    process: QProcess | None = None
    buffer: bytes = b""
    result: dict | None = None
    cancelling: bool = False
    # Fáza z jadra (transfer, verify, delete, cleanup) a či overenie kontrolnými súčtami prešlo.
    phase: str = ""
    verified: bool = False
    # Fronta: na ktoré prenosy čaká (tie, čo bežali pri zadaní) a či bol spustený z fronty.
    waits_for: list = field(default_factory=list)
    from_queue: bool = False
    # Výstup rsyncu tohto prenosu (koniec), aby sa dal ukázať vo výpise aj po prepnutí z iného prenosu.
    raw: str = ""
    # Chybové riadky z stderr rsyncu, ako ich poslalo jadro (názvy súborov z výpisu sa k nim nedostanú); None = jadro ich neposlalo.
    error_lines: list | None = None
    # Korene sieťových diskov pod zdrojom alebo cieľom (pri vzniku prenosu); pred štartom sa overí, že sú pripojené.
    network_roots: list = field(default_factory=list)
    # Server a zdieľanie každého koreňa (korene bez zapamätaného servera sa overujú ako predtým).
    network_sources: dict = field(default_factory=dict)
    # Text, prečo sa prenos zastavil medzi fázami (sieťový disk zmizol alebo je na ňom iný server).
    guard_problem: str = ""

    @property
    def verifying(self) -> bool:
        """Beží overovanie: rsync pri ňom nehlási priebeh, okno ho preto zvýrazní, aby nevyzeralo ako zaseknuté."""
        return self.phase == "verify" and self.state in ("running", "paused")

    @property
    def limit(self) -> float:
        """Limit rýchlosti v MB/s (0 = bez limitu), tak ako ide jadru v prepínači --bw."""
        try:
            return float(self.flags[self.flags.index("--bw") + 1]) if "--bw" in self.flags[:-1] else 0.0
        except ValueError:
            return 0.0


class ShredTask:
    """Úloha „Prepísať a zmazať“ v zozname Prenosy. Stav drží len hlavné vlákno; vlákno s prepisovaním ho nemení."""

    def __init__(self, title: str, total: int) -> None:
        self.title = title
        self.total = total
        self.state = "running"   # running, succeeded, failed, cancelled
        self.done = 0
        self.current = ""
        self.errors: list[str] = []
        self.damaged: str | None = None
        self.cancel_requested = False
        self.thread: threading.Thread | None = None

    @property
    def active(self) -> bool:
        return self.state == "running"

    @property
    def percent(self) -> int:
        return int(min(self.done, self.total) * 100 / self.total) if self.total else 0

    def cancel(self) -> None:
        self.cancel_requested = True

    def status_text(self) -> str:
        if self.state == "running":
            text = T("Prepisujem a mažem…")
            if self.current:
                text += " " + os.path.basename(self.current) + f" – {human_size(self.done)} / {human_size(self.total)}"
            return text
        if self.state == "succeeded":
            return T("Prepísané a zmazané")
        text = T("zrušené") if self.state == "cancelled" else T("Niektoré položky sa nepodarilo prepísať a zmazať")
        if self.damaged:
            text += " – " + T("Súbor „%s“ je poškodený.") % os.path.basename(self.damaged)
        elif self.errors:
            text += ": " + self.errors[0]
        return text


class Transfers(QWidget):
    """Prenosy: jadro `--headless … --json` a jeho priebeh po riadkoch. Bežia naraz, alebo po jednom (fronta,
    podľa Nastavení). Všetky úlohy tohto behu (aj dokončené) ostávajú v zozname pre okno Prenosy."""

    finishedJob = Signal(object, dict)
    changed = Signal()

    def __init__(self) -> None:
        super().__init__()
        self.jobs: list[Job] = []
        self.shred_tasks: list[ShredTask] = []
        self.queue: list[Job] = []
        self.active: list[Job] = []
        # Prenos, ktorého priebeh ukazuje riadok pod panelmi a výstup výpis.
        self.shown: Job | None = None
        self.log_job: Job | None = None
        # Pri viacerých bežiacich prenosoch výber, ktorý ukázať (ako na macOS).
        self.picker = QComboBox()
        self.picker.setToolTip(T("Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom"))
        self.picker.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.picker.setSizeAdjustPolicy(QComboBox.SizeAdjustPolicy.AdjustToMinimumContentsLengthWithIcon)
        self.picker.setMinimumContentsLength(18)
        self.picker.hide()
        self.picker.activated.connect(self._picked)
        self._picker_jobs: list[Job] = []

        self.idle_text = T("Tab prepína panely · Enter otvorí · Backspace o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať")
        self.label = QLabel(self.idle_text)
        self.label.setStyleSheet("color: palette(placeholder-text)")
        self.label.setMinimumWidth(100)
        self.label.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        self.progress = QProgressBar()
        self.progress.setMaximumWidth(260)
        self.progress.setTextVisible(True)
        self.progress.hide()
        self.pause_button = QPushButton(T("Pozastaviť"))
        self.pause_button.clicked.connect(lambda: self.toggle_pause())
        self.cancel_button = QPushButton(T("Zrušiť prenos"))
        self.cancel_button.clicked.connect(lambda: self.cancel_clicked())
        self.window_button = QPushButton(T("Prenosy…"))
        self.window_button.setToolTip(T("Okno so zoznamom prenosov"))
        for button in (self.pause_button, self.cancel_button, self.window_button):
            button.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        # Trojuholník ako na macOS: otvorí a zavrie výpis rsyncu.
        self.log_toggle = QToolButton()
        self.log_toggle.setCheckable(True)
        self.log_toggle.setAutoRaise(True)
        self.log_toggle.setArrowType(Qt.ArrowType.RightArrow)
        self.log_toggle.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.log_toggle.toggled.connect(lambda on: self.log_toggle.setArrowType(
            Qt.ArrowType.DownArrow if on else Qt.ArrowType.RightArrow))
        self.log = QPlainTextEdit()
        self.log.setReadOnly(True)
        self.log.setMaximumBlockCount(5000)
        self.log.setFont(QApplication.font("QPlainTextEdit"))
        self.log_toggle.toggled.connect(self.log.setVisible)
        self.log.setMinimumHeight(60)
        row = QHBoxLayout()
        row.setContentsMargins(0, 0, 0, 0)
        row.addWidget(self.log_toggle)
        row.addWidget(self.picker)
        row.addWidget(self.label, 1)
        row.addWidget(self.progress)
        row.addWidget(self.pause_button)
        row.addWidget(self.cancel_button)
        # Budík: ukáže sa, len keď je niečo naplánované; klik ukáže naplánované prenosy (MainWindow ho napojí).
        self.schedule_button = QToolButton()
        self.schedule_button.setText("⏰")
        self.schedule_button.setPopupMode(QToolButton.ToolButtonPopupMode.InstantPopup)
        self.schedule_button.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.schedule_button.hide()
        row.addWidget(self.schedule_button)
        row.addWidget(self.window_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.addLayout(row)
        layout.addWidget(self.log, 1)
        layout.setAlignment(Qt.AlignmentFlag.AlignTop)
        self.update_buttons()

    @property
    def busy(self) -> bool:
        return bool(self.active)

    @property
    def shredding(self) -> bool:
        return any(t.active for t in self.shred_tasks)

    def add_shred(self, task: ShredTask) -> None:
        self.shred_tasks.append(task)
        self.changed.emit()

    def remove_shred(self, task: ShredTask) -> None:
        if not task.active and task in self.shred_tasks:
            self.shred_tasks.remove(task)
            self.changed.emit()

    @property
    def current(self) -> Job | None:
        if self.shown in self.active:
            return self.shown
        return self.active[0] if self.active else None

    def update_buttons(self) -> None:
        job = self.current
        self.pause_button.setVisible(self.busy)
        self.cancel_button.setVisible(self.busy)
        # Pri viacerých prenosoch tlačidlo otvára zoznam – šípka napovie, že sa vyberá.
        self.cancel_button.setText(T("Zrušiť prenos") + (" ▾" if len(self.cancellable()) > 1 else ""))
        self.pause_button.setText(T("Pokračovať") if job and job.state == "paused" else T("Pozastaviť"))

    def _update_picker(self) -> None:
        if self._picker_jobs != self.active:
            self._picker_jobs = list(self.active)
            self.picker.clear()
            for index, job in enumerate(self._picker_jobs):
                self.picker.addItem(f"{index + 1}. {job.title}")
        self.picker.setVisible(len(self.active) > 1)
        if self.current in self._picker_jobs:
            self.picker.setCurrentIndex(self._picker_jobs.index(self.current))

    def _picked(self, index: int) -> None:
        if 0 <= index < len(self._picker_jobs):
            self.follow(self._picker_jobs[index])

    def follow(self, job: Job) -> None:
        """Výpis a riadok s priebehom ukážu tento prenos (výpis od začiatku jeho výstupu)."""
        self.shown = self.log_job = job
        self.log.clear()
        self._output_open = False
        self.note(f"— {job.title}")
        if job.raw:
            self.write_output(job.raw)
        self._summary()
        self.update_buttons()

    def _summary(self) -> None:
        """Riadok pod panelmi: zobrazený prenos, koľko ich beží a koľko čaká."""
        self._update_picker()
        job = self.current
        if job is None:
            self.progress.hide()
            return
        parts = [job.title + (f"  ·  {job.text}" if job.text else "")]
        if len(self.active) > 1:
            parts.append(T("Beží prenosov: %d") % len(self.active))
        # Názvy sú text zo súborového systému: escapované, čakajúce vo fronte jemne jantárovo.
        line = html.escape("  ·  ".join(parts))
        if self.queue:
            line += "  ·  " + f'<span style="color:#c77700">⏳ {html.escape(T("Čaká vo fronte: %d") % len(self.queue))}</span>'
        self.label.setTextFormat(Qt.TextFormat.RichText)
        self.label.setText(line)
        self.label.setStyleSheet(VERIFY_STYLE if job.verifying else "")
        if job.percent is None:
            self.progress.setRange(0, 0)
        else:
            self.progress.setRange(0, 100)
            self.progress.setValue(job.percent)
        self.progress.show()

    def add(self, job: Job, how: str | None = None) -> bool:
        """`how` "now" / "queue", None = podľa nastavenia „Keď už beží iný prenos“ (pri „Opýtať sa“ otázka).
        Vráti False, keď používateľ prenos zrušil."""
        if self.active or self.queue:
            how = how or self.ask_when_busy(job)
            if how is None:
                return False
        else:
            how = "now"
        # Zapamätá sa, ktoré sieťové disky prenos používa – v čase štartu musia byť stále pripojené.
        job.network_roots, job.network_sources = merge_network_roots(
            [job.destination, *job.sources], job.network_roots, job.network_sources)
        Recents.record(job.destination)
        job.state, job.text = "queued", T("čaká vo fronte")
        self.jobs.append(job)
        if how == "queue":
            job.waits_for = list(self.active)
            self.queue.append(job)
            self._summary()
            self.update_buttons()
            self.start_next()
        else:
            self.start(job)
        self.changed.emit()
        return True

    def add_together(self, jobs: list[Job]) -> None:
        """Prenosy, ktoré patria k sebe: otázka najviac raz, všetky pôjdu rovnako (hneď alebo do fronty)."""
        how = None
        for job in jobs:
            if not self.add(job, how):
                return
            how = how or ("queue" if job in self.queue else "now")

    def ask_when_busy(self, job: Job) -> str | None:
        """Otázka, keď už iný prenos beží: hneď popri ňom, alebo do fronty. None = zrušiť."""
        choice = Prefs.when_busy()
        if choice != "ask":
            return choice
        box = QMessageBox(self.window())
        box.setIcon(QMessageBox.Icon.Question)
        box.setWindowTitle("Rsync Commander")
        box.setText(T("Už beží iný prenos"))
        box.setInformativeText(T("„%s“ môže začať hneď popri ňom, alebo počkať vo fronte, kým skončí to, čo beží teraz. Prenosy vo fronte idú po jednom.") % job.title)
        queue = box.addButton(T("Do fronty"), QMessageBox.ButtonRole.AcceptRole)
        now = box.addButton(T("Spustiť hneď"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
        box.setDefaultButton(queue)
        remember = QCheckBox(T("Nabudúce sa nepýtať (dá sa zmeniť v Nastaveniach)"))
        box.setCheckBox(remember)
        box.exec()
        clicked = box.clickedButton()
        result = "queue" if clicked is queue else "now" if clicked is now else None
        if result and remember.isChecked():
            Prefs.set("whenBusy", result)
        return result

    def start_next(self) -> None:
        """Spustí prvý prenos z fronty, keď skončilo všetko, na čo čaká, a nebeží iný prenos z fronty."""
        if not self.queue:
            return
        job = self.queue[0]
        if any(j.from_queue or j in job.waits_for for j in self.active):
            return
        job.from_queue = True
        job.waits_for = []
        self.start(job)

    def move_in_queue(self, job: Job, delta: int) -> None:
        """Posunie prenos vo fronte o jedno miesto (-1 = skôr, +1 = neskôr)."""
        if job not in self.queue:
            return
        index = self.queue.index(job)
        target = index + delta
        if not 0 <= target < len(self.queue):
            return
        other = self.queue[target]
        self.queue[index], self.queue[target] = other, job
        # Fronta ide po jednom: obom stačí čakať na to, na čo čakal ktorýkoľvek z nich.
        union = job.waits_for + [j for j in other.waits_for if j not in job.waits_for]
        job.waits_for, other.waits_for = list(union), list(union)
        self.changed.emit()
        self.start_next()

    def start(self, job: Job) -> None:
        """Spustí úlohu hneď – novú, alebo čakajúcu vo fronte („Spustiť hneď“)."""
        if job in self.queue:
            self.queue.remove(job)
            job.waits_for = []
        if job.process is not None or job not in self.jobs:
            return
        if not ENGINE:
            job.state, job.text = "failed", T("Jadro rsynccommander sa nenašlo")
            self.changed.emit()
            return
        # Cesta s pomlčkou na začiatku (napr. z upravenej uloženej úlohy) by jadro vzalo ako voľbu.
        bad = next((p for p in [job.destination, *job.sources] if p.startswith("-")), None)
        if bad is not None:
            job.state, job.text = "failed", T("Cesta nesmie začínať pomlčkou: %s") % bad
            self.changed.emit()
            return
        problem = network_guard(job.network_roots, sources=job.network_sources)
        if problem:
            self.refuse(job, problem)
            return
        job.state, job.text, job.percent, job.buffer, job.result = "running", "", None, b"", None
        job.phase, job.verified = "", False
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())
        process.readyReadStandardOutput.connect(lambda: self._read(job))
        process.readyReadStandardError.connect(lambda: self.note(
            bytes(process.readAllStandardError()).decode("utf-8", "replace").rstrip()))
        process.finished.connect(lambda code, _status: self._done(job, code))
        # Jadro, ktoré sa nespustí, „finished“ nepošle: prenos by ostal navždy bežať a blokoval frontu.
        process.errorOccurred.connect(
            lambda error: self._done(job, 127) if error == QProcess.ProcessError.FailedToStart else None)
        job.process = process
        self.active.append(job)
        self.shown = self.log_job = job
        job.raw = ""
        self.note(f"\n— {job.title}")
        self._summary()
        self.update_buttons()
        process.start(ENGINE, [*ENGINE_LANGUAGE, "--headless", job.mode, job.destination, *job.sources, "--json", "--control",
                               *job.flags, *network_roots_arguments(job.network_roots, job.network_sources)])
        self.changed.emit()

    def set_limit(self, job: Job, megabytes: float) -> None:
        """Zmení limit rýchlosti úlohy; bežiaci prenos jadro preruší a naviaže s novým limitom."""
        if job.state not in ("queued", "running", "paused") or megabytes == job.limit:
            return
        flags = list(job.flags)
        if "--bw" in flags[:-1]:
            del flags[flags.index("--bw"):flags.index("--bw") + 2]
        # Voľby s hodnotou (--excludes, --extra-args, --files-from) číta jadro ako prvé, --bw preto patrí za ne.
        position = 0
        while position + 1 < len(flags) and flags[position] in ("--excludes", "--extra-args", "--files-from", "--skip-list"):
            position += 2
        job.flags = flags[:position] + (["--bw", f"{megabytes:g}"] if megabytes > 0 else []) + flags[position:]
        if job.process is not None:
            job.process.write(f"limit {megabytes:g}\n".encode())
            if job.state == "paused":
                job.state = "running"
        self.changed.emit()

    def skip_source(self, job: Job, source: str) -> None:
        """Vyradí jeden zo zdrojov prenosu viacerých položiek: čakajúci ho len odoberie, bežiaci jadro preruší
        a naviaže bez neho (prenesené súbory rsync preskočí, rozrobený dokončí)."""
        if job.state not in ("queued", "running", "paused") or len(job.sources) < 2 or source not in job.sources \
                or "\n" in source:
            return
        job.sources = [s for s in job.sources if s != source]
        if job.process is not None:
            job.process.write(f"skip {source}\n".encode())
            if job.state == "paused":
                job.state = "running"
        self.changed.emit()

    # Výpis rsyncu ako v termináli (ako LogPane na macOS): \r prepíše rozpísaný riadok, \n začne nový.
    _output_open = False
    _output_return = False

    def write_output(self, chunk: str) -> None:
        bar = self.log.verticalScrollBar()
        at_bottom = bar.value() >= bar.maximum() - 4
        cursor = self.log.textCursor()
        cursor.movePosition(QTextCursor.MoveOperation.End)
        if not self._output_open:
            if not self.log.document().isEmpty():
                cursor.insertBlock()
            self._output_open, self._output_return = True, False
        for piece in re.split(r"(\r\n|\n|\r)", chunk):
            if piece in ("\n", "\r\n"):
                cursor.insertBlock()
                self._output_return = False
            elif piece == "\r":
                self._output_return = True
            elif piece:
                if self._output_return:
                    cursor.movePosition(QTextCursor.MoveOperation.StartOfBlock, QTextCursor.MoveMode.KeepAnchor)
                    cursor.removeSelectedText()
                    self._output_return = False
                cursor.insertText(piece)
        if at_bottom:
            bar.setValue(bar.maximum())

    def note(self, text: str) -> None:
        """Vlastná správa okna do výpisu – vždy na novom riadku, aj keď rsync práve rozpísal riadok."""
        if self._output_open:
            cursor = self.log.textCursor()
            cursor.movePosition(QTextCursor.MoveOperation.End)
            if not cursor.block().text():
                cursor.deletePreviousChar()
            self._output_open = False
        self.log.appendPlainText(text)

    def _read(self, job: Job) -> None:
        if job.process is None:
            return
        job.buffer += bytes(job.process.readAllStandardOutput())
        *lines, job.buffer = job.buffer.split(b"\n")
        for raw in lines:
            try:
                event = json.loads(raw)
            except json.JSONDecodeError:
                self.note(raw.decode("utf-8", "replace"))
                continue
            if "output" in event:
                chunk = str(event["output"])
                job.raw = (job.raw + chunk)[-200_000:]
                # Pri viacerých prenosoch by sa výstupy miešali: výpis ukazuje len sledovaný prenos.
                if job is self.log_job or self.log_job not in self.active:
                    self.log_job = job
                    self.write_output(chunk)
                continue
            job.text = event.get("text", "")
            before_phase, job.phase = job.phase, event.get("phase", job.phase)
            # Medzi fázami (overenie, mazanie zdroja) mohol sieťový disk zmiznúť alebo sa pripojil iný server.
            if job.phase != before_phase and job.network_roots and not job.cancelling and not job.guard_problem:
                problem = network_problem(job.network_roots, sources=job.network_sources, running=True)
                if problem:
                    job.guard_problem = problem
                    self.cancel(job)
            if "percent" in event:
                job.percent = int(event["percent"])
            if event.get("state") in ("running", "paused"):
                job.state = event["state"]
            if event.get("done"):
                job.result = event
        if lines:
            if len(self.active) == 1 or job is self.current:
                self.shown = job
            self._summary()
            self.changed.emit()

    def refuse(self, job: Job, text: str) -> None:
        """Prenos sa nespustí (jadro sa ani nezavolá): skončí ako zlyhaný, s oznámením ako po bežnom zlyhaní."""
        job.state, job.text = "failed", text
        self.note(f"{job.title}: {text}")
        self.label.setText(plain(f"{job.title}  ·  {text}"))
        self.update_buttons()
        self.start_next()
        self.changed.emit()
        # Až po návrate z add(): okno s chybou sa neotvorí uprostred zadávania prenosu.
        QTimer.singleShot(0, lambda: self.finishedJob.emit(job, {"ok": False, "state": "failed", "text": text, "error": text}))

    def _done(self, job: Job, code: int) -> None:
        if job.process is None:
            return
        self._read(job)
        result = job.result or ({"ok": False, "state": "cancelled", "text": T("zrušené")} if job.cancelling
                                else {"ok": code == 0, "text": f"exit {code}"})
        if job.guard_problem:
            result = {"ok": False, "state": "failed", "text": job.guard_problem, "error": job.guard_problem}
        job.process.deleteLater()
        job.process, job.result = None, None
        if job in self.active:
            self.active.remove(job)
        job.state = result.get("state") if result.get("state") in ("succeeded", "failed", "cancelled") else (
            "succeeded" if result.get("ok") else "failed")
        job.text, job.log = result.get("text", ""), result.get("log", "")
        job.phase, job.verified = "", bool(result.get("verified"))
        if isinstance(result.get("errorLines"), list):
            job.error_lines = [str(line) for line in result["errorLines"]]
        job.percent = 100 if job.state == "succeeded" else job.percent
        self.note(f"{job.title}: " + result.get("text", "") + (f"\nlog: {result['log']}" if result.get("log") else ""))
        if self.active:
            self._summary()
        else:
            self._update_picker()
            self.progress.hide()
            self.label.setText(plain(f"{job.title}  ·  {result.get('text', '')}"))
        self.update_buttons()
        # Ďalší prenos z fronty sa spustí skôr, než sa ukáže okno s výsledkom: inak by fronta stála,
        # kým okno niekto nezavrie.
        self.start_next()
        self.finishedJob.emit(job, result)
        self.changed.emit()

    def toggle_pause(self, job: Job | None = None) -> None:
        job = job or self.current
        if job and job.process and job.process.processId():
            if ON_WINDOWS:
                job.process.write(b"pause\n")  # Windows nemá signály: jadro číta príkazy zo vstupu
            else:
                os.kill(job.process.processId(), signal.SIGUSR1)
            job.state = "running" if job.state == "paused" else "paused"
            self.update_buttons()
            self.changed.emit()

    def cancel(self, job: Job | None = None) -> None:
        """Zruší bežiaci prenos; úlohu vo fronte len vyradí."""
        job = job or self.current
        if job is None:
            return
        if job in self.queue:
            self.queue.remove(job)
            job.state, job.text = "cancelled", T("zrušené")
            self._summary()
            self.update_buttons()
            self.start_next()
            self.changed.emit()
        elif job.process and job.process.processId():
            job.cancelling = True
            self._send_cancel(job)

    def _send_cancel(self, job: Job, tries: int = 0) -> None:
        """Pošle jadru zrušenie a kým prenos beží, zopakuje ho: signál, ktorý príde v prvých milisekundách
        po štarte jadra (skôr, než ho začne počúvať), by sa inak stratil a prenos by bežal ďalej."""
        if job.process is None or not job.process.processId() or tries > 20:
            return
        try:
            if ON_WINDOWS:
                job.process.write(b"cancel\n")
            else:
                os.kill(job.process.processId(), signal.SIGTERM)
        except OSError:
            return
        QTimer.singleShot(1500, lambda: self._send_cancel(job, tries + 1))

    def cancellable(self) -> list[Job]:
        """Bežiace, pozastavené aj čakajúce prenosy v poradí, v akom boli spustené."""
        return [j for j in self.jobs if j in self.active or j in self.queue]

    def cancel_clicked(self) -> None:
        """Viac prenosov naraz (každé F5/F6 je samostatný prenos): vyberie sa, ktorý zrušiť, ostatné bežia ďalej."""
        jobs = self.cancellable()
        if len(jobs) <= 1:
            self.cancel()
            return
        menu = QMenu(self)
        for i, job in enumerate(jobs, 1):
            text = job.text or (T("čaká vo fronte") if job in self.queue else "")
            menu.addAction(f"{i}. {job.title}" + (f"   —   {text}" if text else "")).triggered.connect(
                lambda _=False, j=job: self.cancel(j))
        menu.addSeparator()
        menu.addAction(T("Zrušiť všetky (%d)…") % len(jobs)).triggered.connect(lambda _=False: self.confirm_cancel_all())
        menu.exec(self.cancel_button.mapToGlobal(self.cancel_button.rect().topLeft()) - QPoint(0, menu.sizeHint().height()))

    def confirm_cancel_all(self) -> None:
        jobs = self.cancellable()
        if not jobs:
            return
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Zrušiť všetky prenosy (%d)?") % len(jobs), parent=self)
        box.setInformativeText(T("Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil."))
        stop = box.addButton(T("Zrušiť všetky"), QMessageBox.ButtonRole.DestructiveRole)
        box.addButton(T("Nechať bežať"), QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() is stop:
            self.cancel_all()

    def remove(self, job: Job) -> None:
        if job.state in ("succeeded", "failed", "cancelled") and job in self.jobs:
            self.jobs.remove(job)
            self.changed.emit()

    def clear_finished(self) -> None:
        self.jobs = [j for j in self.jobs if j.state not in ("succeeded", "failed", "cancelled")]
        self.shred_tasks = [t for t in self.shred_tasks if t.active]
        # Aj prebehnuté naplánované (jednorazové, ktoré už nebežia).
        if SCHEDULER is not None:
            for item in SCHEDULER.items:
                if not item.get("nextRun") and not SCHEDULER.is_running(item["id"]):
                    SCHEDULER.remove(item["id"])
        self.changed.emit()

    def cancel_all(self) -> None:
        for job in self.queue:
            job.state, job.text = "cancelled", T("zrušené")
        self.queue.clear()
        for job in list(self.active):
            self.cancel(job)


class TransfersWindow(QDialog):
    """Okno so zoznamom prenosov: pri každom názov, priebeh, stav, pozastavenie, ďalšie možnosti a zrušenie."""

    def __init__(self, parent: QWidget, transfers: Transfers) -> None:
        super().__init__(parent)
        self.transfers = transfers
        self.setWindowTitle(T("Prenosy"))
        self.resize(520, 420)
        self.list = QListWidget()
        self.list.setSelectionMode(QAbstractItemView.SelectionMode.NoSelection)
        self.list.setVerticalScrollMode(QAbstractItemView.ScrollMode.ScrollPerPixel)
        self.empty = QLabel(T("Žiadne prenosy"))
        self.empty.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.empty.setStyleSheet("color: palette(placeholder-text)")
        clear = QPushButton(T("Vymazať dokončené zo zoznamu"))
        clear.clicked.connect(transfers.clear_finished)
        logs = QPushButton(T("Otvoriť priečinok s logmi"))
        logs.clicked.connect(lambda: open_external(str(LOGS_FOLDER)))
        for button in (clear, logs):
            button.setAutoDefault(False)
        buttons = QHBoxLayout()
        buttons.addWidget(clear)
        buttons.addStretch(1)
        buttons.addWidget(logs)
        # Naplánované prenosy navrchu: „⏰ Naplánované na 12:00“ so Spustiť teraz, Zmeniť čas, Zrušiť.
        self.scheduled = QWidget()
        self.scheduled_layout = QVBoxLayout(self.scheduled)
        self.scheduled_layout.setContentsMargins(0, 0, 0, 0)
        self.scheduled_layout.setSpacing(0)
        layout = QVBoxLayout(self)
        layout.addWidget(self.scheduled)
        layout.addWidget(self.empty, 1)
        layout.addWidget(self.list, 1)
        layout.addLayout(buttons)
        self.rows: list[tuple[Job | ShredTask, dict]] = []
        transfers.changed.connect(self.reload)
        if SCHEDULER is not None:
            SCHEDULER.changed.connect(self.reload_scheduled)
        self.reload_scheduled()
        self.reload()

    def reload_scheduled(self) -> None:
        while self.scheduled_layout.count():
            widget = self.scheduled_layout.takeAt(0).widget()
            if widget is not None:
                widget.deleteLater()
        items = SCHEDULER.items if SCHEDULER is not None else []
        items.sort(key=lambda i: i.get("nextRun") or float("inf"))
        for item in items:
            self.scheduled_layout.addWidget(self._scheduled_row(item))
        self.scheduled.setVisible(bool(items))
        self.empty.setVisible(not self.transfers.jobs and not self.transfers.shred_tasks and not items)

    def _scheduled_row(self, item: dict) -> QWidget:
        widget = QWidget()
        running = SCHEDULER.is_running(item["id"])
        # Prebehnutý jednorazový prenos (zlyhal – úspešný zo zoznamu zmizne) už nie je naplánovaný: bez budíka.
        finished = not item.get("nextRun") and not running
        title = QLabel((("✓ " if item.get("lastSucceeded") else "✗ ") if finished else "⏰ ") + item.get("name", ""))
        title.setTextFormat(Qt.TextFormat.PlainText)
        title.setToolTip(plain(SavedJobs.summary(item["job"])))
        font = title.font()
        font.setWeight(font.Weight.Medium)
        title.setFont(font)
        parts = []
        if running:
            parts.append(T("Práve beží"))
        elif item.get("nextRun"):
            when = describe_when(datetime.datetime.fromtimestamp(item["nextRun"]))
            parts.append((T("Ďalší pokus %s") if item.get("attempt") else T("Naplánované na %s")) % when)
        else:
            parts.append(T("Už sa nespustí"))
        if item["schedule"].get("kind") != "once":
            parts.append(schedule_summary(item["schedule"]))
        backup = item.get("backup") or {}
        if backup.get("style") == "versions":
            parts.append(T("staré verzie v _verzie"))
        elif backup.get("style") == "snapshots":
            parts.append(T("snímky %d/%d") % (len(backup.get("snapshots") or []), int(backup.get("keep") or 10)))
        if item.get("lastResult"):
            # Výsledok z prenosu už značku má („✓ Hotovo“) – nepridávať druhú.
            result = item["lastResult"]
            parts.append(result if result[:1] in ("✓", "✗", "⚠") else ("✓ " if item.get("lastSucceeded") else "✗ ") + result)
        status = QLabel(" · ".join(parts))
        status.setWordWrap(True)
        status.setStyleSheet("color: #c0392b" if item.get("lastSucceeded") is False else "color: palette(placeholder-text)")
        run, edit, remove = QToolButton(), QToolButton(), QToolButton()
        for button, text, tip in ((run, "▶", T("Spustiť znova") if finished else T("Spustiť teraz")), (edit, "🕑", T("Zmeniť čas")),
                                  (remove, "✕", T("Odstrániť zo zoznamu") if finished else T("Zrušiť naplánovanie"))):
            button.setText(text)
            button.setToolTip(tip)
            button.setAutoRaise(True)
        run.setEnabled(not running)
        item_id = item["id"]
        run.clicked.connect(lambda: SCHEDULER.run(item_id))
        edit.clicked.connect(lambda: self._edit_schedule(item_id))
        remove.clicked.connect(lambda: self._remove_schedule(item_id))
        top = QHBoxLayout()
        top.addWidget(title, 1)
        for button in (run, edit, remove):
            top.addWidget(button)
        column = QVBoxLayout(widget)
        column.setContentsMargins(12, 8, 12, 8)
        column.setSpacing(4)
        column.addLayout(top)
        column.addWidget(status)
        return widget

    def _edit_schedule(self, item_id: str) -> None:
        item = next((i for i in SCHEDULER.items if i["id"] == item_id), None)
        if item is not None:
            self.parent().schedule(item["job"], item.get("name", ""), existing=item)

    def _remove_schedule(self, item_id: str) -> None:
        item = next((i for i in SCHEDULER.items if i["id"] == item_id), None)
        if item is None:
            return
        # Prebehnutý (už nenaplánovaný) sa len odstráni zo zoznamu, bez otázky o zrušení naplánovania.
        if not item.get("nextRun") and not SCHEDULER.is_running(item_id):
            SCHEDULER.remove(item_id)
            return
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Zrušiť naplánovaný prenos „%s“?") % item.get("name", ""), parent=self)
        box.setInformativeText(SavedJobs.summary(item["job"]))
        yes = box.addButton(T("Zrušiť naplánovanie"), QMessageBox.ButtonRole.DestructiveRole)
        box.addButton(T("Nechať"), QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() is yes:
            SCHEDULER.remove(item_id)

    def reload(self) -> None:
        jobs = list(reversed(self.transfers.shred_tasks)) + list(reversed(self.transfers.jobs))
        has_scheduled = SCHEDULER is not None and bool(SCHEDULER.items)
        self.empty.setVisible(not jobs and not has_scheduled)
        self.list.setVisible(bool(jobs))
        if [j for j, _ in self.rows] != jobs:
            # Zoznam sa zmenil: riadky sa postavia nanovo, najnovší prenos navrchu.
            self.list.clear()
            self.rows = []
            for job in jobs:
                widget, parts = self._shred_row(job) if isinstance(job, ShredTask) else self._row(job)
                item = QListWidgetItem(self.list)
                item.setSizeHint(widget.sizeHint())
                self.list.setItemWidget(item, widget)
                self.rows.append((job, parts))
        for job, parts in self.rows:
            if isinstance(job, ShredTask):
                self._update_shred(job, parts)
            else:
                self._update(job, parts)

    def _shred_row(self, task: ShredTask) -> tuple[QWidget, dict]:
        widget = QWidget()
        widget.setObjectName("transferRow")
        widget.setAttribute(Qt.WidgetAttribute.WA_StyledBackground, True)
        title = QLabel(task.title)
        title.setTextFormat(Qt.TextFormat.PlainText)
        title.setToolTip(plain(task.title))
        font = title.font()
        font.setWeight(font.Weight.Medium)
        title.setFont(font)
        title.setMinimumWidth(80)
        stop = QToolButton()
        stop.setAutoRaise(True)
        stop.clicked.connect(lambda _=False, t=task: self._stop_shred(t))
        progress = QProgressBar()
        progress.setTextVisible(False)
        progress.setMaximumHeight(6)
        progress.setRange(0, 100)
        status = QLabel()
        status.setTextFormat(Qt.TextFormat.PlainText)
        status.setWordWrap(True)
        status.setStyleSheet("color: palette(placeholder-text)")
        top = QHBoxLayout()
        top.addWidget(title, 1)
        top.addWidget(stop)
        column = QVBoxLayout(widget)
        column.setContentsMargins(12, 8, 12, 8)
        column.setSpacing(5)
        column.addLayout(top)
        column.addWidget(progress)
        column.addWidget(status)
        return widget, {"stop": stop, "progress": progress, "status": status, "row": widget}

    def _update_shred(self, task: ShredTask, parts: dict) -> None:
        active = task.active
        parts["stop"].setIcon(QIcon.fromTheme("process-stop" if active else "edit-delete-remove", QIcon.fromTheme("window-close")))
        if parts["stop"].icon().isNull():
            parts["stop"].setText("✕")
        parts["stop"].setToolTip(T("Zrušiť prepisovanie") if active else T("Odstrániť zo zoznamu"))
        parts["progress"].setVisible(active)
        parts["progress"].setValue(task.percent)
        parts["status"].setText(task.status_text())

    def _stop_shred(self, task: ShredTask) -> None:
        if task.active:
            task.cancel()
        else:
            self.transfers.remove_shred(task)

    def _row(self, job: Job) -> tuple[QWidget, dict]:
        widget = QWidget()
        widget.setObjectName("transferRow")
        widget.setAttribute(Qt.WidgetAttribute.WA_StyledBackground, True)
        title = QLabel(job.title)
        title.setTextFormat(Qt.TextFormat.PlainText)
        title.setToolTip(plain(job.title))
        font = title.font()
        font.setWeight(font.Weight.Medium)
        title.setFont(font)
        title.setMinimumWidth(80)
        pause, more, stop = QToolButton(), QToolButton(), QToolButton()
        more.setIcon(QIcon.fromTheme("overflow-menu", QIcon.fromTheme("application-menu")))
        if more.icon().isNull():
            more.setText("⋯")
        more.setToolTip(T("Ďalšie možnosti"))
        for button in (pause, more, stop):
            button.setAutoRaise(True)
        pause.clicked.connect(lambda _=False, j=job: self.transfers.toggle_pause(j))
        more.clicked.connect(lambda _=False, j=job, b=more: self._more(j, b))
        stop.clicked.connect(lambda _=False, j=job: self._stop(j))
        progress = QProgressBar()
        progress.setTextVisible(False)
        progress.setMaximumHeight(6)
        status = QLabel()
        status.setStyleSheet("color: palette(placeholder-text)")
        top = QHBoxLayout()
        top.addWidget(title, 1)
        top.addWidget(pause)
        top.addWidget(more)
        top.addWidget(stop)
        column = QVBoxLayout(widget)
        column.setContentsMargins(12, 8, 12, 8)
        column.setSpacing(5)
        column.addLayout(top)
        column.addWidget(progress)
        column.addWidget(status)
        status.setTextFormat(Qt.TextFormat.PlainText)
        return widget, {"pause": pause, "stop": stop, "progress": progress, "status": status, "row": widget}

    def _update(self, job: Job, parts: dict) -> None:
        active = job.state in ("queued", "running", "paused")
        parts["pause"].setVisible(job.state in ("running", "paused"))
        parts["pause"].setIcon(QIcon.fromTheme("media-playback-start" if job.state == "paused" else "media-playback-pause"))
        if parts["pause"].icon().isNull():
            parts["pause"].setText("▶" if job.state == "paused" else "⏸")
        parts["pause"].setToolTip(T("Pokračovať") if job.state == "paused" else T("Pozastaviť"))
        parts["stop"].setIcon(QIcon.fromTheme("process-stop" if active else "edit-delete-remove", QIcon.fromTheme("window-close")))
        if parts["stop"].icon().isNull():
            parts["stop"].setText("✕")
        parts["stop"].setToolTip(T("Zrušiť prenos") if active else T("Odstrániť zo zoznamu"))
        progress = parts["progress"]
        progress.setVisible(active)
        if job.state == "running" and job.percent is None:
            progress.setRange(0, 0)
        else:
            progress.setRange(0, 100)
            progress.setValue(job.percent or 0)
        # Overovanie zvýraznené farbou a štítom, overený prenos zelenou – ako v okne pre macOS.
        # Čakajúci vo fronte: jemne jantárový nádych riadku, aby bolo vidno, že niečo čaká.
        parts["row"].setStyleSheet(QUEUED_ROW_STYLE if job.state == "queued" else "")
        if job.state == "queued":
            parts["status"].setText("⏳ " + job.text)
            parts["status"].setStyleSheet(QUEUED_STYLE)
            parts["status"].setToolTip(T("Spustí sa, keď skončia prenosy pred ním."))
        elif job.verifying:
            parts["status"].setText("🛡 " + job.text)
            parts["status"].setStyleSheet(VERIFY_STYLE)
            parts["status"].setToolTip(T("Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá."))
        elif job.verified and job.state == "succeeded":
            parts["status"].setText("🛡 " + job.text)
            parts["status"].setStyleSheet(VERIFIED_STYLE)
            parts["status"].setToolTip(T("Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami)."))
        else:
            parts["status"].setText(job.text)
            parts["status"].setStyleSheet("color: palette(placeholder-text)")
            parts["status"].setToolTip("")

    def _stop(self, job: Job) -> None:
        if job.state in ("queued", "running", "paused"):
            self.transfers.cancel(job)
        else:
            self.transfers.remove(job)

    def _more(self, job: Job, button: QToolButton) -> None:
        menu = QMenu(self)
        fill_job_menu(menu, self.transfers, job)
        menu.exec(button.mapToGlobal(button.rect().bottomLeft()))


SPEED_PRESETS = (0, 1, 5, 10, 25, 50, 100)
# Riadok prenosu pri overovaní kontrolnými súčtami a po úspešnom overení (čitateľné vo svetlom aj tmavom vzhľade).
VERIFY_STYLE = "color: palette(link); font-weight: 600"
VERIFIED_STYLE = "color: #2e9d55; font-weight: 600"
QUEUED_STYLE = "color: #c77700"
QUEUED_ROW_STYLE = "#transferRow { background: rgba(255, 149, 0, 0.08); border-radius: 6px; }"


def job_error_lines(job: "Job") -> list[str]:
    """Chybové riadky rsyncu a ssh z výstupu prenosu (ako errorLines na macOS), najviac posledných 30."""
    if job.error_lines is not None:
        return job.error_lines[-30:]
    lines = [line.strip() for line in job.raw.splitlines()]
    lines = [line for line in lines if line.startswith(("rsync:", "rsync error:", "rsync warning:", "ssh:")) or "Permission denied" in line]
    return lines[-30:]


def explain_job(job: "Job") -> None:
    """Zlyhaný prenos z okna Prenosy: AI dostane len hlášku a posledné chybové riadky (nie názov prenosu); v nich môžu
    byť cesty, preto sa text najprv ukáže a odošle až po kliknutí na Odoslať."""
    lines = job_error_lines(job)
    AIAnswerDialog.explain(QApplication.activeWindow(), T("Prenos zlyhal"), job.text + ("\n\n" + "\n".join(lines) if lines else ""))


def fill_job_menu(menu: QMenu, transfers: "Transfers", job: "Job") -> None:
    """Ponuka jednej úlohy (okno Prenosy aj ikona v paneli úloh): spustenie, pozastavenie, limit, log, zrušenie."""
    active = job.state in ("queued", "running", "paused")
    if job.state == "queued":
        menu.addAction(T("Spustiť hneď"), lambda: transfers.start(job))
        if job in transfers.queue:
            index = transfers.queue.index(job)
            if index > 0:
                menu.addAction(T("Posunúť vo fronte dopredu"), lambda: transfers.move_in_queue(job, -1))
            if index < len(transfers.queue) - 1:
                menu.addAction(T("Posunúť vo fronte dozadu"), lambda: transfers.move_in_queue(job, 1))
        menu.addSeparator()
    elif active:
        menu.addAction(T("Pokračovať") if job.state == "paused" else T("Pozastaviť"), lambda: transfers.toggle_pause(job))
    if active:
        speed = menu.addMenu(T("Limit rýchlosti"))
        for preset in SPEED_PRESETS:
            entry = speed.addAction(T("Bez limitu") if preset == 0 else f"{preset} MB/s",
                                    lambda value=preset: transfers.set_limit(job, value))
            entry.setCheckable(True)
            entry.setChecked(job.limit == preset)
        if job.limit not in SPEED_PRESETS:
            custom = speed.addAction(f"{job.limit:g} MB/s")
            custom.setCheckable(True)
            custom.setChecked(True)
            custom.setEnabled(False)
        # Prenos viacerých položiek: jedna sa dá vyradiť (čakajúci, aj počas prenosu pred overením).
        if len(job.sources) > 1 and "--via-ssh" not in job.flags and job.phase in ("", "transfer"):
            skip = menu.addMenu(T("Vynechať z prenosu"))
            for source in job.sources:
                entry = skip.addAction(os.path.basename(source.rstrip("/\\")) or source,
                                       lambda path=source: transfers.skip_source(job, path))
                entry.setToolTip(plain(source))
        menu.addSeparator()
    log = menu.addAction(T("Otvoriť log"), lambda: open_external(job.log))
    log.setEnabled(bool(job.log) and os.path.exists(job.log))
    if job.state == "failed" and AIAPI.ready():
        menu.addAction(T("Vysvetliť cez AI"), lambda: explain_job(job))
    if not is_remote(job.destination):
        menu.addAction(T("Ukázať cieľ v správcovi súborov"),
                       lambda: open_external(job.destination))
    menu.addSeparator()
    if active:
        menu.addAction(T("Zrušiť prenos"), lambda: transfers.cancel(job))
    else:
        menu.addAction(T("Odstrániť zo zoznamu"), lambda: transfers.remove(job))


class DuplicateInstall:
    """Ručná inštalácia z tar.gz (~/.local) vedľa balíka z apt (/usr): apt aktualizuje len balík, no menu aplikácií
    spúšťa ručnú kópiu (jej položka má prednosť), takže by appka ostala navždy na starej verzii."""

    MANUAL = Path.home() / ".local" / "lib" / "rsync-commander"
    PACKAGE = Path("/usr/lib/rsync-commander/rsync_commander.py")
    FILES = (Path.home() / ".local/bin/rsync-commander", Path.home() / ".local/share/applications/rsync-commander.desktop",
             Path.home() / ".local/share/icons/hicolor/512x512/apps/rsync-commander.png",
             Path.home() / ".local/share/metainfo/io.github.lacike007.rsynccommander.metainfo.xml")

    @staticmethod
    def package_version(path: Path | None = None) -> str | None:
        try:
            text = (path or DuplicateInstall.PACKAGE).read_text(encoding="utf-8", errors="replace")[:20000]
        except OSError:
            return None
        match = re.search(r'^VERSION = "([0-9.]+)"', text, re.MULTILINE)
        return match.group(1) if match else None

    @staticmethod
    def found() -> str | None:
        """Verzia balíka, keď beží ručná kópia a balík je rovnaký alebo novší; inak None."""
        if ON_WINDOWS or sys.platform == "darwin":
            return None
        try:
            running = Path(__file__).resolve()
        except OSError:
            return None
        if DuplicateInstall.MANUAL not in running.parents:
            return None
        version = DuplicateInstall.package_version()
        return version if version and not UpdateCheck.is_newer(VERSION, version) else None

    @staticmethod
    def remove_manual() -> None:
        shutil.rmtree(DuplicateInstall.MANUAL, ignore_errors=True)
        for path in DuplicateInstall.FILES:
            try:
                path.unlink()
            except OSError:
                pass
        if shutil.which("update-desktop-database"):
            subprocess.run(["update-desktop-database", "-q", str(Path.home() / ".local/share/applications")], check=False)

    @staticmethod
    def offer(window: QWidget) -> None:
        version = DuplicateInstall.found()
        if not version:
            return
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander",
                          T("Spustená je staršia ručná inštalácia (verzia %s)") % VERSION, parent=window)
        box.setInformativeText(T("Z balíka (apt) je nainštalovaná verzia %s, menu aplikácií však spúšťa ručnú kópiu z ~/.local, "
                                 "ktorú apt neaktualizuje. Odstrániť ručnú kópiu a spustiť verziu z balíka? "
                                 "Nastavenia a obľúbené ostanú.") % version)
        go = box.addButton(T("Odstrániť a spustiť novú"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Teraz nie"), QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() is not go:
            return
        DuplicateInstall.remove_manual()
        # Nová sa spustí až po skončení tejto, inak by ju zachytila ešte bežiaca appka a nová by hneď skončila.
        AptUpdate.relaunch(window)


class InstalledVersion:
    """apt (alebo nové install.sh) vymení súbory pod bežiacou appkou; tá ostáva v paneli úloh na starej verzii,
    kým ju niekto úplne neukončí. Keď je na disku novšia verzia, appka ponúkne opätovné spustenie."""

    offered: str | None = None

    @staticmethod
    def on_disk(path: Path | None = None) -> str | None:
        if ON_WINDOWS or sys.platform == "darwin":
            return None
        try:
            return DuplicateInstall.package_version(path or Path(__file__).resolve())
        except OSError:
            return None

    @staticmethod
    def launcher() -> str:
        try:
            manual = DuplicateInstall.MANUAL in Path(__file__).resolve().parents
        except OSError:
            manual = False
        return str(Path.home() / ".local/bin/rsync-commander") if manual else AptUpdate.LAUNCHER

    @staticmethod
    def offer(window) -> None:
        version = InstalledVersion.on_disk()
        if (not version or not UpdateCheck.is_newer(version, VERSION) or version == InstalledVersion.offered
                or QApplication.activeModalWidget() is not None):
            return
        InstalledVersion.offered = version
        box = QMessageBox(QMessageBox.Icon.Information, "Rsync Commander",
                          T("Rsync Commander %s je nainštalovaný") % version, parent=window)
        box.setInformativeText(T("Ešte beží verzia %s spustená pred aktualizáciou. Nová sa použije po opätovnom spustení.")
                               % VERSION)
        again = box.addButton(T("Spustiť znova"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Neskôr"), QMessageBox.ButtonRole.RejectRole)
        box.setDefaultButton(again)
        box.exec()
        if box.clickedButton() is again:
            AptUpdate.relaunch(window, InstalledVersion.launcher())


class OverwriteCheck:
    """Výsledok kontroly pred prepísaním (jadro --overwrite-check) a zoznam preskočených súborov pre rsync
    (--exclude-from) – to isté ako OverwriteCheck v Overwrite.swift."""

    @staticmethod
    def parse(lines: list[str]) -> dict | None:
        """{"new", "other", "conflicts": [(cesta, čo sa líši, v cieli, v zdroji)]}; None, keď kontrola zlyhala."""
        result = None
        for line in lines:
            match = re.match(r"^new=(\d+) conflicts=(\d+)(?: other=(\d+))?$", line)
            if match:
                result = {"new": int(match.group(1)), "other": int(match.group(3) or 0), "conflicts": []}
            elif result is not None and line.startswith("  "):
                # „  cesta | čo sa líši | veľkosť, čas v cieli -> veľkosť, čas v zdroji“; cesta môže obsahovať „ | “.
                parts = line[2:].rsplit(" | ", 2)
                if len(parts) == 3:
                    target, _, source = parts[2].rpartition(" -> ")
                    result["conflicts"].append((parts[0], parts[1], target or "?", source or "?"))
                else:
                    result["conflicts"].append((line[2:], T("líši sa"), "?", "?"))
        return result

    @staticmethod
    def exclude_pattern(path: str) -> str:
        """Vzor, ktorý vynechá presne tento súbor. rsync berie „\\“ ako únikový znak len vo vzore so zástupným
        znakom (* ? [), inak doslova – preto sa znaky rušia len v takých názvoch."""
        if not any(c in "*?[" for c in path):
            return "/" + path
        return "/" + "".join("\\" + c if c in "*?[]\\" else c for c in path)

    @staticmethod
    def can_exclude(paths: list[str]) -> bool:
        """Názov s novým riadkom (rsync ho vypíše ako \\#012) či neplatným UTF-8 sa do zoznamu zapísať nedá."""
        return not any(bad in p for p in paths for bad in ("\\#012", "\\#015", "�", "\n", "\r"))

    @staticmethod
    def write_excludes(paths: list[str]) -> str | None:
        """Dočasný zoznam (len pre tohto používateľa); jadro ho po prenose zmaže (meno začína „rsc-“)."""
        try:
            handle, name = tempfile.mkstemp(prefix="rsc-skip-", suffix=".txt")
            with os.fdopen(handle, "w", encoding="utf-8", newline="\n") as file:
                file.write("\n".join(OverwriteCheck.exclude_pattern(p) for p in paths) + "\n")
            return name
        except OSError:
            return None


class OverwriteDialog(QDialog):
    """„Súbor v cieli už je“: pri každom súbore, ktorý v cieli je a líši sa, Preskočiť / Prepísať / Zrušiť celý prenos;
    „Použiť pre všetky ostatné“ odpoveď zopakuje pre zvyšok. Ako OverwriteCheck.askEach na macOS."""

    CANCEL, SKIP, OVERWRITE = 0, 1, 2

    def __init__(self, parent: QWidget) -> None:
        super().__init__(parent)
        self.setWindowTitle(T("Súbor v cieli už je"))
        self.setMinimumWidth(560)
        self.answer = self.CANCEL
        self.title = QLabel()
        font = self.title.font()
        font.setBold(True)
        self.title.setFont(font)
        self.folder = QLabel()
        self.folder.setStyleSheet("color: palette(placeholder-text)")
        self.target = QLabel()
        self.source = QLabel()
        for label in (self.title, self.folder, self.target, self.source):
            label.setTextFormat(Qt.TextFormat.PlainText)
        digits = QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont)
        self.target.setFont(digits)
        self.source.setFont(digits)
        self.apply_all = QCheckBox()
        cancel = QPushButton(T("Zrušiť"))
        cancel.setToolTip(T("Zruší celý prenos, nič sa neprenesie"))
        self.skip = QPushButton(T("Preskočiť"))
        self.overwrite = QPushButton(T("Prepísať"))
        self.overwrite.setDefault(True)
        cancel.clicked.connect(lambda: self._answer(self.CANCEL))
        self.skip.clicked.connect(lambda: self._answer(self.SKIP))
        self.overwrite.clicked.connect(lambda: self._answer(self.OVERWRITE))
        bottom = QHBoxLayout()
        bottom.addWidget(self.apply_all)
        bottom.addStretch(1)
        for button in (cancel, self.skip, self.overwrite):
            bottom.addWidget(button)
        layout = QVBoxLayout(self)
        layout.addWidget(self.title)
        layout.addWidget(self.folder)
        layout.addSpacing(8)
        layout.addWidget(self.target)
        layout.addWidget(self.source)
        layout.addSpacing(10)
        layout.addLayout(bottom)

    def _answer(self, value: int) -> None:
        self.answer = value
        self.accept()

    def reject(self) -> None:  # Esc a zatvorenie okna = Zrušiť
        self.answer = self.CANCEL
        super().reject()

    def show_conflict(self, conflicts: list, index: int, destination: str) -> None:
        path, reason, target, source = conflicts[index]
        parent, _, name = path.rpartition("/")
        self.title.setText(T("„%s“ v cieli už je  (%d z %d)") % (name, index + 1, len(conflicts)) if len(conflicts) > 1
                           else T("„%s“ v cieli už je") % name)
        separator = "/" if is_remote(destination) or not ON_WINDOWS else "\\"
        self.folder.setText(destination.rstrip("/\\") + separator + parent.replace("/", separator) if parent else destination)
        self.target.setText(T("V cieli:   %s") % (target if target != "?" else reason))
        self.source.setText(T("Zdroj:     %s") % source)
        remaining = len(conflicts) - index - 1
        self.apply_all.setVisible(remaining > 0)
        self.apply_all.setText(T("Použiť pre všetky ostatné (%d)") % remaining)
        self.apply_all.setChecked(False)
        self.overwrite.setFocus()

    @staticmethod
    def ask_each(parent: QWidget, conflicts: list, destination: str) -> list[str] | None:
        """Cesty súborov, ktoré sa majú preskočiť; None = zrušiť celý prenos."""
        dialog = OverwriteDialog(parent)
        skipped: list[str] = []
        for index in range(len(conflicts)):
            dialog.show_conflict(conflicts, index, destination)
            dialog.answer = OverwriteDialog.CANCEL
            dialog.exec()
            if dialog.answer == OverwriteDialog.CANCEL:
                return None
            rest = conflicts[index:] if dialog.apply_all.isChecked() else conflicts[index:index + 1]
            if dialog.answer == OverwriteDialog.SKIP:
                skipped += [c[0] for c in rest]
            if dialog.apply_all.isChecked():
                break
        return skipped


class Tray(QObject):
    """Ikona v paneli úloh: po zatvorení okna ostane appka bežať, ikona ukazuje priebeh prenosov a má ponuku úloh."""

    def __init__(self, window: "MainWindow") -> None:
        super().__init__(window)
        self.window_ = window
        self.base = window.windowIcon()
        self.icon = QSystemTrayIcon(self.base, self)
        self.menu = QMenu()
        # Menu sa skladá vopred, nie až pri otvorení: na Linuxe (KDE, GNOME) ho panel preberá cez D-Bus skôr,
        # než by sa stihlo doplniť, a ukázal by len časť položiek. Pri zmene prenosov sa obnoví (najviac raz za sekundu).
        self.refill = QTimer(self)
        self.refill.setSingleShot(True)
        self.refill.setInterval(1000)
        self.refill.timeout.connect(self.fill)
        if ON_WINDOWS:
            self.menu.aboutToShow.connect(self.fill)
        self.fill()
        self.icon.setContextMenu(self.menu)
        self.icon.activated.connect(self._activated)
        window.transfers.changed.connect(self.update)
        window.transfers.changed.connect(lambda: self.refill.isActive() or self.refill.start())
        self.shown_percent: int | None = -1
        self.update()
        self.icon.show()

    def _activated(self, reason) -> None:
        if reason in (QSystemTrayIcon.ActivationReason.Trigger, QSystemTrayIcon.ActivationReason.DoubleClick):
            window = self.window_
            if window.isVisible() and window.isActiveWindow():
                window.close()
            else:
                window.show_window()

    @staticmethod
    def status_text(jobs: list, shreds: list | None = None) -> str:
        """Krátky stav ako v menu lište na macOS: „45%“, „⏸ 45%“, „2× 30%“. Úlohy „Prepísať a zmazať“ sa rátajú ako prenosy."""
        active = [j for j in jobs if j.state in ("running", "paused")]
        shreds = [t for t in (shreds or []) if t.active]
        count = len(active) + len(shreds)
        if count == 1:
            if active:
                job = active[0]
                if job.state == "paused":
                    return "⏸" + (f" {job.percent}%" if job.percent is not None else "")
                return f"{job.percent}%" if job.percent is not None else "…"
            return f"{shreds[0].percent}%" if shreds[0].total else "…"
        if count > 1:
            known = [j.percent for j in active if j.percent is not None] + [t.percent for t in shreds if t.total]
            return f"{count}×" + (f" {sum(known) // len(known)}%" if known else "")
        return ""

    def update(self) -> None:
        transfers = self.window_.transfers
        jobs = transfers.jobs
        active = [j for j in jobs if j.state in ("running", "paused")]
        shreds = [t for t in transfers.shred_tasks if t.active]
        text = self.status_text(jobs, shreds)
        first_title, first_text = (active[0].title, active[0].text) if active \
            else (shreds[0].title, shreds[0].status_text()) if shreds else (None, "")
        pending = SCHEDULER.pending if SCHEDULER is not None else []
        clock = ("\n⏰ " + describe_when(datetime.datetime.fromtimestamp(pending[0]["nextRun"])) + " – " + pending[0].get("name", "")) \
            if pending else ""
        self.icon.setToolTip(plain(f"Rsync Commander – {text}\n{first_title}\n{first_text}{clock}") if first_title is not None
                             else plain("Rsync Commander" + clock))
        known = [j.percent for j in active if j.percent is not None] + [t.percent for t in shreds if t.total]
        percent = (sum(known) // len(known) if known else 0) if (active or shreds) else None
        if percent == self.shown_percent:
            return
        self.shown_percent = percent
        if percent is None:
            self.icon.setIcon(self.base)
            return
        # Priebeh je vidieť priamo na ikone: pásik pri spodnom okraji.
        side = 64
        pixmap = self.base.pixmap(side, side)
        if pixmap.isNull():
            pixmap = QPixmap(side, side)
            pixmap.fill(Qt.GlobalColor.transparent)
        pixmap = pixmap.scaled(side, side)
        painter = QPainter(pixmap)
        painter.setPen(Qt.PenStyle.NoPen)
        painter.setBrush(QColor(0, 0, 0, 170))
        painter.drawRect(0, side - 14, side, 14)
        painter.setBrush(QColor("#3daee9"))
        painter.drawRect(2, side - 12, int((side - 4) * percent / 100), 10)
        painter.end()
        self.icon.setIcon(QIcon(pixmap))

    def fill(self) -> None:
        menu, window = self.menu, self.window_
        menu.clear()
        menu.addAction(T("Otvoriť okno s panelmi…"), window.show_window)
        menu.addAction(T("Prenosy…"), window.show_transfers)
        pending = SCHEDULER.pending if SCHEDULER is not None else []
        if pending:
            first = datetime.datetime.fromtimestamp(pending[0]["nextRun"])
            menu.addAction(T("⏰ Naplánované (%d) – najbližší %s…") % (len(pending), describe_when(first)), window.show_transfers)
        saved = SavedJobs.load()
        if saved:
            sub = menu.addMenu(T("Uložené úlohy"))
            for job in saved:
                sub.addAction((job.get("name") or SavedJobs.summary(job)).replace("&", "&&"), lambda j=job: (window.show_window(), window.run_saved(j)))
        menu.addSeparator()
        jobs = window.transfers.jobs
        shreds = [t for t in window.transfers.shred_tasks if t.active]
        if not jobs and not shreds:
            menu.addAction(T("Žiadne prenosy")).setEnabled(False)
        for task in shreds:
            menu.addAction(f"{task.title}   —   {task.status_text()}"[:120].replace("&", "&&"), window.show_transfers)
        for job in reversed(jobs[-15:]):
            fill_job_menu(menu.addMenu(f"{job.title}   —   {job.text}"[:120].replace("&", "&&")), window.transfers, job)
        menu.addSeparator()
        if any(j.state in ("succeeded", "failed", "cancelled") for j in jobs):
            menu.addAction(T("Vymazať dokončené zo zoznamu"), window.transfers.clear_finished)
        menu.addAction(T("Otvoriť priečinok s logmi"), lambda: open_external(str(LOGS_FOLDER)))
        menu.addAction(T("Nastavenia…"), lambda: (window.show_window(), window.open_settings()))
        menu.addAction(T("Návod…"), window.open_help)
        # Ako v ponuke ikony v menu lište na macOS.
        menu.addAction(T("Skontrolovať aktualizácie…"), lambda: (window.show_window(), window.check_updates(manual=True)))
        menu.addAction(T("Pomocné nástroje…"), lambda: (window.show_window(), DependenciesDialog(window).exec()))
        menu.addAction(T("O aplikácii Rsync Commander"), lambda: (window.show_window(), window.show_about()))
        menu.addSeparator()
        menu.addAction(T("Ukončiť Rsync Commander"), window.quit_app)


# MARK: - Uložené úlohy -----------------------------------------------------------------------------

MODE_TITLES = {"copy": "Kopírovať", "move": "Presunúť", "mirror": "Zrkadliť", "verify": "Overiť"}


class SavedJobs:
    """Pomenované prenosy (zdroj, cieľ, režim a voľby), ktoré sa dajú spustiť z menu Úlohy."""

    @staticmethod
    def load() -> list[dict]:
        raw = Favorites.settings().value("savedJobs", "[]")
        try:
            items = json.loads(raw) if isinstance(raw, str) else []
        except json.JSONDecodeError:
            items = []
        return [i for i in items if isinstance(i, dict) and i.get("mode") in MODE_TITLES
                and isinstance(i.get("sources"), list) and isinstance(i.get("destination"), str)]

    @staticmethod
    def save(items: list[dict]) -> None:
        Favorites.settings().setValue("savedJobs", json.dumps(items, ensure_ascii=False))
        for window in WINDOWS:  # uložené úlohy sú aj v menu ikony
            if getattr(window, "tray", None) is not None:
                window.tray.fill()

    @staticmethod
    def summary(job: dict) -> str:
        """Popis „odkiaľ → kam“ do zoznamov a potvrdení."""
        sources = job["sources"]
        if len(sources) == 1:
            text = sources[0] + ("/" if job.get("contents") else "")
        else:
            text = T("Položky (%d) z %s") % (len(sources), parent_of(sources[0]) or "")
        return f"{T(MODE_TITLES[job['mode']])}: {text} → {job['destination']}"


# MARK: - Naplánované prenosy (ako Schedule.swift na macOS) ------------------------------------------

# Dni v týždni podľa datetime.weekday(): 0 = pondelok … 6 = nedeľa.
WEEKDAY_NAMES = ("Po", "Ut", "St", "Št", "Pi", "So", "Ne")
SCHEDULE_RETRY_DELAY = 5 * 60   # po zlyhaní spojenia ďalší pokus o 5 minút
SCHEDULE_MAX_RETRIES = 3
# Kódy rsyncu/ssh, pri ktorých má zmysel skúsiť to znova (ako rscc a macOS): ssh, prerušené spojenie, protokol,
# soket, časový limit.
CONNECTION_STATUSES = {255, 12, 5, 10, 35}


def schedule_next(schedule: dict, now: datetime.datetime) -> datetime.datetime | None:
    """Najbližšie spustenie po `now` (None = jednorazový prenos, ktorého čas už prešiel, alebo žiadny deň)."""
    try:
        base = datetime.datetime.fromisoformat(schedule["date"])
    except (KeyError, TypeError, ValueError):
        return None
    kind = schedule.get("kind")
    if kind == "once":
        return base if base > now else None
    if kind == "interval":
        step = datetime.timedelta(hours=max(1, int(schedule.get("hours") or 1)))
        if base > now:
            return base
        passed = int((now - base) / step) + 1
        return base + passed * step
    if kind in ("daily", "weekdays"):
        days = {int(d) for d in schedule.get("weekdays") or [] if str(d).isdigit()}
        day = now.date()
        for _ in range(8):
            candidate = datetime.datetime.combine(day, datetime.time(base.hour, base.minute))
            if candidate > now and (kind == "daily" or candidate.weekday() in days):
                return candidate
            day += datetime.timedelta(days=1)
    return None


def schedule_summary(schedule: dict) -> str:
    """„každý deň o 12:00“, „Po, St o 7:30“, „každých 6 h“, „jednorazovo“."""
    try:
        time_text = datetime.datetime.fromisoformat(schedule["date"]).strftime("%H:%M")
    except (KeyError, TypeError, ValueError):
        time_text = "?"
    kind = schedule.get("kind")
    if kind == "daily":
        return T("každý deň o %s") % time_text
    if kind == "weekdays":
        days = sorted(int(d) for d in schedule.get("weekdays") or [])
        return ", ".join(T(WEEKDAY_NAMES[d]) for d in days if 0 <= d <= 6) + " " + T("o %s") % time_text
    if kind == "interval":
        return T("každých %d h") % max(1, int(schedule.get("hours") or 1))
    return T("jednorazovo")


def describe_when(when: datetime.datetime, now: datetime.datetime | None = None) -> str:
    """„dnes 12:00“, „zajtra 7:30“, inak dátum a čas."""
    now = now or datetime.datetime.now()
    clock = when.strftime("%H:%M")
    if when.date() == now.date():
        return T("dnes %s") % clock
    if when.date() == now.date() + datetime.timedelta(days=1):
        return T("zajtra %s") % clock
    return when.strftime("%d. %m. %Y %H:%M")


class ScheduledTransfers:
    """Uložené naplánované prenosy (QSettings, kľúč scheduledTransfers, JSON). Každý: id, name, job (mode, sources,
    destination, contents, flags – ako uložená úloha), schedule (kind, date, weekdays, hours), nextRun (epoch),
    lastRun, lastResult, lastSucceeded, attempt."""

    @staticmethod
    def load() -> list[dict]:
        raw = Favorites.settings().value("scheduledTransfers", "[]")
        try:
            items = json.loads(raw) if isinstance(raw, str) else []
        except json.JSONDecodeError:
            items = []
        return [i for i in items if isinstance(i, dict) and isinstance(i.get("job"), dict)
                and i["job"].get("mode") in MODE_TITLES and isinstance(i.get("schedule"), dict)]

    @staticmethod
    def save(items: list[dict]) -> None:
        Favorites.settings().setValue("scheduledTransfers", json.dumps(items, ensure_ascii=False))
        Favorites.settings().sync()


class SleepGuard:
    """Kým je niečo naplánované, počítač nezaspí pri nečinnosti: na Linuxe zámok logind (systemd-inhibit), vo Windowse
    SetThreadExecutionState. Obrazovka zhasnúť môže; zatvorenie veka notebooku ho uspí aj tak."""

    def __init__(self) -> None:
        self.process: subprocess.Popen | None = None
        self.held = False
        # Systém zámok odmietol (napr. polkit mimo grafickej relácie) – plánovač to povie v stavovom riadku.
        self.failed = False

    def hold(self, wanted: bool) -> None:
        if wanted == self.held:
            return
        self.held = wanted
        if ON_WINDOWS:
            try:
                import ctypes
                es_continuous, es_system_required = 0x80000000, 0x00000001
                ctypes.windll.kernel32.SetThreadExecutionState(es_continuous | (es_system_required if wanted else 0))
            except (OSError, AttributeError):
                pass
            return
        if wanted and shutil.which("systemd-inhibit"):
            try:
                self.process = subprocess.Popen(
                    ["systemd-inhibit", "--what=idle:sleep", "--who=Rsync Commander", "--mode=block",
                     "--why=" + T("Naplánovaný prenos"), "sleep", "infinity"],
                    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                time.sleep(0.3)
                if self.process.poll() is not None:   # „Access denied“ – zámok nedostal
                    self.process, self.failed = None, True
            except OSError:
                self.process, self.failed = None, True
        elif not wanted and self.process is not None:
            self.process.terminate()
            try:
                self.process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.process.kill()
            self.process = None


class Scheduler(QObject):
    """Spúšťa naplánované prenosy, kým appka beží (žiadny cron ani Plánovač úloh). Bez otázok – pri počítači nemusí
    nikto byť; výsledok oznámi a pri zlyhaní spojenia to skúsi znova."""

    changed = Signal()

    def __init__(self, window: "MainWindow") -> None:
        super().__init__(window)
        self.window_ = window
        self.running: dict[int, str] = {}   # id(Job) → id naplánovaného prenosu
        self.jobs: dict[int, Job] = {}
        self.announced: set[str] = set()
        self.guard = SleepGuard()
        self.timer = QTimer(self)
        self.timer.setInterval(15000)
        self.timer.timeout.connect(self.tick)

    @property
    def items(self) -> list[dict]:
        return ScheduledTransfers.load()

    @property
    def pending(self) -> list[dict]:
        return sorted((i for i in self.items if i.get("nextRun")), key=lambda i: i["nextRun"])

    def is_running(self, item_id: str) -> bool:
        return item_id in self.running.values()

    def begin(self) -> None:
        """Pri štarte: zmeškané prenosy (appka vtedy nebežala) sa opýta, potom kontrola každých 15 s."""
        # Jednorazové prenosy, ktoré prebehli úspešne ešte pred touto verziou, už nie sú naplánované.
        stale = [i["id"] for i in self.items if not i.get("nextRun") and i.get("lastSucceeded") is True]
        for item_id in stale:
            self.remove(item_id)
        now = time.time()
        for item in self.items:
            when = item.get("nextRun")
            if not when or when >= now - 60:
                continue
            box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Zmeškaný prenos „%s“") % item.get("name", ""),
                              parent=self.window_)
            box.setInformativeText(T("Mal sa spustiť %s, keď appka nebežala.") % describe_when(datetime.datetime.fromtimestamp(when))
                                   + "\n\n" + SavedJobs.summary(item["job"]))
            go = box.addButton(T("Spustiť teraz"), QMessageBox.ButtonRole.AcceptRole)
            box.addButton(T("Preskočiť"), QMessageBox.ButtonRole.RejectRole)
            box.exec()
            if box.clickedButton() is go:
                self.run(item["id"])
            else:
                self.update(item["id"], lambda i: i.update(nextRun=self.next_epoch(i)))
        self.timer.start()
        self.refresh()

    @staticmethod
    def next_epoch(item: dict) -> float | None:
        when = schedule_next(item["schedule"], datetime.datetime.now())
        return when.timestamp() if when else None

    def tick(self) -> None:
        now = time.time()
        for item in self.items:
            when = item.get("nextRun")
            if not when or self.is_running(item["id"]):
                continue
            key = f"{item['id']}-{when}"
            if when <= now:
                self.run(item["id"])
            elif when - now <= 120 and not item.get("attempt") and key not in self.announced:
                self.announced.add(key)
                self.notify(T("Prenos sa spustí o 2 minúty"), item.get("name", ""))

    def notify(self, title: str, body: str) -> None:
        tray = getattr(self.window_, "tray", None)
        if tray is not None:
            tray.icon.showMessage(title, plain(body), QSystemTrayIcon.MessageIcon.Information, 10000)
        self.window_.status(f"{title} – {body}")

    def refresh(self) -> None:
        self.guard.hold(bool(self.pending) or bool(self.running))
        if self.guard.failed and self.guard.held and not getattr(self, "warned_sleep", False):
            self.warned_sleep = True
            self.window_.status(T("Systém nedovolil zabrániť uspaniu – počítač môže zaspať skôr, než sa naplánovaný prenos spustí."))
        self.changed.emit()
        tray = getattr(self.window_, "tray", None)
        if tray is not None:
            tray.fill()
            tray.update()

    def _save_all(self, items: list[dict]) -> None:
        ScheduledTransfers.save(items)
        self.refresh()

    @staticmethod
    def remember_network(item: dict, previous: dict | None = None) -> None:
        """Sieťové disky naplánovaného prenosu sa uložia s ním (networkRoots); pri úprave ostanú tie, pod ktorými
        cesty stále sú, aj keď disk práve nie je pripojený."""
        job = item["job"]
        paths = [p for p in [job.get("destination", ""), *job.get("sources", [])] if isinstance(p, str)]
        before = previous.get("job", {}) if previous else {}
        stored = list(before.get("networkRoots") or []) + list(job.get("networkRoots") or [])
        # Staré servery z predošlej verzie, ktoré ostali; adopt: používateľ plán uložil, vezme sa to, čo je pripojené.
        sources = {**(before.get("networkSources") or {}), **(job.get("networkSources") or {})}
        roots, found = merge_network_roots(paths, stored, sources, adopt=True)
        if roots:
            job["networkRoots"] = roots
            if found:
                job["networkSources"] = found
            else:
                job.pop("networkSources", None)
        else:
            job.pop("networkRoots", None)
            job.pop("networkSources", None)

    def add(self, item: dict) -> None:
        self.remember_network(item)
        self._save_all(self.items + [item])

    def replace(self, item: dict) -> None:
        items = self.items
        for index, existing in enumerate(items):
            if existing["id"] == item["id"]:
                self.remember_network(item, existing)
                items[index] = item
                break
        else:
            self.remember_network(item)
            items.append(item)
        self._save_all(items)

    def remove(self, item_id: str) -> None:
        self._save_all([i for i in self.items if i["id"] != item_id])

    def update(self, item_id: str, change) -> None:
        items = self.items
        for item in items:
            if item["id"] == item_id:
                change(item)
        self._save_all(items)

    @staticmethod
    def missing_mount(job: dict) -> str | None:
        """Cieľ alebo zdroj na disku, ktorý nie je pripojený (/media, /run/media, /mnt; vo Windowse písmeno disku)."""
        for path in [job.get("destination", ""), *job.get("sources", [])]:
            if not isinstance(path, str) or is_remote(path):
                continue
            if ON_WINDOWS:
                drive = os.path.splitdrive(path)[0]
                if drive and not os.path.exists(drive + "\\"):
                    return drive
                continue
            # /media/používateľ/disk, /run/media/používateľ/disk, /mnt/disk
            parts = Path(path).parts
            for prefix, depth in ((("/", "media"), 4), (("/", "run", "media"), 5), (("/", "mnt"), 3)):
                if parts[:len(prefix)] == prefix and len(parts) >= depth:
                    mount = str(Path(*parts[:depth]))
                    if not os.path.isdir(mount):
                        return mount
        return None

    def remove_snapshots(self, base: str, names: list[str]) -> None:
        """Staré snímky – len tie, ktoré appka sama vytvorila (zoznam v nastaveniach), na disku aj na serveri."""
        names = [n for n in names if isinstance(n, str) and SNAPSHOT_NAME_RE.fullmatch(n)]
        if not names:
            return
        if is_remote(base):
            host, path = split_remote(base)
            targets = " ".join(shlex.quote(posixpath.join(path, n) if path else n) for n in names)
            threading.Thread(target=lambda: self.window_._ssh(host, "rm -rf -- " + targets), daemon=True).start()
        else:
            for name in names:
                shutil.rmtree(os.path.join(base, name), ignore_errors=True)

    def run(self, item_id: str) -> None:
        """Spustí naplánovaný prenos hneď (aj ručne z okna Prenosy)."""
        item = next((i for i in self.items if i["id"] == item_id), None)
        if item is None or self.is_running(item_id):
            return
        job = item["job"]
        mount = self.missing_mount(job)
        if mount:
            self.finish(item_id, False, T("Disk %s nie je pripojený.") % mount, retry=True)
            return
        missing = next((s for s in job["sources"] if not is_remote(s) and not os.path.lexists(s)), None)
        if missing:
            self.finish(item_id, False, T("Zdroj sa nenašiel: %s") % missing, retry=False)
            return
        job, extra, snapshot = backup_run(item)
        flags = (["--contents"] if job.get("contents") else []) + [f for f in job.get("flags", []) if isinstance(f, str)
                                                                    and f != "--dry-run"] + extra
        title = "⏰ " + (item.get("name") or SavedJobs.summary(job))
        transfer = Job(job["mode"], job["destination"], list(job["sources"]), flags, title)
        transfer.network_roots = [r for r in job.get("networkRoots") or [] if isinstance(r, str)]
        transfer.network_sources = {k: v for k, v in (job.get("networkSources") or {}).items()
                                    if isinstance(k, str) and isinstance(v, str)}
        self.running[id(transfer)] = item_id
        self.jobs[id(transfer)] = transfer
        self.update(item_id, lambda i: i.update(lastRun=time.time(), runningSnapshot=snapshot))
        # Pri naplánovanom prenose nikto nemusí sedieť pri počítači: bez otázky, „Opýtať sa“ = spustiť hneď.
        self.window_.transfers.add(transfer, "queue" if Prefs.when_busy() == "queue" else "now")

    def job_finished(self, job: Job | None, result: dict) -> bool:
        """Volá okno po každom prenose. True = prenos spustil plánovač a sám ho vybavil (žiadne okno s chybou)."""
        if job is None or id(job) not in self.running:
            return False
        item_id = self.running.pop(id(job))
        self.jobs.pop(id(job), None)
        text = result.get("error") or result.get("text", "")
        if result.get("state") == "cancelled":
            self.finish(item_id, False, T("Zrušené."), retry=False)
        elif result.get("ok"):
            # Korene, ktoré sa prenos naučil pri behu (plán vznikol pred touto poistkou alebo pri odpojenom disku).
            if job.network_roots:
                self.update(item_id, lambda i: i["job"].update(networkRoots=list(job.network_roots),
                                                               **({"networkSources": dict(job.network_sources)}
                                                                  if job.network_sources else {})))
            self.finish(item_id, True, text, retry=False)
        else:
            self.finish(item_id, False, text, retry=result.get("rsyncStatus") in CONNECTION_STATUSES)
        return True

    def finish(self, item_id: str, succeeded: bool, text: str, retry: bool) -> None:
        item = next((i for i in self.items if i["id"] == item_id), None)
        if item is None:
            return
        name = item.get("name", "")
        attempt = int(item.get("attempt") or 0)
        if not succeeded and retry and attempt < SCHEDULE_MAX_RETRIES:
            self.update(item_id, lambda i: i.update(attempt=attempt + 1, nextRun=time.time() + SCHEDULE_RETRY_DELAY,
                                                     lastResult=text, lastSucceeded=False))
            self.notify(T("Prenos „%s“ zlyhal – skúsim to znova o 5 minút") % name,
                        T("Pokus %d zo %d: %s") % (attempt + 2, SCHEDULE_MAX_RETRIES + 1, text))
            return
        outdated: list[str] = []

        def done(i: dict) -> None:
            i.update(attempt=0, lastResult=text, lastSucceeded=succeeded, nextRun=self.next_epoch(i))
            # Snímky: aj nedokončená sa eviduje (upratovanie ju neskôr zmaže), prepája sa len z úspešnej.
            snapshot, backup = i.pop("runningSnapshot", None), i.get("backup")
            if snapshot and isinstance(backup, dict):
                names = [n for n in backup.get("snapshots") or [] if isinstance(n, str)]
                if snapshot not in names:
                    names.append(snapshot)
                if succeeded:
                    backup["lastGood"] = snapshot
                keep = max(1, int(backup.get("keep") or 10))
                while len(names) > keep and names[0] != backup.get("lastGood"):
                    outdated.append(names.pop(0))
                backup["snapshots"] = names
        self.update(item_id, done)
        self.remove_snapshots(item["job"]["destination"], outdated)
        # Jednorazový prenos, ktorý prebehol úspešne, už nie je naplánovaný: zo zoznamu zmizne (výsledok ostáva
        # v riadku prenosu a v oznámení). Zlyhaný ostane s ✗, aby sa dal spustiť znova.
        if succeeded and not next((i for i in self.items if i["id"] == item_id), {}).get("nextRun", 1):
            self.remove(item_id)
        self.notify((T("Naplánovaný prenos „%s“ je hotový") if succeeded else T("Naplánovaný prenos „%s“ zlyhal")) % name, text)


SCHEDULER: Scheduler | None = None
BACKUP_NAME_RE = re.compile(r"[A-Za-z0-9._-]+")
# Len názvy, aké appka sama vytvára – nič iné sa pri upratovaní snímok nezmaže, ani keby niekto upravil nastavenia.
SNAPSHOT_NAME_RE = re.compile(r"\d{4}-\d{2}-\d{2}_\d{4}(-\d{1,2})?")


def backup_run(item: dict, now: datetime.datetime | None = None) -> tuple[dict, list[str], str | None]:
    """Úloha a ďalšie prepínače jadra pre jeden beh podľa spôsobu zálohy: update (jedna kópia), versions
    (staré verzie do _verzie/dátum v cieli) alebo snapshots (nový priečinok s prepojením na predošlú snímku).
    Vráti (úloha, prepínače, názov snímky alebo None)."""
    job = dict(item["job"])
    backup = item.get("backup") or {}
    stamp = (now or datetime.datetime.now()).strftime("%Y-%m-%d_%H%M")
    if backup.get("style") == "versions":
        return job, ["--backup-dir", f"_verzie/{stamp}"], None
    if backup.get("style") == "snapshots":
        name = stamp if stamp not in (backup.get("snapshots") or []) else f"{stamp}-{int(time.time()) % 100}"
        base = job["destination"]
        # „server:“ = domovský priečinok na serveri – snímka ide doň, nie do koreňa disku.
        job["destination"] = base + ("" if base.endswith(("/", "\\", ":")) else "/") + name
        if job["mode"] == "mirror":
            job["mode"] = "copy"   # nový priečinok je vždy presná kópia zdroja
        last = backup.get("lastGood")
        extra = ["--link-dest", f"../{last}"] if isinstance(last, str) and BACKUP_NAME_RE.fullmatch(last) else []
        return job, extra, name
    return job, [], None


class ScheduleDialog(QDialog):
    """Naplánovať prenos: o chvíľu, jednorazovo v čase, každý deň, vo vybrané dni, každých N hodín; s ukážkou
    prvého spustenia a upozornením, že appka musí bežať a počítač nezaspí."""
    tested = Signal(int, str)

    KINDS = (("O chvíľu", None), ("Jednorazovo v čase", "once"), ("Každý deň", "daily"),
             ("Vo vybrané dni", "weekdays"), ("Opakovane každých N hodín", "interval"))
    STYLES = (("Jedna aktuálna kópia – zmenené súbory sa prepíšu", "update"),
              ("Kópia + staré verzie bokom (_verzie/dátum)", "versions"),
              ("Každý beh do nového priečinka s dátumom (snímky)", "snapshots"))
    STYLE_NOTES = {
        "update": "Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.",
        "versions": "Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.",
        "snapshots": "Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.",
    }

    def __init__(self, parent: QWidget, job: dict, name: str, existing: dict | None = None) -> None:
        super().__init__(parent)
        self.job, self.existing, self.result_item = dict(job), existing, None
        self.setWindowTitle(T("Zmeniť čas prenosu") if existing else T("Naplánovať prenos"))
        info = QLabel(SavedJobs.summary(job) + "\n\n" + T(
            "Appka musí v tom čase bežať (stačí ikona v oznamovacej oblasti). Kým je niečo naplánované, počítač neprejde "
            "do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka notebooku ho však uspí. Keď spojenie so "
            "serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.")
            + ("\n\n" + T("Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.")
               if job.get("mode") == "mirror" else ""))
        info.setWordWrap(True)
        self.name = QLineEdit(existing.get("name", name) if existing else name)
        self.mode = QComboBox()
        for key, title in MODE_TITLES.items():
            self.mode.addItem(T(title), key)
        self.mode.setCurrentIndex(max(0, self.mode.findData(job.get("mode", "copy"))))
        self.mode.setEnabled(existing is None)
        self.kind = QComboBox()
        for title, _key in self.KINDS:
            self.kind.addItem(T(title))
        self.minutes = QSpinBox()
        self.minutes.setRange(1, 24 * 60)
        self.minutes.setValue(10)
        self.minutes.setSuffix(" " + T("minút"))
        self.when = QDateTimeEdit(QDateTime.currentDateTime().addSecs(3600 - QDateTime.currentDateTime().time().minute() * 60))
        self.when.setCalendarPopup(True)
        self.days = []
        day_row = QHBoxLayout()
        for index, label in enumerate(WEEKDAY_NAMES):
            box = QCheckBox(T(label))
            box.setChecked(index < 5)
            box.toggled.connect(self.update_preview)
            self.days.append(box)
            day_row.addWidget(box)
        day_row.addStretch(1)
        self.days_widget = QWidget()
        self.days_widget.setLayout(day_row)
        day_row.setContentsMargins(0, 0, 0, 0)
        self.hours = QSpinBox()
        self.hours.setRange(1, 24 * 7)
        self.hours.setValue(6)
        self.hours.setSuffix(" " + T("hodín"))
        self.preview = QLabel()
        self.preview.setStyleSheet("color: palette(placeholder-text)")
        # Ako zálohovať a čo so súbormi, ktoré v cieli už sú.
        self.style = QComboBox()
        for title, key in self.STYLES:
            self.style.addItem(T(title), key)
        self.style_note = QLabel()
        self.style_note.setWordWrap(True)
        # Zalomený text hore v riadku (centrovaný nechával nad sebou medzeru).
        self.style_note.setAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignTop)
        self.style_note.setStyleSheet("color: palette(placeholder-text)")
        self.keep = QSpinBox()
        self.keep.setRange(1, 1000)
        self.keep.setValue(10)
        self.keep.setSuffix(" " + T("posledných snímok (staršie sa zmažú)"))
        flags = job.get("flags", [])
        self.update_only = QCheckBox(T("Prepísať len staršie súbory (novšie v cieli nechať)"))
        self.update_only.setChecked("--update-only" in flags)
        self.skip_existing = QCheckBox(T("Neprepisovať súbory, ktoré v cieli už sú"))
        self.skip_existing.setChecked("--skip-existing" in flags)
        self.update_only.toggled.connect(lambda on: on and self.skip_existing.setChecked(False))
        self.skip_existing.toggled.connect(lambda on: on and self.update_only.setChecked(False))
        self.verify = QCheckBox(T("Po prenose overiť obsah kontrolnými súčtami"))
        self.verify.setChecked("--no-verify" not in flags)
        checks = QWidget()
        checks_layout = QVBoxLayout(checks)
        checks_layout.setContentsMargins(0, 0, 0, 0)
        for box in (self.update_only, self.skip_existing, self.verify):
            checks_layout.addWidget(box)
        self.form = QFormLayout()
        # Plán slovami: AI vyplní Kedy, čas, dni a spôsob zálohy (zdroj a cieľ ostávajú z prenosu).
        self.ai_row = AIFillRow(T("napr. každý pracovný deň o 22:00, nechať 5 verzií"),
                                "You turn descriptions of when to run a backup into a schedule for a file manager.",
                                AIAPI.SCHEDULE_SCHEMA, AIAPI.schedule_prompt)
        self.ai_row.apply = self.apply_ai
        if AIAPI.ready():
            self.form.addRow(T("Slovami:"), self.ai_row)
        self.form.addRow(T("Názov:"), self.name)
        # Cieľ: priečinok z druhého panela alebo obľúbený priečinok či server; spojenie sa dá overiť vopred.
        self.suggested_name = name
        self.targets = [job.get("destination", "")]
        self.target = QComboBox()
        self.target.addItem(T("Druhý panel: ") + self.targets[0], self.targets[0])
        for favorite in Favorites.load():
            if favorite["path"] not in self.targets:
                self.targets.append(favorite["path"])
                title = Favorites.title(favorite)
                self.target.addItem("★ " + (title if title == favorite["path"] else f"{title}  —  {favorite['path']}"), favorite["path"])
        self.target.setEnabled(existing is None)
        self.target.activated.connect(self._target_chosen)
        self.test_button = QPushButton(T("Vyskúšať spojenie"))
        self.test_button.setAutoDefault(False)
        self.test_button.clicked.connect(self.test_target)
        self.test_status = QLabel()
        self.test_status.setTextFormat(Qt.TextFormat.PlainText)
        self.test_status.setWordWrap(True)
        self.test_status.setAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignTop)
        self.test_status.setStyleSheet("color: palette(placeholder-text)")
        target_row = QHBoxLayout()
        target_row.addWidget(self.target, 1)
        target_row.addWidget(self.test_button)
        self.form.addRow(T("Cieľ:"), target_row)
        self.form.addRow("", self.test_status)
        self.tested.connect(self._tested)
        self.form.addRow(T("Režim:"), self.mode)
        self.form.addRow(T("Kedy:"), self.kind)
        self.form.addRow(T("O:"), self.minutes)
        self.form.addRow(T("Čas:"), self.when)
        self.form.addRow(T("Dni:"), self.days_widget)
        self.form.addRow(T("Každých:"), self.hours)
        self.form.addRow("", self.preview)
        self.form.addRow(T("Ako ukladať:"), self.style)
        self.form.addRow("", self.style_note)
        self.form.addRow(T("Ponechať:"), self.keep)
        self.form.addRow(T("Súbory v cieli:"), checks)
        buttons = QDialogButtonBox()
        self.ok = buttons.addButton(T("Uložiť") if existing else T("Naplánovať"), QDialogButtonBox.ButtonRole.AcceptRole)
        self.ok.setDefault(True)
        buttons.addButton(T("Zrušiť"), QDialogButtonBox.ButtonRole.RejectRole).setAutoDefault(False)
        buttons.accepted.connect(self.finish)
        buttons.rejected.connect(self.reject)
        layout = QVBoxLayout(self)
        layout.addWidget(info)
        layout.addLayout(self.form)
        layout.addWidget(buttons)
        if existing:
            schedule = existing["schedule"]
            index = next((n for n, (_t, key) in enumerate(self.KINDS) if key == schedule.get("kind")), 1)
            self.kind.setCurrentIndex(index)
            try:
                self.when.setDateTime(QDateTime.fromString(schedule["date"][:16], "yyyy-MM-ddTHH:mm"))
            except (KeyError, TypeError):
                pass
            self.hours.setValue(int(schedule.get("hours") or 6))
            for index, box in enumerate(self.days):
                box.setChecked(index in (schedule.get("weekdays") or []))
            backup = existing.get("backup") or {}
            self.style.setCurrentIndex(max(0, self.style.findData(backup.get("style", "update"))))
            self.keep.setValue(int(backup.get("keep") or 10))
        for signal_ in (self.kind.currentIndexChanged, self.minutes.valueChanged, self.when.dateTimeChanged,
                        self.hours.valueChanged, self.style.currentIndexChanged):
            signal_.connect(self.update_preview)
        self.resize(560, self.sizeHint().height())
        self.update_preview()

    def apply_ai(self, obj: dict) -> str:
        """Vyplní formulár z odpovede AI (len známe hodnoty; nezmyselné sa preskočia)."""
        def number(value) -> int | None:
            return int(value) if isinstance(value, (int, float)) and not isinstance(value, bool) and value == value \
                and abs(value) < 1e9 else None
        when = obj.get("when")
        wanted = when if when in ("once", "daily", "weekdays", "interval") else None
        if when == "soon" or wanted:
            index = next((n for n, (_t, key) in enumerate(self.KINDS) if key == wanted), None)
            if index is not None:
                self.kind.setCurrentIndex(index)
        minutes, hours, keep = number(obj.get("minutes")), number(obj.get("hours")), number(obj.get("keep"))
        if minutes is not None and 1 <= minutes <= 1440:
            self.minutes.setValue(minutes)
        if hours is not None and 1 <= hours <= 168:
            self.hours.setValue(hours)
        moment = self.when.dateTime()
        day = AIAPI.SearchCriteria.day(obj.get("date"), False)
        if day is not None:
            moment = QDateTime(QDate(day.year, day.month, day.day), moment.time())
        parts = [int(p) for p in str(obj.get("time") or "").split(":") if p.strip().isdigit()] \
            if isinstance(obj.get("time"), str) and len(obj["time"].split(":")) == 2 else []
        if len(parts) == 2 and 0 <= parts[0] <= 23 and 0 <= parts[1] <= 59:
            moment = QDateTime(moment.date(), QTime(parts[0], parts[1]))
        self.when.setDateTime(moment)
        raw = obj.get("weekdays")
        iso = [n for n in (number(v) for v in raw if not isinstance(v, str)) if n is not None and 1 <= n <= 7] \
            if isinstance(raw, list) else []
        if wanted == "weekdays" and iso:
            for index, box in enumerate(self.days):
                box.setChecked(index + 1 in iso)  # ISO 1 = pondelok … 7 = nedeľa
        style = self.style.findData(obj.get("style")) if isinstance(obj.get("style"), str) else -1
        if style >= 0:
            self.style.setCurrentIndex(style)
        if keep is not None and 1 <= keep <= 1000:
            self.keep.setValue(keep)
        self.update_preview()
        return T("Vyplnené – skontrolujte čas a dni.")

    def schedule(self) -> dict | None:
        key = self.KINDS[self.kind.currentIndex()][1]
        if key is None:
            start = datetime.datetime.now().replace(second=0, microsecond=0) + datetime.timedelta(minutes=self.minutes.value())
            return {"kind": "once", "date": start.isoformat(timespec="minutes")}
        chosen = self.when.dateTime().toString("yyyy-MM-ddTHH:mm")
        schedule = {"kind": key, "date": chosen}
        if key == "weekdays":
            days = [index for index, box in enumerate(self.days) if box.isChecked()]
            if not days:
                return None
            schedule["weekdays"] = days
        if key == "interval":
            schedule["hours"] = self.hours.value()
        return schedule

    def update_preview(self) -> None:
        key = self.KINDS[self.kind.currentIndex()][1]
        self.form.setRowVisible(self.minutes, key is None)
        self.form.setRowVisible(self.when, key is not None)
        self.form.setRowVisible(self.days_widget, key == "weekdays")
        self.form.setRowVisible(self.hours, key == "interval")
        self.when.setDisplayFormat("HH:mm" if key in ("daily", "weekdays") else "d. M. yyyy HH:mm")
        # Časový formát zúži rozsah na dnešok a po návrate na dátum by sa iný deň nedal zvoliť.
        self.when.setDateTimeRange(QDateTime(QDate(2000, 1, 1), QTime(0, 0)), QDateTime(QDate(7999, 12, 31), QTime(23, 59)))
        style = self.style.currentData()
        self.style_note.setText(T(self.STYLE_NOTES[style]))
        self.form.setRowVisible(self.keep, style == "snapshots")
        schedule = self.schedule()
        first = schedule_next(schedule, datetime.datetime.now()) if schedule else None
        if first:
            self.preview.setText(T("Prvé spustenie: %s") % describe_when(first)
                                 + ("" if schedule["kind"] == "once" else " · " + schedule_summary(schedule)))
        else:
            self.preview.setText(T("Vyberte aspoň jeden deň.") if key == "weekdays" else T("Tento čas už prešiel."))
        self.ok.setEnabled(first is not None)
        self.form.setRowVisible(self.test_status, bool(self.test_status.text()))
        # Okno na obsah: po prepnutí na kratšiu voľbu by voľné miesto ostalo ako medzery medzi riadkami.
        QTimer.singleShot(0, self.adjustSize)

    def chosen_target(self) -> str:
        return self.target.currentData() or self.targets[0]

    def _show_test(self) -> None:
        self.form.setRowVisible(self.test_status, bool(self.test_status.text()))
        QTimer.singleShot(0, self.adjustSize)

    def _target_chosen(self, _index: int = 0) -> None:
        self.test_status.setText("")
        self._show_test()
        # Názov sa prispôsobí cieľu, kým ho používateľ sám neprepísal.
        if self.name.text() == self.suggested_name and " → " in self.suggested_name:
            self.suggested_name = self.suggested_name.split(" → ")[0] + " → " + Favorites.title({"path": self.chosen_target()})
            self.name.setText(self.suggested_name)

    def test_target(self) -> None:
        """Overí cieľ ešte pred naplánovaním: server odpovedá a priečinok existuje a dá sa doň zapisovať; disk je pripojený."""
        path = self.chosen_target()
        self.test_status.setStyleSheet("color: palette(placeholder-text)")
        if is_remote(path):
            host, inner = split_remote(path)
            ssh = getattr(self.parent(), "_ssh", None)
            if ssh is None:
                return
            folder = shlex.quote(inner if inner.startswith("/") else "./" + inner) if inner else "."
            self.test_button.setEnabled(False)
            self.test_status.setText(T("Pripájam sa k %s…") % host)
            self._show_test()

            def work() -> None:
                code, output = ssh(host, f"test -d {folder} && test -w {folder} && echo rsc-ok", want_output=True, timeout=30)
                try:
                    self.tested.emit(code, output)
                except RuntimeError:
                    pass  # okno je už zavreté
            threading.Thread(target=work, daemon=True).start()
            return
        if os.path.isdir(path) and os.access(path, os.W_OK):
            self.test_status.setStyleSheet("color: #2e9d4a")
            self.test_status.setText(T("✓ Priečinok existuje a dá sa doň zapisovať."))
            self._show_test()
        else:
            self.test_status.setStyleSheet("color: #c0392b")
            self.test_status.setText(T("✗ Priečinok neexistuje alebo sa doň nedá zapisovať."))
            self._show_test()

    def _tested(self, code: int, output: str) -> None:
        self.test_button.setEnabled(True)
        if code == 0 and "rsc-ok" in output:
            self.test_status.setStyleSheet("color: #2e9d4a")
            self.test_status.setText(T("✓ Spojenie funguje, do priečinka sa dá zapisovať."))
            self._show_test()
            return
        self.test_status.setStyleSheet("color: #c0392b")
        detail = (output.strip().splitlines() or [""])[-1]
        self.test_status.setText(T("✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.") if code == 1 and not detail
                                 else "✗ " + (detail or T("Pripojenie zlyhalo (kód %d).") % code))
        self._show_test()

    def finish(self) -> None:
        schedule = self.schedule()
        first = schedule_next(schedule, datetime.datetime.now()) if schedule else None
        if first is None:
            return
        job = dict(self.job)
        if self.existing is None:
            job["destination"] = self.chosen_target()
        job["mode"] = self.mode.currentData()
        flags = [f for f in job.get("flags", []) if f not in ("--dry-run", "--update-only", "--skip-existing", "--no-verify")]
        if self.update_only.isChecked():
            flags.append("--update-only")
        if self.skip_existing.isChecked():
            flags.append("--skip-existing")
        if not self.verify.isChecked():
            flags.append("--no-verify")
        job["flags"] = flags
        item = dict(self.existing) if self.existing else {"id": uuid.uuid4().hex, "job": job}
        item["job"] = dict(item["job"], flags=flags) if self.existing else job
        backup = dict(item.get("backup") or {})
        backup["style"] = self.style.currentData()
        backup["keep"] = self.keep.value()
        item["backup"] = backup
        item["name"] = self.name.text().strip()[:200] or SavedJobs.summary(job)
        item["schedule"] = schedule
        item["nextRun"] = first.timestamp()
        item["attempt"] = 0
        self.result_item = item
        self.accept()


class JobsDialog(QDialog):
    """Okno so zoznamom uložených úloh: spustiť, premenovať, odobrať."""

    def __init__(self, parent: QWidget) -> None:
        super().__init__(parent)
        self.setWindowTitle(T("Uložené úlohy"))
        self.resize(620, 380)
        self.chosen: dict | None = None
        self.to_schedule: dict | None = None
        self.jobs = SavedJobs.load()
        self.list = QListWidget()
        self.list.itemDoubleClicked.connect(lambda _: self.run())
        self.list.currentRowChanged.connect(lambda _: self.update_buttons())
        self.run_button = QPushButton(T("Spustiť"))
        self.run_button.clicked.connect(self.run)
        self.schedule_button = QPushButton(T("Naplánovať…"))
        self.schedule_button.clicked.connect(self.schedule)
        self.rename_button = QPushButton(T("Premenovať…"))
        self.rename_button.clicked.connect(self.rename)
        self.remove_button = QPushButton(T("Odobrať"))
        self.remove_button.clicked.connect(self.remove)
        done = QPushButton(T("Hotovo"))
        done.clicked.connect(self.reject)
        row = QHBoxLayout()
        for button in (self.run_button, self.schedule_button, self.rename_button, self.remove_button):
            button.setAutoDefault(False)
            row.addWidget(button)
        row.addStretch(1)
        row.addWidget(done)
        layout = QVBoxLayout(self)
        layout.addWidget(self.list, 1)
        layout.addLayout(row)
        self.refresh()

    def refresh(self, row: int = 0) -> None:
        self.list.clear()
        for job in self.jobs:
            item = QListWidgetItem(f"{job.get('name', '')}\n{SavedJobs.summary(job)}", self.list)
            item.setToolTip(plain(SavedJobs.summary(job)))
        if self.jobs:
            self.list.setCurrentRow(max(0, min(row, len(self.jobs) - 1)))
        self.update_buttons()

    def selected(self) -> int:
        row = self.list.currentRow()
        return row if 0 <= row < len(self.jobs) else -1

    def update_buttons(self) -> None:
        for button in (self.run_button, self.schedule_button, self.rename_button, self.remove_button):
            button.setEnabled(self.selected() >= 0)

    def run(self) -> None:
        if self.selected() >= 0:
            self.chosen = self.jobs[self.selected()]
            self.accept()

    def schedule(self) -> None:
        if self.selected() >= 0:
            self.to_schedule = self.jobs[self.selected()]
            self.accept()

    def rename(self) -> None:
        row = self.selected()
        if row < 0:
            return
        name, ok = QInputDialog.getText(self, T("Premenovať úlohu"), T("Nový názov:"), text=self.jobs[row].get("name", ""))
        if ok and name.strip():
            self.jobs[row]["name"] = name.strip()[:200]
            SavedJobs.save(self.jobs)
            self.refresh(row)

    def remove(self) -> None:
        row = self.selected()
        if row >= 0:
            del self.jobs[row]
            SavedJobs.save(self.jobs)
            self.refresh(row)


# MARK: - Nástroje ----------------------------------------------------------------------------------

def rename_rule(names: list[str], mask: str, find: str, replace: str, regex: bool,
                counter_start: int, digits: int, letter_case: int) -> list[str] | None:
    """Nové názvy podľa masky ([N] pôvodný názov bez prípony, [C] počítadlo), nahradenia a veľkosti písmen.
    To isté pravidlo ako RenameRule.apply v jadre. Pri neplatnom regulárnom výraze vráti None."""
    pattern = None
    if regex and find:
        try:
            pattern = re.compile(find)
        except re.error:
            return None
        # V poli Nahradiť sa píše $1 ako na macOS; Python chce \g<1>.
        template = re.sub(r"\$(\d+)", r"\\g<\1>", replace.replace("\\", "\\\\"))
    results = []
    for index, name in enumerate(names):
        stem_part, dot, ext = name.rpartition(".")
        # Skrytý súbor ako ".zshrc" nemá príponu, celý je názov.
        hidden = dot == "." and stem_part == ""
        if not dot or hidden or not ext:  # „Poznámky v2.“: bodka na konci nie je prípona
            base, ext = name, ""
        else:
            base = stem_part
        padded = str(counter_start + index).rjust(max(0, digits), "0")
        stem = (mask or "[N]").replace("[N]", base).replace("[C]", padded)
        if find:
            if regex:
                try:
                    stem = pattern.sub(template, stem)
                except (re.error, IndexError):
                    return None
            else:
                stem = stem.replace(find, replace)
        result = stem if hidden or not ext else f"{stem}.{ext}"
        if letter_case == 1:
            result = result.lower()
        elif letter_case == 2:
            result = result.upper()
        results.append(result)
    return results


def rename_steps(pairs: list[tuple[str, str]]) -> list[tuple[str, str]]:
    """Poradie premenovaní. Keď nový názov jednej položky patrí inej (napr. výmena názvov), ide sa cez dočasné názvy."""
    olds = {old.lower() for old, _ in pairs}
    if any(new.lower() in olds and new.lower() != old.lower() for old, new in pairs):
        token = uuid.uuid4().hex[:8]
        first = [(old, f".rsc-rename-{token}-{i}") for i, (old, _) in enumerate(pairs)]
        return first + [(f".rsc-rename-{token}-{i}", new) for i, (_, new) in enumerate(pairs)]
    return list(pairs)


def same_item(first: str, second: str) -> bool:
    """Dve cesty k tej istej položke (napr. názvy líšiace sa len veľkosťou písmen na disku, ktorý ju nerozlišuje).
    Odkazy sa nenasledujú."""
    try:
        a, b = os.lstat(first), os.lstat(second)
    except OSError:
        return False
    return (a.st_dev, a.st_ino) == (b.st_dev, b.st_ino) and a.st_ino != 0


def rename_undo(pairs: list[tuple[str, str]], steps: list[tuple[str, str]]) -> list[tuple[str, str]]:
    """Dočasný názov → pôvodný názov: čím sa po zlyhaní vráti to, čo ostalo pod dočasným (skrytým) názvom."""
    if len(steps) != 2 * len(pairs):
        return []
    return [(steps[i][1], old) for i, (old, _) in enumerate(pairs)]


def rename_script(steps: list[tuple[str, str]], undo: list[tuple[str, str]], quote) -> str:
    """Premenovanie na serveri: nič neprepíše (existujúci nový názov = koniec s kódom 17) a po zlyhaní vráti dočasné názvy."""
    back = " ".join(f"if [ -e {quote(t)} ] || [ -L {quote(t)} ]; then [ -e {quote(o)} ] || [ -L {quote(o)} ] || mv -- {quote(t)} {quote(o)}; fi;"
                    for t, o in undo) or ":;"
    body = " ".join(("" if a.lower() == b.lower() else f"if [ -e {quote(b)} ] || [ -L {quote(b)} ]; then undo; exit 17; fi; ")
                    + f"mv -- {quote(a)} {quote(b)} || {{ undo; exit 1; }};" for a, b in steps)
    return f"undo() {{ {back} }}; {body}"


class MultiRenameDialog(QDialog):
    """Hromadné premenovanie označených položiek: maska, nahradenie, počítadlo a náhľad výsledku.
    Voliteľne názvy podľa obsahu od AI (vlastný API kľúč); pravidlá okna sa potom použijú na ne."""
    ai_batch = Signal(int, bool, object)

    PRESETS = (
        ("Očíslovať podľa poradia", "IMG_4821.jpg → Dovolenka 01.jpg", {"mask": "Názov [C]"}),
        ("Pridať text pred názov", "správa.pdf → 2026 správa.pdf", {"mask": "Text [N]"}),
        ("Pridať text za názov", "správa.pdf → správa kópia.pdf", {"mask": "[N] text"}),
        ("Odstrániť alebo nahradiť časť názvu", "IMG_4821.jpg → Foto 4821.jpg", {"find": "IMG_", "replace": "Foto "}),
        ("Podčiarkovníky a bodky na medzery", "Moj.novy_subor.txt → Moj novy subor.txt", {"find": "[._]+", "replace": " ", "regex": True}),
        ("Nechať z názvu len číslo", "scan_0042_final.pdf → 0042.pdf", {"find": "^.*?(\\d+).*$", "replace": "$1", "regex": True}),
        ("Doplniť nulu pred jednociferné číslo", "kapitola 3.txt → kapitola 03.txt", {"find": "(?<!\\d)(\\d)(?!\\d)", "replace": "0$1", "regex": True}),
        ("Všetko malými písmenami", "FOTKA.JPG → fotka.jpg", {"letterCase": 1}),
    )

    def __init__(self, parent: QWidget, folder: str, names: list[str], existing: list[str]) -> None:
        super().__init__(parent)
        self.folder, self.names = folder, names
        # Presné názvy: položka, ktorá sa od vybranej líši len veľkosťou písmen, je iná položka a nesmie sa prepísať.
        self.others = {n.lower() for n in existing if n not in set(names)}
        self.results: list[str] = list(names)
        self.problems: list[str | None] = [None] * len(names)
        self.ai_names: dict[int, str] = {}
        self.ai_running = False
        self.ai_cancelled = False
        self.ai_confirmed = False
        self.wants_api_settings = False
        self.setWindowTitle(T("Hromadné premenovanie (%d)") % len(names))
        self.ai_batch.connect(self._ai_batch_done)
        self.resize(760, 560)

        self.mask, self.find, self.replace = QLineEdit("[N]"), QLineEdit(), QLineEdit()
        self.mask.setToolTip(T("[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová."))
        self.find.setPlaceholderText(T("text, ktorý sa má v názve nahradiť"))
        self.replace.setPlaceholderText(T("čím (prázdne = odstrániť)"))
        self.regex = QCheckBox(T("Regulárny výraz"))
        self.counter_start, self.digits = QLineEdit("1"), QLineEdit("2")
        self.counter_start.setMaximumWidth(70)
        self.digits.setMaximumWidth(50)
        self.letter_case = QComboBox()
        self.letter_case.addItems([T("Bez zmeny"), T("malé písmená"), T("VEĽKÉ PÍSMENÁ")])
        self.presets = QComboBox()
        self.presets.addItem(T("Vybrať príklad…"))
        self.preset_values: list[dict | None] = [None]
        for title, example, values in self.PRESETS:
            self._add_preset(T(title), T(example), {**values, **({"mask": T(values["mask"])} if "mask" in values else {})})
        for preset in self.user_presets():
            self._add_preset(preset["title"], str(preset.get("example", "")), preset)
        self._add_preset(T("Vrátiť pôvodné nastavenie"), T("Vyprázdni všetky polia"), {})
        self.presets.insertSeparator(self.presets.count())
        self.preset_values.append(None)
        self.presets.addItem(T("Vlastné príklady… (otvorí súbor v editore)"))
        self.presets.setItemData(self.presets.count() - 1, T("Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna."), Qt.ItemDataRole.ToolTipRole)
        self.preset_values.append("user")
        self.presets.activated.connect(self._preset_chosen)

        find_row = QHBoxLayout()
        find_row.addWidget(self.find, 1)
        find_row.addWidget(self.regex)
        counter_row = QHBoxLayout()
        counter_row.addWidget(self.counter_start)
        counter_row.addWidget(QLabel(T("číslic:")))
        counter_row.addWidget(self.digits)
        counter_row.addSpacing(12)
        counter_row.addWidget(QLabel(T("Písmená:")))
        counter_row.addWidget(self.letter_case)
        counter_row.addStretch(1)
        form = QFormLayout()
        form.setLabelAlignment(Qt.AlignmentFlag.AlignRight | Qt.AlignmentFlag.AlignVCenter)
        form.addRow(T("Príklady:"), self.presets)
        self.ai_hint = QLineEdit()
        self.ai_hint.setPlaceholderText(T("pokyny pre AI, napr. dátum na začiatok (nepovinné)"))
        self.ai_button = QPushButton()
        self.ai_button.setAutoDefault(False)
        self.ai_button.clicked.connect(self.ai_suggest)
        if is_remote(folder):
            self.ai_button.setText(T("Navrhnúť názvy cez AI"))
            self.ai_button.setEnabled(False)
            self.ai_button.setToolTip(T("AI číta len súbory na tomto počítači."))
            self.ai_hint.setEnabled(False)
        elif AIAPI.ready():
            self.ai_button.setText(T("Navrhnúť názvy cez AI"))
            self.ai_button.setToolTip(T("Obsah označených súborov sa odošle do %s; AI navrhne názvy a vy ich v tabuľke skontrolujete.")
                                      % AIAPI.endpoint_host(AIAPI.provider()))
        else:
            self.ai_button.setText(T("Navrhnúť názvy cez AI…"))
            self.ai_button.setToolTip(T("Treba vlastný API kľúč: Nastavenia → AI s kľúčom."))
        ai_row = QHBoxLayout()
        ai_row.addWidget(self.ai_hint, 1)
        ai_row.addWidget(self.ai_button)
        form.addRow(T("AI:"), ai_row)
        form.addRow(T("Maska názvu:"), self.mask)
        form.addRow(T("Hľadať:"), find_row)
        form.addRow(T("Nahradiť:"), self.replace)
        form.addRow(T("Počítadlo od:"), counter_row)
        hint = QLabel(T("[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte."))
        hint.setWordWrap(True)
        hint.setStyleSheet("color: palette(placeholder-text)")

        self.table = QTableWidget(len(names), 2)
        self.table.setHorizontalHeaderLabels([T("Pôvodný názov"), T("Nový názov")])
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.table.setSelectionMode(QAbstractItemView.SelectionMode.NoSelection)
        self.table.setAlternatingRowColors(True)
        self.table.setShowGrid(False)
        self.table.verticalHeader().hide()
        self.table.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.Stretch)
        self.table.horizontalHeader().setDefaultAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignVCenter)
        for row in range(len(names)):
            self.table.setItem(row, 0, QTableWidgetItem(names[row]))
            self.table.setItem(row, 1, QTableWidgetItem())

        self.status = QLabel()
        self.status.setTextFormat(Qt.TextFormat.PlainText)
        self.status.setStyleSheet("color: palette(placeholder-text)")
        cancel = QPushButton(T("Zrušiť"))
        cancel.setAutoDefault(False)
        cancel.clicked.connect(self.reject)
        self.rename_button = QPushButton(T("Premenovať"))
        self.rename_button.setDefault(True)
        self.rename_button.clicked.connect(self.rename)
        bottom = QHBoxLayout()
        bottom.addWidget(self.status, 1)
        bottom.addWidget(cancel)
        bottom.addWidget(self.rename_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addLayout(form)
        layout.addWidget(hint)
        layout.addWidget(self.table, 1)
        layout.addLayout(bottom)

        for field in (self.mask, self.find, self.replace, self.counter_start, self.digits):
            field.textChanged.connect(lambda _text: self.preview())
        self.regex.toggled.connect(lambda _on: self.preview())
        self.letter_case.currentIndexChanged.connect(lambda _i: self.preview())
        self.failure: str | None = None
        self.preview()

    # Príklady

    def _add_preset(self, title: str, example: str, values: dict) -> None:
        self.presets.addItem(title)
        self.presets.setItemData(self.presets.count() - 1, example, Qt.ItemDataRole.ToolTipRole)
        self.preset_values.append(values)

    @staticmethod
    def user_presets_file() -> Path:
        return config_dir() / "rename-presets.json"

    @classmethod
    def user_presets(cls) -> list[dict]:
        """Vlastné príklady používateľa: súbor JSON, ktorý si každý píše sám (rovnaký formát ako na macOS)."""
        try:
            items = json.loads(cls.user_presets_file().read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return []
        return [i for i in items if isinstance(i, dict) and isinstance(i.get("title"), str)] if isinstance(items, list) else []

    def _preset_chosen(self, index: int) -> None:
        values = self.preset_values[index] if 0 <= index < len(self.preset_values) else None
        self.presets.setCurrentIndex(0)
        if values == "user":
            path = self.user_presets_file()
            if not path.exists():
                path.parent.mkdir(parents=True, exist_ok=True)
                sample = [{"title": T("Môj príklad: dátum na začiatok"), "example": "foto.jpg → 2026-01 foto.jpg",
                           "mask": "2026-01 [N]", "find": "", "replace": "", "regex": False, "counterStart": "1",
                           "digits": "2", "letterCase": 0}]
                path.write_text(json.dumps(sample, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            open_in_editor([str(path)])
            return
        if values is None:
            return
        if not values:  # Vrátiť pôvodné nastavenie
            self.ai_names = {}
        self.mask.setText(str(values.get("mask", "[N]")))
        self.find.setText(str(values.get("find", "")))
        self.replace.setText(str(values.get("replace", "")))
        self.regex.setChecked(bool(values.get("regex", False)))
        self.counter_start.setText(str(values.get("counterStart", "1")))
        self.digits.setText(str(values.get("digits", "2")))
        case = values.get("letterCase", 0)
        self.letter_case.setCurrentIndex(min(2, max(0, case if isinstance(case, int) else 0)))

    # Náhľad

    def preview(self) -> None:
        def number(field: QLineEdit, default: int, low: int, high: int) -> int:
            text = field.text().strip()
            try:
                return min(high, max(low, int(text)))
            except ValueError:
                return default
        base = [self.ai_names.get(i, name) for i, name in enumerate(self.names)]
        results = rename_rule(base, self.mask.text(), self.find.text(), self.replace.text(), self.regex.isChecked(),
                              number(self.counter_start, 1, -10**9, 10**9), number(self.digits, 2, 1, 12),
                              self.letter_case.currentIndex())
        invalid = results is None
        self.results = list(base) if invalid else results
        counts: dict[str, int] = {}
        for name in self.results:
            counts[name.lower()] = counts.get(name.lower(), 0) + 1

        def problem(name: str) -> str | None:
            if not name or name in (".", ".."):
                return T("prázdny názov")
            if "/" in name:
                return T("lomka v názve")
            if ON_WINDOWS and not is_remote(self.folder) and (any(c in name for c in '\\:*?"<>|') or name.endswith((" ", "."))):
                return T("znak, ktorý Windows v názve nedovolí")
            if counts[name.lower()] > 1:
                return T("rovnaký názov viackrát")
            if name.lower() in self.others:
                return T("už existuje")
            return None
        self.problems = [problem(name) for name in self.results]
        red, dim = QColor("#e5484d"), self.palette().placeholderText()
        for row, name in enumerate(self.results):
            item = self.table.item(row, 1)
            item.setText(name + (f"  – {self.problems[row]}" if self.problems[row] else ""))
            item.setForeground(red if self.problems[row] else (dim if name == self.names[row] else self.palette().text()))
            self.table.item(row, 0).setForeground(dim)
        bad = sum(1 for p in self.problems if p)
        changed = sum(1 for old, new in zip(self.names, self.results) if old != new)
        if invalid:
            self.status.setText(T("Regulárny výraz nie je platný."))
        elif bad:
            self.status.setText(T("Názvy s problémom: %d – upravte pravidlá.") % bad)
        else:
            self.status.setText(T("Zmenených názvov: %d z %d.") % (changed, len(self.names)))
        self.rename_button.setEnabled(not invalid and bad == 0 and changed > 0)

    # Názvy od AI

    def ai_suggest(self) -> None:
        """Názvy podľa obsahu, po dávkach po 15 súboroch; idú do tabuľky, nič sa ešte nepremenuje."""
        if not AIAPI.ready():
            self.wants_api_settings = True
            self.reject()
            return
        if self.ai_running:
            self.ai_cancelled = True
            return
        if not self.ai_confirmed:
            box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander",
                              T("Odoslať obsah položiek (%s) do %s?") % (len(self.names), AIAPI.endpoint_host(AIAPI.provider())), parent=self)
            box.setInformativeText(T("AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte."))
            go = box.addButton(T("Odoslať"), QMessageBox.ButtonRole.AcceptRole)
            box.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
            box.exec()
            if box.clickedButton() is not go:
                return
            self.ai_confirmed = True
        self.ai_running, self.ai_cancelled = True, False
        self.ai_button.setText(T("Zastaviť"))
        provider, hint = AIAPI.provider(), self.ai_hint.text().strip()
        batches = [list(range(i, min(i + 15, len(self.names)))) for i in range(0, len(self.names), 15)]
        self.ai_found = 0

        def work() -> None:
            for number, batch in enumerate(batches):
                if self.ai_cancelled:
                    break
                names = [self.names[i] for i in batch]
                try:
                    self.ai_batch.emit(-1, True, (batch[0] + 1, batch[-1] + 1))
                    items = AIAPI.attachments([os.path.join(self.folder, n) for n in names], provider)
                    if not any(i[1] != "skipped" for i in items):
                        continue
                    text = AIAPI.send("You name files by their content for a file manager.", AIAPI.rename_prompt(names, hint),
                                      items, AIAPI.RENAME_SCHEMA, provider)
                    if self.ai_cancelled:
                        break
                    found = {batch[i]: name for i, name in AIAPI.rename_results(text, names).items()}
                    self.ai_batch.emit(number, True, found)
                except AIAPI.Failure as error:
                    self.ai_batch.emit(number, False, str(error))
                    return
                except RuntimeError:
                    return  # okno je zavreté
                except Exception as error:  # noqa: BLE001 – tlačidlo nesmie ostať na „Zastaviť“
                    self.ai_batch.emit(number, False, str(error))
                    return
            try:
                self.ai_batch.emit(len(batches), True, None)
            except RuntimeError:
                pass
        threading.Thread(target=work, daemon=True).start()

    def _ai_batch_done(self, number: int, ok: bool, result) -> None:
        if number == -1:
            self.status.setText(T("AI číta súbory %s–%s z %s…") % (result[0], result[1], len(self.names)))
            return
        if ok and isinstance(result, dict):
            self.ai_names.update(result)
            self.ai_found += len(result)
            self.preview()
            return
        self.ai_running = False
        self.ai_button.setText(T("Navrhnúť názvy cez AI"))
        self.preview()
        if not ok:
            self.status.setText(result)
        elif self.ai_cancelled:
            self.status.setText(T("Zastavené."))
        else:
            self.status.setText(T("AI navrhla názvy (%s) – skontrolujte ich v tabuľke a potom Premenovať.") % self.ai_found + " " + self.status.text())

    def reject(self) -> None:
        self.ai_cancelled = True
        super().reject()

    # Premenovanie

    def rename(self) -> None:
        pairs = [(old, new) for old, new in zip(self.names, self.results) if old != new]
        if not pairs or any(self.problems):
            return
        self.ai_cancelled = True  # ďalšie dávky sa už do AI neposielajú
        steps = rename_steps(pairs)
        self.rename_button.setEnabled(False)
        self.status.setText(T("Premenúvam…"))
        QApplication.processEvents()
        self.failure = None
        if is_remote(self.folder):
            host = split_remote(self.folder)[0]
            script = rename_script(steps, rename_undo(pairs, steps),
                                   lambda name: MainWindow._remote_arg(split_remote(child_of(self.folder, name))[1]))
            code, output = self.parent()._ssh(host, "sh -c " + shlex.quote(script))
            self.failure = None if code == 0 else T("Niektorý z nových názvov už v priečinku existuje.") if code == 17 \
                else (output or f"ssh {code}")
        else:
            for old, new in steps:
                try:
                    source, target = os.path.join(self.folder, old), os.path.join(self.folder, new)
                    # Zmena len veľkosti písmen: cieľ „existuje“ len vtedy, keď je to tá istá položka.
                    if os.path.lexists(target) and not (old.lower() == new.lower() and same_item(source, target)):
                        raise FileExistsError(new)
                    os.rename(source, target)
                except OSError as error:
                    self.failure = f"{old}: {error}"
                    for temp, original in rename_undo(pairs, steps):
                        if os.path.lexists(os.path.join(self.folder, temp)) and not os.path.lexists(os.path.join(self.folder, original)):
                            try:
                                os.rename(os.path.join(self.folder, temp), os.path.join(self.folder, original))
                            except OSError:
                                pass
                    break
        self.accept()


class SearchDialog(QDialog):
    """Hľadanie súborov podľa názvu (a obsahu) v priečinku panela a jeho podpriečinkoch."""

    LIMIT = 2000
    CONTENT_SIZE_LIMIT = 50 * 1024 * 1024
    found = Signal(int, list)

    def __init__(self, parent: QWidget, folder: str, show_hidden: bool) -> None:
        super().__init__(parent)
        self.folder, self.show_hidden = folder, show_hidden
        self.results: list[str] = []
        self.target: tuple[str, str] | None = None
        self.run = 0
        self.searching = False
        # Veľkosť a dátum z vety (AI) – platia, kým sa pole „Opíšte, čo hľadáte“ nevymaže.
        self.criteria = AIAPI.SearchCriteria()
        self.setWindowTitle(T("Hľadať súbory"))
        self.resize(720, 520)
        title = QLabel(T("Hľadať súbory"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        place = QLabel(T("V priečinku %s a jeho podpriečinkoch") % folder)
        place.setStyleSheet("color: palette(placeholder-text)")
        self.ai_row = AIFillRow(T("Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB"),
                                "You turn descriptions of files into search criteria for a file manager.",
                                AIAPI.SEARCH_SCHEMA, AIAPI.search_prompt)
        self.ai_row.apply = self._apply_ai
        self.ai_row.field.textChanged.connect(lambda text: None if text else setattr(self, "criteria", AIAPI.SearchCriteria()))
        self.field, self.content_field = QLineEdit(), QLineEdit()
        self.field.setPlaceholderText(T("časť názvu, alebo maska s * a ? (napr. *.jpg)"))
        self.content_field.setPlaceholderText(T("text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje"))
        for field in (self.field, self.content_field):
            field.setClearButtonEnabled(True)
            field.returnPressed.connect(self.search)
        self.list = QListWidget()
        self.list.setAlternatingRowColors(True)
        self.list.setTextElideMode(Qt.TextElideMode.ElideMiddle)
        self.list.itemDoubleClicked.connect(lambda _: self.go())
        self.list.itemActivated.connect(lambda _: self.go())
        self.list.currentRowChanged.connect(lambda row: self.go_button.setEnabled(row >= 0))
        self.status = QLabel(T("Napíšte, čo hľadáte, a stlačte Enter."))
        self.status.setStyleSheet("color: palette(placeholder-text)")
        close = QPushButton(T("Zavrieť"))
        close.setAutoDefault(False)
        close.clicked.connect(self.reject)
        self.go_button = QPushButton(T("Prejsť na súbor"))
        self.go_button.setAutoDefault(False)
        self.go_button.setEnabled(False)
        self.go_button.clicked.connect(self.go)
        # Všetky výsledky do panela ako zoznam (virtuálny panel) – len pre priečinok na tomto počítači.
        self.panel_button = QPushButton(T("Zobraziť v paneli"))
        self.panel_button.setAutoDefault(False)
        self.panel_button.setEnabled(False)
        self.panel_button.setToolTip(T("Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. Backspace sa vráti do priečinka."))
        self.panel_button.setVisible(not is_remote(folder))
        self.panel_button.clicked.connect(self.to_panel)
        self.virtual: tuple[str, list[str]] | None = None
        self.query_text = ""
        bottom = QHBoxLayout()
        bottom.addWidget(self.status, 1)
        bottom.addWidget(close)
        bottom.addWidget(self.panel_button)
        bottom.addWidget(self.go_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(place)
        layout.addWidget(self.ai_row)
        layout.addWidget(self.field)
        layout.addWidget(self.content_field)
        layout.addWidget(self.list, 1)
        layout.addLayout(bottom)
        self.found.connect(self._done)
        # Šípka dole z poľa prejde do výsledkov.
        for field in (self.field, self.content_field):
            down = QShortcut(QKeySequence("Down"), field, activated=self._to_results)
            down.setContext(Qt.ShortcutContext.WidgetShortcut)
        self.field.setFocus()

    def _to_results(self) -> None:
        if self.results:
            self.list.setFocus()
            if self.list.currentRow() < 0:
                self.list.setCurrentRow(0)

    def _apply_ai(self, obj: dict) -> str:
        found = AIAPI.SearchCriteria(obj)
        self.criteria = found
        self.field.setText("" if found.masks == ["*"] else " ".join(found.masks))
        self.content_field.setText(found.text)
        self.search()
        return " · ".join(p for p in (self.field.text(), f"„{found.text}“" if found.text else "", found.summary()) if p)

    @staticmethod
    def matcher(query: str):
        """Názov vyhovuje, ak obsahuje hľadaný text; s * alebo ? sa berie ako maska na celý názov."""
        needle = folded(query)
        if "*" in needle or "?" in needle:
            # Viac masiek oddelených medzerou (napr. „*.jpg *.png“ od AI): stačí jedna; token bez * a ? je časť názvu.
            tokens = needle.split()
            if len(tokens) > 1:
                parts = [(re.compile(fnmatch.translate(t)), t) for t in tokens]
                return lambda name: any((p.match(folded(name)) is not None) if "*" in t or "?" in t else t in folded(name)
                                        for p, t in parts)
            pattern = re.compile(fnmatch.translate(needle))
            return lambda name: pattern.match(folded(name)) is not None
        return lambda name: needle in folded(name)

    @classmethod
    def file_contains(cls, path: str, text: str) -> bool:
        """Obsahuje textový súbor hľadaný text? Binárne (nulový bajt na začiatku), priveľké súbory a priečinky sa preskakujú."""
        try:
            info = os.stat(path)
            if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= cls.CONTENT_SIZE_LIMIT:
                return False
            with open(path, "rb") as handle:
                data = handle.read()
        except OSError:
            return False
        if b"\0" in data[:8192]:
            return False
        return folded(text) in folded(data.decode("utf-8", "replace"))

    def search(self) -> None:
        query, content = self.field.text().strip(), self.content_field.text().strip()
        criteria = self.criteria
        if not query and not content and not criteria.is_filtered:
            return
        # Len text v obsahu (alebo len veľkosť či dátum): prehľadajú sa všetky súbory.
        query = query or "*"
        self.run += 1
        run, folder, hidden = self.run, self.folder, self.show_hidden
        self.results = []
        self.list.clear()
        self.go_button.setEnabled(False)
        self.panel_button.setEnabled(False)
        self.query_text = " ".join(p for p in (query if query != "*" else "", f"„{content}“" if content else "") if p)
        if criteria.is_filtered:
            self.query_text += (" · " if self.query_text else "") + criteria.summary()
        self.searching = True
        self.status.setText(T("Hľadám v obsahu súborov…") if content else T("Hľadám…"))

        if is_remote(folder):
            host, path = split_remote(folder)
            wild = "*" in query or "?" in query
            patterns = [t if "*" in t or "?" in t else f"*{t}*" for t in query.split()] if wild else [f"*{query}*"]
            # Relatívna cesta (domovský priečinok) dostane „./“, aby ju find nikdy nevzal ako prepínač.
            root = "." if not path else (path if path.startswith("/") else "./" + path)
            # Hľadá sa z priečinka („find .“), aby sa pravidlo o skrytých položkách netýkalo cesty k nemu.
            command = f"cd -- {shlex.quote(root)} && find . -mindepth 1"
            if not hidden:
                command += " -not -path '*/.*'"
            command += " \\( " + " -o ".join(f"-iname {shlex.quote(p)}" for p in patterns) + " \\)"
            # Veľkosť a dátum (z vety cez AI) – POSIX find: -size v bajtoch (c), -mtime v dňoch.
            now = datetime.datetime.now()
            if criteria.min_bytes > 0:
                command += f" -type f -size +{criteria.min_bytes - 1}c"
            if criteria.max_bytes > 0:
                command += f" -type f -size -{criteria.max_bytes + 1}c"
            if criteria.after is not None:
                command += f" -mtime -{max(1, math.ceil((now - criteria.after).total_seconds() / 86400))}"
            if criteria.before is not None and criteria.before < now:
                command += f" -mtime +{max(0, math.floor((now - criteria.before).total_seconds() / 86400) - 1)}"
            # Obsah hľadá grep na serveri: -I preskočí binárne súbory, -F berie text doslova.
            if content:
                command += f" -type f -exec grep -IliF -e {shlex.quote(content)} -- {{}} +"
            command += f" 2>/dev/null | head -n {self.LIMIT}"
            window = self.parent()

            def remote() -> None:
                _code, output = window._ssh(host, command, want_output=True, timeout=3600)
                self.found.emit(run, [line[2:] for line in output.split("\n") if line.startswith("./") and len(line) > 2])
            threading.Thread(target=remote, daemon=True).start()
            return

        matches = self.matcher(query)

        def local() -> None:
            found: list[str] = []
            base = os.path.normpath(folder)
            prefix = base if base.endswith(os.sep) else base + os.sep
            for where, dirs, files in os.walk(base, onerror=lambda _e: None):
                if run != self.run:
                    return
                if not hidden:
                    dirs[:] = [d for d in dirs if not d.startswith(".")]
                    files = [f for f in files if not f.startswith(".")]
                for name in (sorted(files) if criteria.is_filtered else sorted(dirs) + sorted(files)):
                    if not matches(name):
                        continue
                    full = os.path.join(where, name)
                    if criteria.is_filtered:
                        try:
                            info = os.lstat(full)
                        except OSError:
                            continue
                        if not stat.S_ISREG(info.st_mode) or not criteria.accepts(
                                info.st_size, datetime.datetime.fromtimestamp(info.st_mtime)):
                            continue
                    if content and not self.file_contains(full, content):
                        continue
                    found.append(full[len(prefix):] if full.startswith(prefix) else full)
                    if len(found) >= self.LIMIT:
                        self.found.emit(run, found)
                        return
            self.found.emit(run, found)
        threading.Thread(target=local, daemon=True).start()

    def _done(self, run: int, found: list) -> None:
        if run != self.run:
            return
        self.searching = False
        self.results = sorted(found, key=lambda p: folded(p))
        self.panel_button.setEnabled(bool(found))
        self.list.addItems(self.results)
        for row, path in enumerate(self.results):
            self.list.item(row).setToolTip(plain(path))
        if not found:
            self.status.setText(T("Nič sa nenašlo."))
        elif len(found) >= self.LIMIT:
            self.status.setText(T("Prvých %d výsledkov – spresnite hľadanie.") % self.LIMIT)
        else:
            self.status.setText(T("Nájdené: %d") % len(found))

    def to_panel(self) -> None:
        if not self.results:
            return
        self.virtual = (T("Hľadanie: %s") % self.query_text, [os.path.join(self.folder, r) for r in self.results])
        self.accept()

    def go(self) -> None:
        row = self.list.currentRow()
        if not 0 <= row < len(self.results):
            return
        relative = self.results[row]
        subfolder, name = os.path.split(relative)
        target = self.folder
        if subfolder:
            target = child_of(self.folder, subfolder)
        self.target = (target, name)
        self.accept()

    def done(self, result: int) -> None:
        self.run += 1
        super().done(result)


class Checksum:
    """Kontrolné súčty súborov (SHA-256, SHA-1, MD5, SHA-512, CRC32): výpočet, porovnanie s očakávanou hodnotou
    a overenie podľa súboru so súčtami. To isté ako Checksum v Checksums.swift na macOS."""
    ALGORITHMS = ["sha256", "sha1", "md5", "sha512", "crc32"]
    TITLES = {"sha256": "SHA-256", "sha1": "SHA-1", "md5": "MD5", "sha512": "SHA-512", "crc32": "CRC32"}
    LENGTHS = {"sha256": 64, "sha1": 40, "md5": 32, "sha512": 128, "crc32": 8}
    # Na serveri: GNU coreutils, inak BSD/macOS; CRC32 tam bežne nie je.
    REMOTE = {"sha256": ("sha256sum", "shasum -a 256"), "sha1": ("sha1sum", "shasum -a 1"),
              "md5": ("md5sum", "md5 -r"), "sha512": ("sha512sum", "shasum -a 512")}
    VIRUSTOTAL = ("sha256", "sha1", "md5")
    LIST_EXTENSIONS = ("sha256", "sha1", "md5", "sha512", "sha256sum", "sha1sum", "md5sum", "sha512sum")
    LIST_NAMES = ("sha256sums", "sha1sums", "md5sums", "sha512sums", "checksums", "checksums.txt", "sha256sums.txt")
    BSD = re.compile(r"^(?:SHA-?256|SHA-?1|MD5|SHA-?512)\s*\((.+)\)\s*=\s*([0-9A-Fa-f]+)$")
    GNU = re.compile(r"^(\\)?([0-9A-Fa-f]{8,128}) [ *](.+)$", re.DOTALL)
    # „súčet názov“ s jednou medzerou (md5 -r z BSD); len pre výstup zo servera.
    SINGLE_SPACE = re.compile(r"^([0-9A-Fa-f]{8,128}) (.+)$", re.DOTALL)
    SFV = re.compile(r"^(.+?)\s+([0-9A-Fa-f]{8})$")

    @staticmethod
    def guess(value: str) -> str | None:
        return next((name for name, size in Checksum.LENGTHS.items() if size == len(value)), None)

    @staticmethod
    def is_list_file(name: str) -> bool:
        lower = name.lower()
        return lower.rsplit(".", 1)[-1] in Checksum.LIST_EXTENSIONS + ("sfv",) and "." in lower or lower in Checksum.LIST_NAMES

    @staticmethod
    def normalize(text: str) -> str | None:
        """Súčet zo schránky alebo z poľa: bez medzier, malými písmenami, bez predpony „sha256:“; None, ak to súčet nie je."""
        value = text.strip().lower()
        head, colon, rest = value.partition(":")
        if colon and re.fullmatch(r"[a-z0-9-]+", head):
            value = rest.strip()
        return value if Checksum.guess(value) and re.fullmatch(r"[0-9a-f]+", value) else None

    @staticmethod
    def file(path: str, algorithm: str, cancelled=lambda: False) -> str | None:
        """Súčet súboru po kúskoch; None pri chybe alebo zrušení."""
        if not Checksum.regular(path):
            return None
        digest = None if algorithm == "crc32" else hashlib.new(algorithm, usedforsecurity=False)
        crc = 0
        try:
            with open(path, "rb") as handle:
                while chunk := handle.read(1 << 20):
                    if cancelled():
                        return None
                    if digest is None:
                        crc = zlib.crc32(chunk, crc)
                    else:
                        digest.update(chunk)
        except OSError:
            return None
        return f"{crc & 0xFFFFFFFF:08x}" if digest is None else digest.hexdigest()

    @staticmethod
    def unescape_name(name: str) -> str:
        """Názov z riadka so začiatočným „\\“: \\\\ → \\, \\n → nový riadok, \\r → návrat vozíka (zvyk sha256sum)."""
        return re.sub(r"\\(.?)", lambda m: {"n": "\n", "r": "\r", "\\": "\\"}.get(m.group(1), "\\" + m.group(1)), name, flags=re.DOTALL)

    @staticmethod
    def parse_list(text: str, default_name: str | None, single_space: bool = False) -> list[tuple[str, str]]:
        """(súčet, názov) z riadkov súboru so súčtami. Holý súčet bez názvu patrí súboru `default_name`."""
        result = []
        for raw in text.split("\n"):   # nie splitlines(): U+2028 v názve súboru
            line = raw.rstrip("\r").lstrip()   # medzera na konci patrí k názvu
            if not line or line.startswith(("#", ";")):
                continue
            if match := Checksum.BSD.match(line):
                result.append((match.group(2).lower(), match.group(1)))
            elif match := Checksum.GNU.match(line):
                name = match.group(3)
                result.append((match.group(2).lower(), Checksum.unescape_name(name) if match.group(1) else name))
            elif single_space and (match := Checksum.SINGLE_SPACE.match(line)):
                result.append((match.group(1).lower(), match.group(2)))
            elif (value := Checksum.normalize(line)) and default_name:
                result.append((value, default_name))
            elif match := Checksum.SFV.match(line):
                result.append((match.group(2).lower(), match.group(1)))
        # „./názov“ (zo „sha256sum ./*“ či „find . …“) je ten istý súbor ako „názov“.
        return [(h, re.sub(r"^(\./+)+", "", n)) for h, n in result if Checksum.guess(h) and re.sub(r"^(\./+)+", "", n)]

    @staticmethod
    def default_name(list_name: str) -> str | None:
        """Súbor „x.iso.sha256“ patrí súboru „x.iso“."""
        base, dot, ext = list_name.rpartition(".")
        return base if dot and base and ext.lower() in Checksum.LIST_EXTENSIONS else None

    @staticmethod
    def format(items: list[tuple[str, str]]) -> str:
        """Formát GNU (`sha256sum -c` ho prečíta): „súčet  názov“."""
        return "".join(f"{h}  {n}\n" for h, n in items)

    @staticmethod
    def remote_command(algorithm: str, directory: str, names: list[str]) -> str | None:
        tools = Checksum.REMOTE.get(algorithm)
        if not tools:
            return None
        # Súbor s názvom „-“ by nástroj čítal zo vstupu: dostane „./“. Cez „sh -c“, lebo prihlasovací shell
        # na serveri nemusí byť sh (fish, csh).
        quoted = " ".join(shlex.quote("./-" if n == "-" else n) for n in names)
        return "sh -c " + shlex.quote(f"cd -- {shlex.quote(directory)} || exit 1; if command -v {tools[0]} >/dev/null 2>&1; then "
                                      f"{tools[0]} -- {quoted}; else {tools[1]} -- {quoted}; fi")

    @staticmethod
    def safe_name(name: str) -> bool:
        """Relatívny názov bez „..“, disku, koreňa či sieťovej cesty v ktorejkoľvek časti (zo súboru so súčtami)."""
        # „./“ na začiatku odstráni už parse_list; tu sa odmietne všetko, čo by mohlo mieriť mimo priečinka.
        parts = re.split(r"[/\\]", name)
        return bool(name) and not any(p in ("", ".", "..") or ":" in p or "\0" in p for p in parts)

    @staticmethod
    def regular(path: str) -> bool:
        """Obyčajný súbor (aj cez odkaz) – nie FIFO, zariadenie či /dev/zero, ktoré by vlákno zasekli."""
        try:
            return stat.S_ISREG(os.stat(path).st_mode)
        except (OSError, ValueError):
            return False

    @staticmethod
    def virustotal_url(value: str) -> str:
        return f"https://www.virustotal.com/gui/file/{value}"


class ChecksumDialog(QDialog):
    """Kontrolné súčty označených súborov v paneli (lokálne alebo na serveri cez SSH). Jeden súbor so súčtami
    (SHA256SUMS, x.iso.sha256 …) sa rovno overí."""
    FILE_LIMIT = 5000
    computed = Signal(int, int, object)   # beh, riadok, súčet (None = nedá sa prečítať)
    finished_run = Signal(int, str)       # beh, správa
    list_loaded = Signal(str, str)        # názov, obsah

    def __init__(self, parent: QWidget, folder: str, names: list[str], directories: set[str]) -> None:
        super().__init__(parent)
        self.folder = folder
        self.remote = is_remote(folder)
        self.rows: list[dict] = []
        self.algorithm = "sha256"
        self.from_list = False
        self.run = 0
        self.running = False
        self.setWindowTitle(T("Kontrolné súčty"))
        self.resize(860, 480)
        title = QLabel(T("Kontrolné súčty"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        place = QLabel(T("V priečinku %s") % folder)
        place.setStyleSheet("color: palette(placeholder-text)")
        self.combo = QComboBox()
        for name in Checksum.ALGORITHMS:
            self.combo.addItem(Checksum.TITLES[name], name)
        self.combo.currentIndexChanged.connect(self._algorithm_changed)
        self.expected = QLineEdit()
        self.expected.setPlaceholderText(T("Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie"))
        self.expected.setClearButtonEnabled(True)
        self.expected.textChanged.connect(self._expected_changed)
        options = QHBoxLayout()
        options.addWidget(QLabel(T("Algoritmus:")))
        options.addWidget(self.combo)
        options.addSpacing(14)
        options.addWidget(QLabel(T("Porovnať s:")))
        options.addWidget(self.expected, 1)
        self.table = QTableWidget(0, 3)
        self.table.setHorizontalHeaderLabels([T("Súbor"), T("Kontrolný súčet"), T("Výsledok")])
        self.table.verticalHeader().hide()
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setAlternatingRowColors(True)
        self.table.setTextElideMode(Qt.TextElideMode.ElideMiddle)
        header = self.table.horizontalHeader()
        header.setSectionResizeMode(0, QHeaderView.ResizeMode.Interactive)
        header.setSectionResizeMode(1, QHeaderView.ResizeMode.Stretch)
        header.setSectionResizeMode(2, QHeaderView.ResizeMode.ResizeToContents)
        self.table.setColumnWidth(0, 240)
        self.table.itemSelectionChanged.connect(self.update_state)
        self.status = QLabel("")
        self.status.setStyleSheet("color: palette(placeholder-text)")

        def button(text: str, slot, tip: str = "") -> QPushButton:
            widget = QPushButton(T(text))
            widget.setAutoDefault(False)
            widget.clicked.connect(slot)
            if tip:
                widget.setToolTip(T(tip))
            return widget
        self.list_button = button("Overiť podľa súboru…", self.choose_list,
                                  "Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené")
        self.virus_button = button("Hľadať na VirusTotal", self.open_virustotal,
                                   "Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela.")
        self.copy_button = button("Kopírovať", self.copy)
        self.save_button = button("Uložiť…", self.save, "Uloží súčty do súboru, ktorý prečíta aj sha256sum -c")
        close = button("Zavrieť", self.reject)
        bottom = QHBoxLayout()
        bottom.addWidget(self.status, 1)
        for widget in (self.list_button, self.virus_button, self.copy_button, self.save_button, close):
            bottom.addWidget(widget)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(place)
        layout.addLayout(options)
        layout.addWidget(self.table, 1)
        layout.addLayout(bottom)
        self.computed.connect(self._computed)
        self.finished_run.connect(self._finished)
        self.list_loaded.connect(self._apply_list)

        if len(names) == 1 and names[0] not in directories and Checksum.is_list_file(names[0]):
            self.load_list(names[0])
        else:
            self.rows = [{"name": n, "expected": None, "actual": None, "failed": False} for n in self.expand(names, directories)]
            self._prefill_from_clipboard()
            self.compute()

    # Súbory

    def local_path(self, name: str) -> str:
        return os.path.join(self.folder, *name.split("/"))

    def inside(self, name: str) -> bool:
        """Cesta zo súboru so súčtami musí ostať v priečinku panela (aj po spojení na Windowse)."""
        try:
            folder = os.path.normcase(os.path.abspath(self.folder))
            return os.path.commonpath([folder, os.path.normcase(os.path.abspath(self.local_path(name)))]) == folder
        except ValueError:
            return False

    def expand(self, names: list[str], directories: set[str]) -> list[str]:
        """Lokálne priečinky sa prejdú aj s podpriečinkami (skryté a odkazy sa preskočia); na serveri len označené súbory."""
        result: list[str] = []
        for name in names:
            if name not in directories:
                result.append(name)
            elif not self.remote:
                found = []
                for where, dirs, files in os.walk(self.local_path(name), onerror=lambda _e: None):
                    dirs[:] = sorted(d for d in dirs if not d.startswith("."))
                    relative = os.path.relpath(where, self.folder).replace(os.sep, "/")
                    for file in files:
                        full = os.path.join(where, file)
                        if not file.startswith(".") and not os.path.islink(full) and os.path.isfile(full):
                            found.append(f"{relative}/{file}")
                    if len(result) + len(found) >= self.FILE_LIMIT:
                        break
                result += sorted(found, key=folded)
            if len(result) >= self.FILE_LIMIT:
                break
        return result[:self.FILE_LIMIT]

    # Výpočet

    def compute(self) -> None:
        self.run += 1
        run, algorithm = self.run, self.algorithm
        for row in self.rows:
            row["actual"], row["failed"] = None, False
        self.fill()
        if not self.rows:
            self.update_state()
            return
        self.running = True
        self.update_state()
        if self.remote:
            host, path = split_remote(self.folder)
            # Názov s novým riadkom by na serveri (BSD) vyrobil falošný riadok so súčtom: na server sa neposiela.
            bad = {i for i, r in enumerate(self.rows) if "\n" in r["name"] or "\r" in r["name"]}
            command = Checksum.remote_command(algorithm, path or ".", [r["name"] for i, r in enumerate(self.rows) if i not in bad])
            if len(bad) == len(self.rows):
                for index in range(len(self.rows)):
                    self.computed.emit(run, index, None)
                self.finished_run.emit(run, T("Súbory s novým riadkom v názve sa na serveri nepočítajú: %d") % len(bad))
                return
            if command is None:
                self.finished_run.emit(run, T("%s sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512.")
                                       % Checksum.TITLES[algorithm])
                return
            self.status.setText(T("Počítam na serveri…"))
            window = self.parent()

            def remote() -> None:
                code, output = window._ssh(host, command, want_output=True, timeout=6 * 3600, cancelled=lambda: run != self.run)
                found: dict[str, str] = {}
                conflicts: set[str] = set()
                for value, name in Checksum.parse_list(output, None, single_space=True):
                    if name in found or name in conflicts:   # dvakrát tým istým názvom: podstrčený riadok
                        found.pop(name, None)
                        conflicts.add(name)
                    else:
                        found[name] = value
                for index, row in enumerate(self.rows):
                    self.computed.emit(run, index, None if index in bad else found.get(row["name"]))
                note = T("Súbory s novým riadkom v názve sa na serveri nepočítajú: %d") % len(bad) if bad else ""
                self.finished_run.emit(run, T("Server neodpovedal včas.") if code == 124 else note)
            threading.Thread(target=remote, daemon=True).start()
            return
        paths = [self.local_path(r["name"]) for r in self.rows]

        def local() -> None:
            for index, path in enumerate(paths):
                if run != self.run:
                    return
                self.computed.emit(run, -1 - index, None)  # len správa o priebehu
                self.computed.emit(run, index, Checksum.file(path, algorithm, lambda: run != self.run))
            self.finished_run.emit(run, "")
        threading.Thread(target=local, daemon=True).start()

    def _computed(self, run: int, index: int, value) -> None:
        if run != self.run:
            return
        if index < 0:
            position = -1 - index
            self.status.setText(T("Počítam %d z %d…") % (position + 1, len(self.rows)) if len(self.rows) > 1 else T("Počítam…"))
            return
        if index < len(self.rows):
            self.rows[index]["actual"], self.rows[index]["failed"] = value, value is None
            self.fill_row(index)

    def _finished(self, run: int, message: str) -> None:
        if run != self.run:
            return
        self.running = False
        self.fill()
        self.update_state(message)

    def typed_expected(self) -> str | None:
        return Checksum.normalize(self.expected.text())

    def verdict(self, row: dict) -> str:
        if row["failed"]:
            return "missing"
        if row["actual"] is None:
            return "pending"
        wanted = row["expected"] or self.typed_expected()
        if not wanted:
            return "none"
        return "match" if row["actual"] == wanted else "mismatch"

    def fill(self) -> None:
        self.table.setRowCount(len(self.rows))
        for index in range(len(self.rows)):
            self.fill_row(index)

    def fill_row(self, index: int) -> None:
        row = self.rows[index]
        name = QTableWidgetItem(row["name"])
        name.setToolTip(plain(row["name"]))
        value = QTableWidgetItem(row["actual"] or ("" if row["failed"] else "…"))
        value.setFont(QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont))
        wanted = row["expected"] or self.typed_expected()
        if row["actual"]:
            value.setToolTip(row["actual"] + ("\n" + T("očakávaný: ") + wanted if wanted else ""))
        verdict = self.verdict(row)
        texts = {"match": T("✓ zhoduje sa"), "mismatch": T("✗ nezhoduje sa"),
                 "missing": T("chýba alebo sa nedá prečítať") if self.remote else T("nedá sa prečítať")}
        result = QTableWidgetItem(texts.get(verdict, ""))
        if verdict == "match":
            result.setForeground(QColor("#2e9d4a"))
        elif verdict in ("mismatch", "missing"):
            result.setForeground(QColor("#d0342c"))
        for column, item in enumerate((name, value, result)):
            self.table.setItem(index, column, item)

    def selected_rows(self) -> list[int]:
        return sorted({index.row() for index in self.table.selectionModel().selectedRows() if index.row() < len(self.rows)})

    def update_state(self, message: str = "") -> None:
        selected = self.selected_rows()
        has_values = any(r["actual"] for r in self.rows)
        self.copy_button.setEnabled(has_values)
        self.save_button.setEnabled(has_values and not self.remote)
        self.virus_button.setEnabled(self.algorithm in Checksum.VIRUSTOTAL and len(selected) == 1
                                     and bool(self.rows[selected[0]]["actual"]))
        self.combo.setEnabled(not self.from_list)
        self.list_button.setEnabled(not self.remote)
        if message:
            self.status.setText(message)
            return
        if self.running:
            return
        verdicts = [self.verdict(r) for r in self.rows]
        if "pending" in verdicts:
            return
        match, mismatch, missing = verdicts.count("match"), verdicts.count("mismatch"), verdicts.count("missing")
        if not self.rows:
            text = T("Žiadne súbory.")
        elif match + mismatch + missing == 0:
            text = T("Hotovo. Na porovnanie vložte očakávaný súčet.") if len(self.rows) == 1 else T("Hotovo, súborov: %d.") % len(self.rows)
        elif mismatch == 0 and missing == 0:
            text = T("✓ Súčet sa zhoduje.") if len(self.rows) == 1 else T("✓ Všetky súčty sa zhodujú (%d).") % match
        else:
            parts = ([T("nezhoduje sa: %d") % mismatch] if mismatch else []) + ([T("nedá sa prečítať: %d") % missing] if missing else []) \
                + ([T("zhoduje sa: %d") % match] if match else [])
            text = "✗ " + ", ".join(parts)
        self.status.setText(text)

    # Akcie

    def select_algorithm(self, name: str) -> None:
        self.algorithm = name
        self.combo.blockSignals(True)
        self.combo.setCurrentIndex(Checksum.ALGORITHMS.index(name))
        self.combo.blockSignals(False)

    def _algorithm_changed(self, index: int) -> None:
        chosen = Checksum.ALGORITHMS[index]
        if chosen != self.algorithm:
            self.algorithm = chosen
            self.compute()

    def _expected_changed(self, _text: str) -> None:
        # Vložený súčet inej dĺžky prepne algoritmus (64 znakov = SHA-256, 32 = MD5 …).
        typed = self.typed_expected()
        if not self.from_list and typed and Checksum.guess(typed) != self.algorithm:
            self.select_algorithm(Checksum.guess(typed))
            self.compute()
            return
        self.fill()
        self.update_state()

    def _prefill_from_clipboard(self) -> None:
        text = QApplication.clipboard().text()
        value = Checksum.normalize(text) if text and len(text) <= 200 else None
        # Len dlhé súčty (MD5 a dlhšie): osemmiestne číslo v schránke nie je CRC32, ktoré by niekto chcel overiť.
        if value and len(value) >= 32:
            self.expected.blockSignals(True)
            self.expected.setText(value)
            self.expected.blockSignals(False)
            self.select_algorithm(Checksum.guess(value))

    def choose_list(self) -> None:
        path, _ = QFileDialog.getOpenFileName(self, T("Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)"), self.folder)
        if not path:
            return
        if os.path.normcase(os.path.normpath(os.path.dirname(path))) != os.path.normcase(os.path.normpath(self.folder)):
            self.status.setText(T("Súbor so súčtami musí byť v priečinku panela."))
            return
        self.load_list(os.path.basename(path))

    def load_list(self, name: str) -> None:
        if self.remote:
            host, path = split_remote(self.folder)
            command = f"cd -- {shlex.quote(path or '.')} && head -c 1048576 -- {shlex.quote(name)}"
            window = self.parent()
            threading.Thread(target=lambda: self.list_loaded.emit(name, window._ssh(host, command, want_output=True)[1]),
                             daemon=True).start()
            return
        try:
            if not Checksum.regular(self.local_path(name)):  # rúra či zariadenie by okno zasekli
                raise OSError
            with open(self.local_path(name), "rb") as handle:
                data = handle.read((1 << 20) + 1)
        except OSError:
            data = b""
        if len(data) > 1 << 20:
            data = b""
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            text = data.decode("latin-1")
        self._apply_list(name, text)

    def _apply_list(self, name: str, text: str) -> None:
        items = Checksum.parse_list(text, Checksum.default_name(name))
        # Názvy s „..“ alebo absolútnou cestou nepreberáme – overujú sa len súbory v tomto priečinku.
        items = [(h, n) for h, n in items if Checksum.safe_name(n) and self.inside(n)]
        if not items:
            self.rows = []
            self.fill()
            self.update_state(T("V súbore „%s“ sa nenašli žiadne súčty.") % name)
            return
        self.from_list = True
        self.select_algorithm(Checksum.guess(items[0][0]))
        self.expected.blockSignals(True)
        self.expected.clear()
        self.expected.blockSignals(False)
        self.expected.setEnabled(False)
        self.expected.setPlaceholderText(T("Súčty sú zo súboru „%s“") % name)
        self.rows = [{"name": n, "expected": h, "actual": None, "failed": False} for h, n in items[:self.FILE_LIMIT]]
        self.compute()

    def lines_for_copy(self) -> list[tuple[str, str]]:
        chosen = self.selected_rows() or list(range(len(self.rows)))
        return [(self.rows[i]["actual"], self.rows[i]["name"]) for i in chosen if self.rows[i]["actual"]]

    def copy(self) -> None:
        lines = self.lines_for_copy()
        if not lines:
            return
        QApplication.clipboard().setText(lines[0][0] if len(lines) == 1 else Checksum.format(lines))
        self.status.setText(T("Súčet je v schránke.") if len(lines) == 1 else T("Súčty sú v schránke (%d).") % len(lines))

    def save(self) -> None:
        lines = [(r["actual"], r["name"]) for r in self.rows if r["actual"]]
        if not lines:
            return
        suggested = f"{lines[0][1].rsplit('/', 1)[-1]}.{self.algorithm}" if len(lines) == 1 else f"{self.algorithm.upper()}SUMS"
        path, _ = QFileDialog.getSaveFileName(self, T("Uložiť…"), os.path.join(self.folder, suggested))
        if not path:
            return
        try:
            with open(path, "w", encoding="utf-8", newline="\n") as handle:
                handle.write(Checksum.format(lines))
        except OSError as error:
            self.status.setText(str(error))
            return
        self.status.setText(T("Uložené do „%s“.") % os.path.basename(path))

    def open_virustotal(self) -> None:
        chosen = self.selected_rows()
        if len(chosen) == 1 and self.algorithm in Checksum.VIRUSTOTAL and self.rows[chosen[0]]["actual"]:
            open_external(Checksum.virustotal_url(self.rows[chosen[0]]["actual"]))

    def done(self, result: int) -> None:
        self.run += 1
        super().done(result)


class AI:
    """Spolupráca s AI, ktorú už používate (Claude, ChatGPT, Gemini, Copilot), bez API kľúčov: appka otvorí okno služby
    s vašou otázkou a súbory dá do schránky. Sama nič neodosiela. Plus AI agent (Claude Code, Gemini CLI, Codex, GitHub Copilot CLI)
    v termináli. To isté ako AI.swift na macOS; tie isté kľúče nastavení."""
    SERVICES = ["claude", "chatgpt", "gemini", "copilot", "custom"]
    SERVICE_TITLES = {"claude": "Claude", "chatgpt": "ChatGPT", "gemini": "Gemini", "copilot": "Copilot"}
    HOMES = {"claude": "https://claude.ai", "chatgpt": "https://chatgpt.com", "gemini": "https://gemini.google.com/app",
             "copilot": "https://copilot.microsoft.com/"}
    AGENTS = ["claude", "gemini", "codex", "copilot"]
    AGENT_TITLES = {"claude": "Claude Code", "gemini": "Gemini CLI", "codex": "Codex CLI", "copilot": "GitHub Copilot CLI"}
    AGENT_GUIDES = {"claude": "https://code.claude.com/docs/en/quickstart", "gemini": "https://github.com/google-gemini/gemini-cli",
                    "codex": "https://github.com/openai/codex",
                    "copilot": "https://docs.github.com/en/copilot/how-tos/copilot-cli/install-copilot-cli"}
    PROMPT_LIMIT = 6000
    TEXT_FILE_LIMIT = 200_000
    PRESETS = ["Zhrň obsah v niekoľkých bodoch.", "Prelož do slovenčiny.", "Skontroluj gramatiku a chyby a navrhni opravy.",
               "Popíš, čo je na obrázku.", "Vysvetli, čo robí tento kód alebo skript.",
               "Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky.", "Navrhni výstižnejšie názvy týchto súborov."]

    @staticmethod
    def show_in_menu() -> bool:
        value = Favorites.settings().value("aiShowInMenu")
        return True if value is None else (value if isinstance(value, bool) else str(value).lower() in ("true", "1"))

    @staticmethod
    def service() -> str:
        value = Prefs.text("aiService", "claude")
        return value if value in AI.SERVICES else "claude"

    @staticmethod
    def system_prompt() -> str:
        """Pokyn pre AI cez API pri otázke k súborom; odpovedá v jazyku otázky (bez otázky v jazyku appky)."""
        language = LANGUAGE_TITLES.get(LANG_CODE, "English")
        return ("You are an assistant inside Rsync Commander, a file manager. The user selected files; each attached file is "
                "preceded by a line with its name. Do what the user asks with them. Answer in the language of the user's request; "
                f"if there is no request text, answer in {language}. Use plain text or simple Markdown, no preamble.")

    @staticmethod
    def agent() -> str:
        value = Prefs.text("aiAgent", "claude")
        return value if value in AI.AGENTS else "claude"

    @staticmethod
    def custom_url() -> str:
        return Prefs.text("aiCustomURL", "").strip()

    @staticmethod
    def use_claude_app() -> bool:
        value = Favorites.settings().value("aiClaudeApp")
        return True if value is None else (value if isinstance(value, bool) else str(value).lower() in ("true", "1"))

    @staticmethod
    def title(service: str) -> str:
        if service == "custom":
            return urllib.parse.urlsplit(AI.custom_url()).hostname or T("Vlastná adresa")
        return AI.SERVICE_TITLES[service]

    @staticmethod
    def prefills(service: str) -> bool:
        # Copilot: odkaz s otázkou nemá (otvorí sa len stránka, otázka ide do schránky).
        # Gemini: ?q= Google nepopisuje, otázka preto ide pri Gemini pre istotu aj do schránky.
        return service in ("claude", "chatgpt", "gemini") or (service == "custom" and "{prompt}" in AI.custom_url())

    @staticmethod
    def claude_app_installed() -> bool:
        """Appka Claude (Windows) zaregistruje odkazy claude://; na Linuxe oficiálna appka nie je."""
        if not ON_WINDOWS:
            return False
        try:
            import winreg
            winreg.CloseKey(winreg.OpenKey(winreg.HKEY_CLASSES_ROOT, "claude"))
            return True
        except OSError:
            return False

    @staticmethod
    def url(service: str, prompt: str, desktop_app: bool) -> str | None:
        """Odkaz s otázkou; None pri nezabezpečenej vlastnej adrese alebo pridlhej otázke."""
        encoded = urllib.parse.quote(prompt, safe="")
        if len(encoded) > AI.PROMPT_LIMIT * 3:
            return None
        if service == "claude":
            return ("claude://claude.ai/new" if desktop_app else "https://claude.ai/new") + (f"?q={encoded}" if prompt else "")
        if service == "chatgpt":
            return "https://chatgpt.com/" + (f"?prompt={encoded}" if prompt else "")
        if service == "gemini":
            return "https://gemini.google.com/app" + (f"?q={encoded}" if prompt else "")
        if service == "copilot":
            return None   # Copilot nemá odkaz s otázkou: otvorí sa len stránka, otázka ide do schránky
        custom = AI.custom_url()
        return custom.replace("{prompt}", encoded) if custom.lower().startswith("https://") else None

    @staticmethod
    def text_of(path: str) -> str | None:
        try:
            # lstat: odkaz sa nenasleduje (v cudzom priečinku by „poznámka.txt“ mohla mieriť na kľúč či heslá).
            info = os.lstat(path)
            if not stat.S_ISREG(info.st_mode) or info.st_size > AI.TEXT_FILE_LIMIT:
                return None
            with open(path, "rb") as handle:
                data = handle.read(AI.TEXT_FILE_LIMIT + 1)
            if b"\0" in data[:8192]:
                return None
            return data.decode("utf-8")
        except (OSError, UnicodeDecodeError):
            return None

    @staticmethod
    def inline_text(paths: list[str]) -> str | None:
        """Obsah všetkých súborov ako text pre otázku, ak sú všetky textové a spolu sa zmestia; inak None."""
        parts, total = [], 0
        for path in paths:
            text = AI.text_of(path)
            if text is None:
                return None
            total += len(text)
            if total > AI.PROMPT_LIMIT:
                return None
            parts.append(f"--- {os.path.basename(path)} ---\n{text}")
        return "\n\n".join(parts) if parts else None

    @staticmethod
    def compose(prompt: str, inline: str | None) -> str:
        if not inline:
            return prompt
        return f"{prompt}\n\n{inline}" if prompt else inline

    @staticmethod
    def copy_files(paths: list[str]) -> None:
        """Súbory do schránky ako v správcovi súborov; jeden obrázok aj ako obrázok – ten vloží každý prehliadač."""
        from PySide6.QtGui import QImage
        data = QMimeData()
        data.setUrls([QUrl.fromLocalFile(p) for p in paths])
        data.setData("x-special/gnome-copied-files", ("copy\n" + "\n".join(QUrl.fromLocalFile(p).toString() for p in paths)).encode())
        if len(paths) == 1 and is_image(paths[0]):
            image = QImage(paths[0])
            if not image.isNull():
                data.setImageData(image)
        QApplication.clipboard().setMimeData(data)

    @staticmethod
    def agent_command(agent: str, folder: str) -> list[str]:
        """Príkaz pre terminál: agent cez prihlasovací shell (aby ho našiel v PATH), keď chýba, napíše kde ho
        zohnať; potom ostane shell v priečinku. Na Windowse cmd v priečinku."""
        missing = T("%s nie je nainštalovaný. Návod: %s") % (AI.AGENT_TITLES[agent], AI.AGENT_GUIDES[agent])
        if ON_WINDOWS:
            # Celá cesta nájdená mimo otvoreného priečinka: cmd by inak spustil podstrčený claude.exe z neho.
            found = AI.windows_agent(agent)
            # Premenná aj priamo v príkaze: Windows Terminal nemusí zdediť prostredie appky (npm shim spúšťa „node“).
            # Príkaz pre cmd ide ako samostatné argumenty bez vlastných úvodzoviek: list2cmdline potom uzavrie do úvodzoviek
            # len cestu s medzerou (cmd nepozná \" ). Cesta či priečinok so znakmi & | < > ^ % " alebo novým riadkom
            # by cmd rozdelili na viac príkazov, preto sa nespustia.
            unsafe = re.compile(r'[&|<>^%";\r\n]')
            prefix = ["cmd.exe", "/k", "set", "NoDefaultCurrentDirectoryInExePath=1", "&&"]
            if found and not unsafe.search(found) and not unsafe.search(folder or ""):
                return prefix + [found]
            if found and not unsafe.search(found):
                text = T("AI agent sa spúšťa v priečinku na tomto počítači")
            else:
                text = missing
            return prefix + ["echo"] + re.sub(r'[&|<>^%"\r\n]', "", text).split()
        inner = (f"cd -- {shlex.quote(folder)} || exit 1; if command -v {agent} >/dev/null 2>&1; then {agent}; "
                 f"else printf '%s\\n' {shlex.quote(missing)}; fi; exec \"${{SHELL:-sh}}\" -l")
        return [os.environ.get("SHELL") or "/bin/sh", "-l", "-c", inner]

    @staticmethod
    def agent_command_powershell(agent: str) -> list[str]:
        """Agent v PowerShelli (Windows): celá nájdená cesta, nikdy text od používateľa."""
        found = AI.windows_agent(agent)
        if found:
            return [POWERSHELL, "-NoExit", "-Command", "& '" + found.replace("'", "''") + "'"]
        missing = T("%s nie je nainštalovaný. Návod: %s") % (AI.AGENT_TITLES[agent], AI.AGENT_GUIDES[agent])
        return [POWERSHELL, "-NoExit", "-Command", "Write-Host '" + missing.replace("'", "''") + "'"]

    @staticmethod
    def windows_agent(agent: str) -> str | None:
        """Agent na Windowse: len absolútne priečinky z PATH a ~/.local/bin, nikdy aktuálny priečinok."""
        folders = [Path.home() / ".local" / "bin"] + [Path(p) for p in os.environ.get("PATH", "").split(os.pathsep)
                                                       if p.strip() and os.path.isabs(p.strip())]
        extensions = [e for e in os.environ.get("PATHEXT", ".COM;.EXE;.BAT;.CMD").lower().split(";") if e]
        for folder in folders:
            for extension in extensions:
                candidate = folder / f"{agent}{extension}"
                if candidate.is_file():
                    return str(candidate)
        return None

    @staticmethod
    def locate(agent: str) -> str | None:
        if ON_WINDOWS:
            return AI.windows_agent(agent)
        try:
            done = subprocess.run([os.environ.get("SHELL") or "/bin/sh", "-l", "-c", f"command -v {agent}"],
                                  capture_output=True, text=True, timeout=8, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            return None
        line = (done.stdout.strip().splitlines() or [""])[-1]
        return line if done.returncode == 0 and line.startswith("/") else None


class AskAIDialog(QDialog):
    """Okno „Spýtať sa AI“: služba, hotová alebo vlastná otázka, obsah textových súborov priamo v otázke."""

    def __init__(self, parent: QWidget, paths: list[str]) -> None:
        super().__init__(parent)
        self.paths = paths
        self.inline = AI.inline_text(paths)
        self.wants_settings = False
        self.wants_api_settings = False
        self.setWindowTitle(T("Spýtať sa AI"))
        self.resize(580, 440)
        title = QLabel(T("Spýtať sa AI"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        names = [os.path.basename(p) for p in paths]
        summary = QLabel(names[0] if len(names) == 1 else
                         T("Súbory (%d): %s%s") % (len(names), ", ".join(names[:4]), " …" if len(names) > 4 else ""))
        summary.setStyleSheet("color: palette(placeholder-text)")
        self.service = QComboBox()
        for name in AI.SERVICES:
            if name != "custom" or AI.custom_url():
                self.service.addItem(AI.title(name), name)
        # Odpoveď priamo v appke cez vlastný API kľúč; kým nie je nastavená, položka vedie do Nastavení.
        self.service.insertSeparator(self.service.count())
        ready = AIAPI.ready()
        self.service.addItem(T("Odpoveď tu – %s (API)") % AIAPI.short(AIAPI.provider()) if ready else T("Odpoveď priamo tu (API kľúč)…"),
                             "api" if ready else "api-setup")
        self.items: list | None = None
        current = "api" if ready and Prefs.flag("aiAnswerHere") else AI.service()
        self.service.setCurrentIndex(max(0, self.service.findData(current)))
        self.service.currentIndexChanged.connect(self.update_hint)
        # Do Nastavení len po vedomom výbere položky, nie keď cez ňu prejde koliesko myši či šípka.
        self.service.activated.connect(lambda _i: self.open_api_setup() if self.service.currentData() == "api-setup" else None)
        self.app_box = QCheckBox(T("Otvoriť v appke Claude"))
        self.app_box.setChecked(AI.use_claude_app())
        self.app_box.toggled.connect(self.update_hint)
        service_row = QHBoxLayout()
        service_row.addWidget(QLabel(T("Služba:")))
        service_row.addWidget(self.service)
        service_row.addWidget(self.app_box)
        service_row.addStretch(1)
        self.preset = QComboBox()
        self.preset.addItem(T("Hotová otázka…"))
        self.preset.addItems([T(p) for p in AI.PRESETS])
        self.preset.activated.connect(self._preset_chosen)
        self.prompt = QPlainTextEdit()
        self.prompt.textChanged.connect(self.update_hint)
        self.inline_box = QCheckBox(T("Vložiť obsah textových súborov priamo do otázky"))
        self.inline_box.setChecked(self.inline is not None)
        self.inline_box.setVisible(self.inline is not None)
        self.inline_box.toggled.connect(self.update_hint)
        self.hint = QLabel("")
        self.hint.setTextFormat(Qt.TextFormat.PlainText)
        self.hint.setWordWrap(True)
        self.hint.setStyleSheet("color: palette(placeholder-text)")
        settings = QPushButton(T("Nastavenia AI…"))
        settings.setAutoDefault(False)
        settings.clicked.connect(self._settings)
        cancel = QPushButton(T("Zrušiť"))
        cancel.setAutoDefault(False)
        cancel.clicked.connect(self.reject)
        self.go_button = QPushButton()
        self.go_button.setDefault(True)
        self.go_button.clicked.connect(self.go)
        bottom = QHBoxLayout()
        bottom.addWidget(settings)
        bottom.addStretch(1)
        bottom.addWidget(cancel)
        bottom.addWidget(self.go_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(summary)
        layout.addLayout(service_row)
        layout.addSpacing(6)
        layout.addWidget(QLabel(T("Čo má AI so súbormi urobiť?")))
        layout.addWidget(self.preset)
        layout.addWidget(self.prompt, 1)
        layout.addWidget(self.inline_box)
        layout.addWidget(self.hint)
        layout.addLayout(bottom)
        QShortcut(QKeySequence("Ctrl+Return"), self, activated=self.go)
        self.prompt.setFocus()
        self.update_hint()

    def chosen(self) -> str:
        return self.service.currentData() or "claude"

    def uses_app(self) -> bool:
        return self.chosen() == "claude" and AI.claude_app_installed() and self.app_box.isChecked()

    def full_prompt(self) -> str:
        return AI.compose(self.prompt.toPlainText().strip(), self.inline if self.inline_box.isChecked() else None)

    def via_link(self) -> bool:
        return AI.prefills(self.chosen()) and AI.url(self.chosen(), self.full_prompt(), self.uses_app()) is not None

    def _preset_chosen(self, index: int) -> None:
        if index > 0:
            self.prompt.setPlainText(T(AI.PRESETS[index - 1]))
            self.preset.setCurrentIndex(0)

    def _settings(self) -> None:
        self.wants_settings = True
        self.reject()

    def is_api(self) -> bool:
        return self.service.currentData() == "api"

    def api_items(self) -> list:
        if self.items is None:
            self.items = AIAPI.attachments(self.paths, AIAPI.provider())
        return self.items

    def open_api_setup(self) -> None:
        self.wants_api_settings = True
        self.reject()

    def update_hint(self, *_args) -> None:
        self.emphasize(False)
        if self.service.currentData() == "api-setup":
            self.go_button.setText(T("Nastavenia…"))
            self.hint.setText("")
            return
        if self.is_api():
            self.app_box.setVisible(False)
            self.inline_box.setVisible(False)
            self.go_button.setText(T("Odoslať"))
            self.hint.setText(AIAPI.summary(self.api_items(), AIAPI.provider()) + " " + T("Odpoveď sa ukáže v novom okne."))
            return
        self.inline_box.setVisible(self.inline is not None)
        service = self.chosen()
        self.app_box.setVisible(service == "claude" and AI.claude_app_installed())
        name = self.service.currentText()
        self.go_button.setText(T("Otvoriť %s") % name)
        inlined = self.inline_box.isChecked() and self.inline is not None
        if self.via_link():
            text = (T("Otvorí sa %s s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.") if inlined
                    else T("Otvorí sa %s s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.")) % name
        elif not self.full_prompt():
            text = T("Otvorí sa %s. Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.") % name
        else:
            text = (T("Otázka je na odkaz pridlhá.") if AI.prefills(service) else T("%s nevie prevziať otázku z odkazu.") % name) + " " + \
                (T("Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).") if inlined
                 else T("Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela."))
        # Kde treba niečo vložiť (⌘V) či pretiahnuť, je pokyn červený a tučný – inak si ho ľudia nevšimnú.
        self.emphasize(not (self.via_link() and inlined))
        self.hint.setText(text.replace("⌘V", "Ctrl+V") if sys.platform != "darwin" else text)

    def emphasize(self, on: bool) -> None:
        self.hint.setStyleSheet("color: #d93a3a; font-weight: bold;" if on else "color: palette(placeholder-text)")

    def go(self) -> None:
        if self.service.currentData() == "api-setup":
            self.open_api_setup()
            return
        Prefs.set("aiAnswerHere", self.is_api())
        if self.is_api():
            question = self.prompt.toPlainText().strip()
            items = self.api_items()
            self.accept()
            dialog = AIAnswerDialog(self.parent(), question, items, os.path.dirname(self.paths[0]) if self.paths else str(Path.home()))
            dialog.start(AI.system_prompt(), question or "Describe these files briefly.", items)
            return
        service = self.chosen()
        Prefs.set("aiService", service)
        if service == "claude" and AI.claude_app_installed():
            Prefs.set("aiClaudeApp", self.app_box.isChecked())
        text = self.full_prompt()
        inlined = self.inline_box.isChecked() and self.inline is not None
        if self.via_link():
            target = AI.url(service, text, self.uses_app())
            if not inlined:
                AI.copy_files(self.paths)
            elif service == "gemini":
                QApplication.clipboard().setText(text)
        else:
            if service == "custom":
                target = AI.custom_url().replace("{prompt}", "") if AI.custom_url().lower().startswith("https://") else None
            else:
                target = "claude://claude.ai/new" if self.uses_app() else AI.HOMES[service]
            if text:
                QApplication.clipboard().setText(text)
            else:
                AI.copy_files(self.paths)
        self.accept()
        if target:
            open_external(target)


def first_sentence(text: str) -> str:
    """Prvá veta: po „.“, „!“, „?“ alebo „…“, za ktorými ide medzera a veľké písmeno – nie po skratke (napr., e.g. …)."""
    abbreviations = {"napr", "např", "np", "e.g", "i.e", "ex", "z.B", "resp", "tj", "t.j", "p.ej", "cf", "vs"}
    for match in re.finditer(r"([.!?…]) (?=[^\W\d_])", text):
        index = match.start()
        if not text[index + 2].isupper():
            continue
        start = index
        while start > 0 and not text[start - 1].isspace() and text[start - 1] != "(":
            start -= 1
        if match.group(1) != "." or text[start:index] not in abbreviations:
            return text[:index + 1]
    return text


class CollapsibleNote(QWidget):
    """Dlhá poznámka v Nastaveniach: prvá veta a „Viac…“, ktoré rozbalí celý text („Menej“ ho zbalí)."""

    def __init__(self, text: str) -> None:
        super().__init__()
        self.full = text
        self.short = first_sentence(text)
        self.expanded = False
        layout = QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(1)
        self.label = QLabel(self.short)
        self.label.setTextFormat(Qt.TextFormat.PlainText)
        self.label.setWordWrap(True)
        self.label.setStyleSheet("color: palette(placeholder-text)")
        layout.addWidget(self.label)
        self.toggle = QLabel()
        self.toggle.setTextFormat(Qt.TextFormat.RichText)   # inak by sa ukázal doslovný text <a href…>
        self.toggle.setTextInteractionFlags(Qt.TextInteractionFlag.LinksAccessibleByMouse)
        self.toggle.linkActivated.connect(lambda _link: self.flip())
        self.toggle.setVisible(self.short != self.full)
        layout.addWidget(self.toggle)
        self._show()

    def _show(self) -> None:
        self.label.setText(self.full if self.expanded else self.short)
        self.toggle.setText(f'<a href="#">{html.escape(T("Menej") if self.expanded else T("Viac…"))}</a>')

    def flip(self) -> None:
        self.expanded = not self.expanded
        self._show()


class AISettingsTab(QWidget):
    """Karta AI v Nastaveniach: čo AI v appke robí, ako na to, odkazy a AI agent v termináli."""
    located = Signal(str, object)

    def __init__(self) -> None:
        super().__init__()
        paste = "Ctrl+V" if sys.platform != "darwin" else "⌘V"

        def note(text: str) -> QLabel:
            label = QLabel(text.replace("⌘V", paste))
            label.setWordWrap(True)
            label.setStyleSheet("color: palette(placeholder-text)")
            return label

        def heading(text: str) -> QLabel:
            label = QLabel(text)
            font = label.font()
            font.setBold(True)
            label.setFont(font)
            return label

        def links(items: list[tuple[str, str]]) -> QLabel:
            label = QLabel("  ·  ".join(f'<a href="{html.escape(url)}">{html.escape(title)}</a>' for title, url in items))
            label.setTextFormat(Qt.TextFormat.RichText)
            label.setTextInteractionFlags(Qt.TextInteractionFlag.LinksAccessibleByMouse)
            label.linkActivated.connect(open_external)
            return label

        self.show_box = QCheckBox(T("Zobrazovať AI v menu po pravom kliku"))
        self.show_box.setChecked(AI.show_in_menu())
        self.show_box.clicked.connect(lambda on: Prefs.set("aiShowInMenu", bool(on)))
        self.service = QComboBox()
        for name in AI.SERVICES:
            self.service.addItem(T("Vlastná adresa") if name == "custom" else AI.SERVICE_TITLES[name], name)
        self.service.setCurrentIndex(max(0, self.service.findData(AI.service())))
        self.service.activated.connect(lambda _i: Prefs.set("aiService", self.service.currentData()))
        self.custom = QLineEdit(AI.custom_url())
        self.custom.setPlaceholderText("https://…/?q={prompt}")
        self.custom.textChanged.connect(lambda text: Prefs.set("aiCustomURL", text.strip()))
        self.app_box = QCheckBox(T("Claude otvárať v appke Claude (ak je nainštalovaná)"))
        self.app_box.setChecked(AI.use_claude_app())
        self.app_box.setVisible(ON_WINDOWS)
        self.app_box.setEnabled(AI.claude_app_installed())
        self.app_box.clicked.connect(lambda on: Prefs.set("aiClaudeApp", bool(on)))
        self.agent = QComboBox()
        for name in AI.AGENTS:
            self.agent.addItem(AI.AGENT_TITLES[name], name)
        self.agent.setCurrentIndex(max(0, self.agent.findData(AI.agent())))
        self.agent.activated.connect(self._agent_chosen)
        self.agent_status = QLabel("")
        self.agent_link = QLabel("")
        self.agent_link.setTextFormat(Qt.TextFormat.RichText)
        self.agent_link.setTextInteractionFlags(Qt.TextInteractionFlag.LinksAccessibleByMouse)
        self.agent_link.linkActivated.connect(open_external)
        self.located.connect(self._located)

        form = QFormLayout()
        form.addRow(T("Predvolená služba:"), self.service)
        form.addRow(T("Vlastná adresa:"), self.custom)
        agent_form = QFormLayout()
        agent_form.addRow(T("Agent:"), self.agent)
        self.terminal = QComboBox()
        for terminal_id, title in Terminals.installed():
            self.terminal.addItem(T(title), terminal_id)
        self.terminal.setCurrentIndex(max(0, self.terminal.findData(Terminals.chosen())))
        self.terminal.setToolTip(T("V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“."))
        self.terminal.activated.connect(lambda _i: Prefs.set("terminalApp", self.terminal.currentData() or ""))
        agent_form.addRow(T("Terminál:"), self.terminal)
        status_row = QHBoxLayout()
        status_row.addWidget(self.agent_status)
        status_row.addWidget(self.agent_link)
        status_row.addStretch(1)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 16, 18, 16)
        layout.setSpacing(9)
        layout.addWidget(heading(T("AI v prehliadači")))
        layout.addWidget(CollapsibleNote(T("Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT, Gemini alebo Copilot. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI.").replace("⌘V", paste)))
        layout.addWidget(CollapsibleNote(T("Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby.")))
        layout.addWidget(self.show_box)
        layout.addLayout(form)
        layout.addWidget(note(T("Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky.")))
        layout.addWidget(self.app_box)
        layout.addWidget(links([("claude.ai", "https://claude.ai"), ("chatgpt.com", "https://chatgpt.com"),
                                ("gemini.google.com", "https://gemini.google.com"),
                                ("copilot.microsoft.com", "https://copilot.microsoft.com")]
                               + ([(T("Appka Claude"), "https://claude.ai/download")] if ON_WINDOWS else [])))
        layout.addSpacing(10)
        layout.addWidget(heading(T("AI agent v Termináli")))
        layout.addLayout(agent_form)
        layout.addLayout(status_row)
        layout.addWidget(CollapsibleNote(T("AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo Nástroje → Otvoriť AI agenta v tomto priečinku). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API.")))
        layout.addSpacing(10)
        layout.addWidget(CollapsibleNote(T("Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT).")))
        layout.addStretch(1)
        self._agent_chosen()

    def _agent_chosen(self, _index: int = 0) -> None:
        agent = self.agent.currentData()
        Prefs.set("aiAgent", agent)
        self.agent_status.setText(T("Hľadám…"))
        self.agent_status.setStyleSheet("color: palette(placeholder-text)")
        self.agent_link.setText(f'<a href="{AI.AGENT_GUIDES[agent]}">{html.escape(T("Návod na inštaláciu"))}</a>')
        threading.Thread(target=lambda: self.located.emit(agent, AI.locate(agent)), daemon=True).start()

    def _located(self, agent: str, path) -> None:
        if agent != self.agent.currentData():
            return
        if path:
            self.agent_status.setText(T("✓ Nainštalovaný: %s") % path)
            self.agent_status.setStyleSheet("color: #2e9d4a")
            self.agent_link.setText(f'<a href="{AI.AGENT_GUIDES[agent]}">{html.escape(T("Dokumentácia"))}</a>')
        else:
            self.agent_status.setText(T("Nie je nainštalovaný."))
            self.agent_status.setStyleSheet("color: #c77700")


class MCPSettingsTab(QWidget):
    """Karta MCP v Nastaveniach: Rsync Commander ako nástroj pre Claude Desktop, Claude Code a iné aplikácie (rscc mcp)."""

    def __init__(self) -> None:
        super().__init__()

        def note(text: str) -> QLabel:
            label = QLabel(text)
            label.setWordWrap(True)
            label.setStyleSheet("color: palette(placeholder-text)")
            return label

        def heading(text: str) -> QLabel:
            label = QLabel(text)
            font = label.font()
            font.setBold(True)
            label.setFont(font)
            return label

        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 16, 18, 16)
        layout.setSpacing(9)
        # Claude Desktop, Claude Code a iné aplikácie s MCP: rscc mcp ako ich nástroj (ako na macOS).
        layout.addWidget(heading(T("Rsync Commander ako nástroj pre AI (MCP)")))
        layout.addWidget(CollapsibleNote(T("Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z peňaženky systému.")))
        # Príklady po jednom na riadok: „Príklady: „…“ · „…““ → nadpis a odrážky (platí pre každý jazyk).
        items = T("Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“").split(" · ")
        title, _colon, items[0] = items[0].partition(":")
        layout.addSpacing(8)
        layout.addWidget(heading(title.strip() + ":"))
        for item in items:
            line = QLabel("•  " + item.strip())
            line.setTextFormat(Qt.TextFormat.PlainText)
            line.setWordWrap(True)
            layout.addWidget(line)
        layout.addSpacing(8)
        code_button = QPushButton(T("Skopírovať príkaz pre Claude Code"))
        code_button.clicked.connect(self._copy_mcp_code)
        desktop_button = QPushButton(T("Skopírovať nastavenie pre Claude Desktop"))
        desktop_button.clicked.connect(self._copy_mcp_desktop)
        for button in (code_button, desktop_button):
            row = QHBoxLayout()
            row.addWidget(button)
            row.addStretch(1)
            layout.addLayout(row)
        self.mcp_status = note("")
        layout.addWidget(self.mcp_status)
        layout.addStretch(1)

    @staticmethod
    def mcp_command() -> list[str] | None:
        """Ako spustiť rscc mcp: rscc.exe vedľa appky (Windows), rscc v PATH, inak rscc.py vedľa okna."""
        if ON_WINDOWS and getattr(sys, "frozen", False):
            exe = Path(sys.executable).with_name("rscc.exe")
            return [str(exe), "mcp"] if exe.is_file() else None
        found = shutil.which("rscc")
        if found:
            return [found, "mcp"]
        script = Path(__file__).resolve().with_name("rscc.py")
        return [sys.executable, str(script), "mcp"] if script.is_file() else None

    def _mcp_copied(self, text: str, done: str) -> None:
        QApplication.clipboard().setText(text)
        self.mcp_status.setText(done)
        self.mcp_status.setStyleSheet("color: #2e9d4a")

    def _mcp_missing(self) -> None:
        self.mcp_status.setText(T("Príkaz rscc sa nenašiel – nainštalujte balík rsync-commander-cli."))
        self.mcp_status.setStyleSheet("color: #c77700")

    def _copy_mcp_code(self) -> None:
        command = self.mcp_command()
        if not command:
            self._mcp_missing()
            return
        joined = subprocess.list2cmdline(command) if ON_WINDOWS else shlex.join(command)
        self._mcp_copied("claude mcp add rsync-commander -- " + joined,
                         T("✓ Skopírované. Vložte príkaz do terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera."))

    def _copy_mcp_desktop(self) -> None:
        command = self.mcp_command()
        if not command:
            self._mcp_missing()
            return
        entry = {"mcpServers": {"rsync-commander": {"command": command[0], "args": command[1:]}}}
        self._mcp_copied(json.dumps(entry, indent=2, ensure_ascii=False),
                         T("✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte."))


class Terminals:
    """Terminál pre AI agenta a „Otvoriť Terminál v tomto priečinku“ (Nastavenia → AI). Kľúč terminalApp ako na macOS;
    prázdny = automaticky (prvý nainštalovaný v poradí nižšie)."""
    # (id, názov, prepínač priečinka, prepínač pred príkazom). Prepínač končiaci „=“ dostane priečinok v tom istom argumente.
    LINUX = (("konsole", "Konsole", ["--workdir"], ["-e"]),
             ("gnome-terminal", "GNOME Terminal", ["--working-directory"], ["--"]),
             ("kgx", "GNOME Console", ["--working-directory"], ["--"]),
             ("xfce4-terminal", "Xfce Terminal", ["--working-directory"], ["-x"]),
             ("terminator", "Terminator", ["--working-directory"], ["-x"]),
             ("ghostty", "Ghostty", ["--working-directory="], ["-e"]),
             ("wezterm", "WezTerm", ["start", "--cwd"], ["--"]),
             ("kitty", "kitty", ["--directory"], []),
             ("alacritty", "Alacritty", ["--working-directory"], ["-e"]),
             ("foot", "foot", ["--working-directory="], []),
             ("x-terminal-emulator", "x-terminal-emulator", [], ["-e"]),
             ("xterm", "XTerm", [], ["-e"]))
    WINDOWS = (("wt", "Windows Terminal"), ("powershell", "PowerShell"), ("cmd", "Príkazový riadok (cmd)"))

    @staticmethod
    def installed() -> list[tuple[str, str]]:
        if ON_WINDOWS:
            return [(i, t) for i, t in Terminals.WINDOWS if i != "wt" or AI.windows_agent("wt")]
        return [(i, t) for i, t, _h, _r in Terminals.LINUX if shutil.which(i)]

    @staticmethod
    def chosen() -> str | None:
        """Zvolený terminál, ak je nainštalovaný; inak prvý nainštalovaný (None = žiadny)."""
        available = [i for i, _t in Terminals.installed()]
        wanted = Prefs.text("terminalApp", "")
        return wanted if wanted in available else (available[0] if available else None)

    @staticmethod
    def linux_arguments(terminal: str, folder: str | None, command: list[str] | None) -> list[str]:
        _id, _title, here, run = next(t for t in Terminals.LINUX if t[0] == terminal)
        arguments = [terminal]
        if here and folder:
            arguments += here[:-1] + [here[-1] + folder] if here[-1].endswith("=") else here + [folder]
        if command:
            arguments += run + command
        return arguments

    @staticmethod
    def open(folder: str | None, command: list[str] | None = None) -> bool:
        """Nové okno terminálu v priečinku `folder` (alebo v domovskom), voliteľne s príkazom. False = žiadny terminál."""
        terminal = Terminals.chosen()
        if not terminal:
            return False
        if ON_WINDOWS:
            new_console = 0x00000010  # CREATE_NEW_CONSOLE
            cwd = folder or str(Path.home())
            if terminal == "wt":
                subprocess.Popen([AI.windows_agent("wt") or "wt", "-d", "."] + (command or []), cwd=cwd)  # noqa: S603
            elif command:
                subprocess.Popen(command, cwd=cwd, creationflags=new_console)  # noqa: S603
            elif terminal == "powershell":
                subprocess.Popen([POWERSHELL, "-NoExit"], cwd=cwd, creationflags=new_console)  # noqa: S603
            else:
                subprocess.Popen([os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "cmd.exe")], cwd=cwd,
                                 creationflags=new_console)  # noqa: S603
            return True
        subprocess.Popen(Terminals.linux_arguments(terminal, folder, command), cwd=folder or str(Path.home()), start_new_session=True)
        return True


class AIAPI:
    """AI priamo v appke cez vlastný API kľúč (Claude, OpenAI, Gemini alebo vlastný server s rozhraním ako OpenAI,
    napr. Ollama či LM Studio). Predvolene vypnuté; kľúč je v peňaženke systému (secret-tool) alebo v Správcovi
    poverení Windowsu. Pred odoslaním appka vždy ukáže, čo a kam pôjde. To isté ako AIAPI.swift na macOS."""
    PROVIDERS = ["anthropic", "openai", "gemini", "custom"]
    TITLES = {"anthropic": "Claude (Anthropic)", "openai": "OpenAI", "gemini": "Gemini (Google)"}
    SHORT = {"anthropic": "Claude", "openai": "OpenAI", "gemini": "Gemini"}
    DEFAULT_MODELS = {"anthropic": "claude-opus-5-5"}
    KEY_PAGES = {"anthropic": "https://platform.claude.com/settings/keys", "openai": "https://platform.openai.com/api-keys",
                 "gemini": "https://aistudio.google.com/apikey", "custom": "https://ollama.com/download"}
    HOSTS = {"anthropic": "api.anthropic.com", "openai": "api.openai.com", "gemini": "generativelanguage.googleapis.com"}
    TEXT_LIMIT = 200_000
    PDF_LIMIT = 20_000_000
    TOTAL_LIMIT = 30_000_000
    IMAGE_SIDE = 1568

    class Failure(Exception):
        pass

    # Nastavenia (rovnaké kľúče ako na macOS)

    @staticmethod
    def enabled() -> bool:
        return Prefs.flag("aiApiEnabled")

    @staticmethod
    def provider() -> str:
        value = Prefs.text("aiApiProvider", "anthropic")
        return value if value in AIAPI.PROVIDERS else "anthropic"

    @staticmethod
    def title(provider: str) -> str:
        return AIAPI.TITLES.get(provider) or T("Vlastný server (Ollama, LM Studio …)")

    @staticmethod
    def short(provider: str) -> str:
        return AIAPI.SHORT.get(provider) or (urllib.parse.urlsplit(AIAPI.custom_base()).hostname or T("vlastný server"))

    @staticmethod
    def model(provider: str) -> str:
        return Prefs.text(f"aiApiModel.{provider}", "").strip() or AIAPI.DEFAULT_MODELS.get(provider, "")

    @staticmethod
    def custom_base() -> str:
        return Prefs.text("aiApiBaseURL", "").strip() or "http://localhost:11434/v1"

    @staticmethod
    def needs_key(provider: str) -> bool:
        return provider != "custom"

    @staticmethod
    def key_account(provider: str) -> str:
        return f"ai-api:{provider}"

    @staticmethod
    def key(provider: str) -> str | None:
        return Secrets.get(AIAPI.key_account(provider))

    @staticmethod
    def ready() -> bool:
        provider = AIAPI.provider()
        return AIAPI.enabled() and bool(AIAPI.model(provider)) and (not AIAPI.needs_key(provider) or AIAPI.key(provider) is not None)

    @staticmethod
    def base_allowed(text: str) -> bool:
        """https kamkoľvek, http len na tento počítač alebo do miestnej siete (kľúč ani súbory nesmú ísť otvorene von)."""
        parts = urllib.parse.urlsplit(text)
        scheme, host = parts.scheme.lower(), (parts.hostname or "").lower()
        if not host:
            return False
        if scheme == "https":
            return True
        if scheme != "http":
            return False
        # Meno počítača v miestnej sieti (jedno slovo + .local) alebo IP adresa zapísaná číslami – nie meno,
        # ktoré sa len začína ako IP (127.evil.com, 10.0.0.1.nip.io). Spätná lomka: urllib by vzal iný server.
        if "\\" in text or "@" in parts.netloc:
            return False
        if host in ("localhost", "::1"):
            return True
        labels = host.split(".")
        if len(labels) == 2 and labels[1] == "local" and labels[0]:
            return True
        if len(labels) != 4 or not all(n.isdigit() and n.isascii() for n in labels):
            return False
        import ipaddress
        try:
            address = ipaddress.IPv4Address(host)
        except ValueError:
            return False
        a, b = address.packed[0], address.packed[1]
        return a == 127 or a == 10 or (a == 192 and b == 168) or (a == 172 and 16 <= b <= 31)

    @staticmethod
    def endpoint_host(provider: str) -> str:
        return AIAPI.HOSTS.get(provider) or (urllib.parse.urlsplit(AIAPI.custom_base()).hostname or AIAPI.custom_base())

    # Prílohy: (cesta, druh, obsah) – druh text / image / pdf / skipped (obsah = dôvod)

    @staticmethod
    def readable_images() -> set[str]:
        """Ďalšie formáty, ktoré vie prečítať Qt (ICO, SVG, RAW cez doplnky…) – ako na macOS, kde AI dostane
        každý súbor, ktorý systém považuje za obrázok. PDF ostáva PDF, SVG, XPM a XBM text (AI ich tak prečíta lepšie)."""
        return {bytes(f).decode("ascii", "ignore").lower() for f in QImageReader.supportedImageFormats()} - {"pdf", "svg", "svgz", "xpm", "xbm"}

    @staticmethod
    def image_data(path: str) -> bytes | None:
        """Obrázok zmenšený na najviac 1568 px ako JPEG (aj HEIC, ak ho systém vie prečítať)."""
        from PySide6.QtCore import QBuffer, QByteArray, QIODevice
        try:
            image = read_image(path)
        except RuntimeError:
            return None
        if max(image.width(), image.height()) > AIAPI.IMAGE_SIDE:
            image = image.scaled(AIAPI.IMAGE_SIDE, AIAPI.IMAGE_SIDE, Qt.AspectRatioMode.KeepAspectRatio,
                                 Qt.TransformationMode.SmoothTransformation)
        data = QByteArray()
        buffer = QBuffer(data)
        buffer.open(QIODevice.OpenModeFlag.WriteOnly)
        ok = image.convertToFormat(image.Format.Format_RGB32).save(buffer, "JPEG", 85)
        buffer.close()
        return bytes(data.data()) if ok else None

    @staticmethod
    def attachments(paths: list[str], provider: str) -> list[tuple[str, str, object]]:
        result, total = [], 0
        for path in paths:
            ext = os.path.splitext(path)[1].lower()
            # Odkaz sa nenasleduje: v cudzom priečinku by „poznámka.txt“ mohla mieriť na kľúč či heslá.
            if os.path.islink(path):
                item = (path, "skipped", T("odkaz na iný súbor"))
            elif not os.path.isfile(path):
                item = (path, "skipped", T("nie je súbor"))
            elif is_image(path) or ext[1:] in AIAPI.readable_images():
                data = AIAPI.image_data(path)
                item = (path, "image", data) if data else (path, "skipped", T("obrázok sa nedá prečítať"))
            elif ext == ".pdf":
                size = os.path.getsize(path)
                if provider == "custom":
                    item = (path, "skipped", T("PDF tento server nečíta"))
                elif size > AIAPI.PDF_LIMIT:
                    item = (path, "skipped", T("PDF je väčšie ako 20 MB"))
                else:
                    try:
                        with open(path, "rb") as handle:
                            item = (path, "pdf", handle.read())
                    except OSError:
                        item = (path, "skipped", T("nedá sa prečítať"))
            else:
                text = AI.text_of(path)
                item = (path, "text", text) if text is not None else (path, "skipped", T("tento typ súboru AI neprečíta"))
            size = AIAPI.size_of(item)
            if item[1] != "skipped" and total + size > AIAPI.TOTAL_LIMIT:
                item = (path, "skipped", T("spolu viac ako 30 MB"))
                size = 0
            total += size
            result.append(item)
        return result

    @staticmethod
    def size_of(item) -> int:
        kind, content = item[1], item[2]
        if kind == "text":
            return len(content.encode("utf-8"))
        return len(content) if kind in ("image", "pdf") else 0

    @staticmethod
    def summary(items: list, provider: str) -> str:
        sent = [i for i in items if i[1] != "skipped"]
        host = AIAPI.endpoint_host(provider)
        text = (T("Odošle sa len otázka do %s.") % host) if not sent else \
            T("Odošle sa otázka a %s súb. (%s) do %s.") % (len(sent), human_size(sum(AIAPI.size_of(i) for i in sent)), host)
        skipped = [f"{os.path.basename(i[0])} ({i[2]})" for i in items if i[1] == "skipped"]
        if skipped:
            text += " " + T("Neodošle sa: %s") % (", ".join(skipped[:3]) + (" …" if len(skipped) > 3 else ""))
        return text

    # Požiadavka

    @staticmethod
    def claude_structured(model: str) -> bool:
        return model.startswith(("claude-opus-5", "claude-sonnet-5", "claude-haiku-5", "claude-fable-5", "claude-opus-4-8", "claude-haiku-4-5"))

    @staticmethod
    def claude_fallbacks(model: str) -> bool:
        return model.startswith(("claude-opus-5", "claude-sonnet-5-5", "claude-fable-5"))

    @staticmethod
    def request(provider: str, model: str, key: str | None, system: str, prompt: str, items: list,
                schema: dict | None = None) -> tuple[str, dict, dict]:
        """(adresa, hlavičky, telo) – bez odosielania, kvôli testom."""
        sent = [i for i in items if i[1] != "skipped"]
        b64 = lambda data: base64.b64encode(data).decode("ascii")  # noqa: E731
        headers = {"Content-Type": "application/json"}
        if provider == "anthropic":
            url = "https://api.anthropic.com/v1/messages"
            headers.update({"x-api-key": key or "", "anthropic-version": "2023-06-01"})
            content = []
            for path, kind, data in sent:
                name = os.path.basename(path)
                if kind == "text":
                    content.append({"type": "text", "text": f"--- {name} ---\n{data}"})
                elif kind == "image":
                    content += [{"type": "text", "text": f"--- {name} ---"},
                                {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": b64(data)}}]
                else:
                    content.append({"type": "document", "title": name,
                                    "source": {"type": "base64", "media_type": "application/pdf", "data": b64(data)}})
            content.append({"type": "text", "text": prompt})
            body = {"model": model, "max_tokens": 16000, "system": system, "messages": [{"role": "user", "content": content}]}
            if schema and AIAPI.claude_structured(model):
                body["output_config"] = {"format": {"type": "json_schema", "schema": schema}}
            if AIAPI.claude_fallbacks(model):
                body["fallbacks"] = "default"
                headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
        elif provider in ("openai", "custom"):
            base = "https://api.openai.com/v1" if provider == "openai" else AIAPI.custom_base()
            if provider == "custom" and not AIAPI.base_allowed(base):
                raise AIAPI.Failure(T("Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť)."))
            url = base.rstrip("/") + "/chat/completions"
            if key:
                headers["Authorization"] = f"Bearer {key}"
            content = []
            for path, kind, data in sent:
                name = os.path.basename(path)
                if kind == "text":
                    content.append({"type": "text", "text": f"--- {name} ---\n{data}"})
                elif kind == "image":
                    content += [{"type": "text", "text": f"--- {name} ---"},
                                {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + b64(data)}}]
                else:
                    content.append({"type": "file", "file": {"filename": name, "file_data": "data:application/pdf;base64," + b64(data)}})
            content.append({"type": "text", "text": prompt})
            body = {"model": model, "messages": [{"role": "system", "content": system}, {"role": "user", "content": content}]}
            if schema and provider == "openai":
                body["response_format"] = {"type": "json_schema", "json_schema": {"name": "answer", "strict": True, "schema": schema}}
        else:
            url = f"https://generativelanguage.googleapis.com/v1beta/models/{urllib.parse.quote(model, safe='')}:generateContent"
            headers["x-goog-api-key"] = key or ""
            parts = []
            for path, kind, data in sent:
                name = os.path.basename(path)
                if kind == "text":
                    parts.append({"text": f"--- {name} ---\n{data}"})
                else:
                    parts += [{"text": f"--- {name} ---"},
                              {"inline_data": {"mime_type": "image/jpeg" if kind == "image" else "application/pdf", "data": b64(data)}}]
            parts.append({"text": prompt})
            body = {"systemInstruction": {"parts": [{"text": system}]}, "contents": [{"role": "user", "parts": parts}]}
            if schema:
                body["generationConfig"] = {"responseMimeType": "application/json"}
        return url, headers, body

    @staticmethod
    def parse(provider: str, status: int, data: bytes) -> str:
        try:
            answer = json.loads(data.decode("utf-8"))
        except (UnicodeDecodeError, ValueError):
            answer = None
        if status != 200:
            error = answer.get("error") if isinstance(answer, dict) else None
            message = (error.get("message") if isinstance(error, dict) else error) or data[:300].decode("utf-8", "replace")
            if status in (401, 403):
                raise AIAPI.Failure(T("Kľúč nebol prijatý (%s). Skontrolujte ho v Nastaveniach → AI s kľúčom.") % status + "\n\n" + str(message))
            if status == 404:
                raise AIAPI.Failure(T("Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.") + "\n\n" + str(message))
            if status == 429:
                raise AIAPI.Failure(T("Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.") + "\n\n" + str(message))
            raise AIAPI.Failure(f"HTTP {status}: {message}")
        if not isinstance(answer, dict):
            raise AIAPI.Failure(T("Odpoveď servera sa nedá prečítať."))
        try:
            return AIAPI._answer_text(provider, answer)
        except (AttributeError, TypeError, IndexError, KeyError):
            raise AIAPI.Failure(T("Odpoveď servera sa nedá prečítať.")) from None

    @staticmethod
    def _answer_text(provider: str, answer: dict) -> str:
        truncated = False
        if provider == "anthropic":
            if answer.get("stop_reason") == "refusal":
                raise AIAPI.Failure(T("AI odmietla na túto otázku odpovedať."))
            truncated = answer.get("stop_reason") == "max_tokens"
            text = "".join(b.get("text", "") for b in answer.get("content") or [] if isinstance(b, dict) and b.get("type") == "text")
        elif provider in ("openai", "custom"):
            choice = (answer.get("choices") or [{}])[0]
            message = choice.get("message") or {}
            if message.get("refusal"):
                raise AIAPI.Failure(str(message["refusal"]))
            truncated = choice.get("finish_reason") == "length"
            text = message.get("content") or ""
        else:
            candidates = answer.get("candidates") or []
            if not candidates and (answer.get("promptFeedback") or {}).get("blockReason"):
                raise AIAPI.Failure(T("AI odmietla na túto otázku odpovedať.") + f" ({answer['promptFeedback']['blockReason']})")
            candidate = candidates[0] if candidates else {}
            truncated = candidate.get("finishReason") == "MAX_TOKENS"
            text = "".join(p.get("text", "") for p in (candidate.get("content") or {}).get("parts") or []
                           if isinstance(p, dict) and not p.get("thought"))
        if not text:
            raise AIAPI.Failure(T("AI vrátila prázdnu odpoveď."))
        return text + ("\n\n" + T("(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)") if truncated else "")

    class _NoRedirects(urllib.request.HTTPRedirectHandler):
        """Presmerovania sa nenasledujú: kľúč v hlavičke by inak mohol odísť na inú adresu."""
        def redirect_request(self, *_args, **_kwargs):
            return None

    @staticmethod
    def _open(request: urllib.request.Request, timeout: int) -> tuple[int, bytes]:
        opener = urllib.request.build_opener(AIAPI._NoRedirects)
        try:
            with opener.open(request, timeout=timeout) as response:  # noqa: S310 – adresa overená (https alebo miestna sieť)
                return response.status, response.read(50 * 1024 * 1024)
        except urllib.error.HTTPError as error:
            return error.code, error.read(1024 * 1024)
        except (OSError, ValueError, http.client.HTTPException) as error:
            raise AIAPI.Failure(T("Spojenie so službou zlyhalo: %s") % (getattr(error, "reason", None) or error or type(error).__name__))

    @staticmethod
    def send(system: str, prompt: str, items: list, schema: dict | None = None, provider: str | None = None) -> str:
        """Odošle otázku a vráti text odpovede (blokuje – volať mimo hlavného vlákna)."""
        provider = provider or AIAPI.provider()
        url, headers, body = AIAPI.request(provider, AIAPI.model(provider), AIAPI.key(provider), system, prompt, items, schema)
        request = urllib.request.Request(url, data=json.dumps(body).encode("utf-8"), headers=headers, method="POST")
        status, data = AIAPI._open(request, 600)
        return AIAPI.parse(provider, status, data)

    @staticmethod
    def list_models(provider: str) -> list[str]:
        key = AIAPI.key(provider) or ""
        if provider == "anthropic":
            request = urllib.request.Request("https://api.anthropic.com/v1/models?limit=100",
                                             headers={"x-api-key": key, "anthropic-version": "2023-06-01"})
        elif provider == "gemini":
            request = urllib.request.Request("https://generativelanguage.googleapis.com/v1beta/models?pageSize=200",
                                             headers={"x-goog-api-key": key})
        else:
            base = "https://api.openai.com/v1" if provider == "openai" else AIAPI.custom_base()
            if provider == "custom" and not AIAPI.base_allowed(base):
                raise AIAPI.Failure(T("Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť)."))
            request = urllib.request.Request(base.rstrip("/") + "/models", headers={"Authorization": f"Bearer {key}"} if key else {})
        status, data = AIAPI._open(request, 30)
        if status != 200:
            AIAPI.parse(provider, status, data)
        return AIAPI.model_names(provider, data)

    @staticmethod
    def model_names(provider: str, data: bytes) -> list[str]:
        try:
            answer = json.loads(data.decode("utf-8"))
        except (UnicodeDecodeError, ValueError):
            return []
        if provider == "gemini":
            return [m["name"].replace("models/", "") for m in answer.get("models") or []
                    if "generateContent" in (m.get("supportedGenerationMethods") or []) and isinstance(m.get("name"), str)]
        names = [m["id"] for m in answer.get("data") or [] if isinstance(m, dict) and isinstance(m.get("id"), str)]
        return names if provider == "anthropic" else sorted(names)

    @staticmethod
    def json_object(text: str) -> dict | None:
        """JSON z odpovede, aj keď ho model obalil do ```json … ``` alebo textu."""
        for candidate in (text, text[text.find("{"):text.rfind("}") + 1] if "{" in text else ""):
            try:
                value = json.loads(candidate)
            except ValueError:
                continue
            if isinstance(value, dict):
                return value
        return None

    # Premenovanie podľa obsahu

    RENAME_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["names"],
                     "properties": {"names": {"type": "array", "items": {
                         "type": "object", "additionalProperties": False, "required": ["index", "name"],
                         "properties": {"index": {"type": "integer"}, "name": {"type": "string"}}}}}}

    @staticmethod
    def rename_prompt(names: list[str], hint: str) -> str:
        listing = "\n".join(f"{i}: {n}" for i, n in enumerate(names))
        return ("Navrhni nový, výstižný názov každého súboru podľa jeho obsahu. Súbory (index: súčasný názov):\n"
                f"{listing}\n\n"
                "Pravidlá: názov bez prípony, najviac 80 znakov, bez znakov / \\ : * ? \" < > |, v jazyku obsahu súboru. "
                "Súbory, ktorých obsah nevidíš, vynechaj. " + (f"Pokyny používateľa: {hint}" if hint else "") + "\n"
                'Odpovedz len JSON v tvare {"names": [{"index": 0, "name": "nový názov"}]}.')

    @staticmethod
    def rename_results(text: str, names: list[str]) -> dict[int, str]:
        """Nové názvy: pôvodná prípona sa zachová, zakázané znaky sa nahradia, prázdne a nezmenené sa vynechajú."""
        items = (AIAPI.json_object(text) or {}).get("names")
        result: dict[int, str] = {}
        for item in items if isinstance(items, list) else []:
            if not isinstance(item, dict) or not isinstance(item.get("name"), str):
                continue
            try:
                index = int(item.get("index"))
            except (TypeError, ValueError):
                continue
            if not 0 <= index < len(names):
                continue
            original = names[index]
            stem_original, ext = os.path.splitext(original)
            hidden = original.startswith(".") and not stem_original.strip(".")
            ext = "" if hidden else ext[1:]
            stem = AIAPI.visible_only(item["name"])
            if ext and stem.lower().endswith("." + ext.lower()):
                stem = stem[:-(len(ext) + 1)]
            stem = re.sub(r"\s+", " ", re.sub(r'[/\\:*?"<>|\0\n\r\t]', " ", stem)).strip(" .")[:120]
            if not stem:
                continue
            name = f"{stem}.{ext}" if ext else stem
            if name != original:
                result[index] = name
        return result

    # Vyplnenie formulára z vety (hľadanie, výnimky, plán, roztriedenie) – to isté ako v AIAPI.swift

    @staticmethod
    def fill(system: str, prompt: str, schema: dict) -> dict:
        """Pošle vetu používateľa (a nič iné, čo nie je v prompte) a vráti JSON objekt podľa schémy (blokuje)."""
        found = AIAPI.json_object(AIAPI.send(system, prompt, [], schema))
        if found is None:
            raise AIAPI.Failure(T("AI neodpovedala v očakávanom tvare – skúste to opísať inak."))
        return found

    @staticmethod
    def today() -> str:
        names = ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")
        now = datetime.date.today()
        return f"{now:%Y-%m-%d} {names[now.weekday()]}"

    SEARCH_SCHEMA = {"type": "object", "additionalProperties": False,
                     "required": ["masks", "text", "min_mb", "max_mb", "after", "before"],
                     "properties": {"masks": {"type": "array", "items": {"type": "string"}}, "text": {"type": "string"},
                                    "min_mb": {"type": "number"}, "max_mb": {"type": "number"},
                                    "after": {"type": "string"}, "before": {"type": "string"}}}

    @staticmethod
    def search_prompt(sentence: str) -> str:
        return (f"Today is {AIAPI.today()}. Turn the user's description of files they are looking for into search criteria for a file manager.\n"
                'masks: file name patterns with * and ? (e.g. "*.jpg"); for a category list its usual extensions '
                "(photos: *.jpg *.jpeg *.heic *.png *.raw *.dng; documents: *.pdf *.doc *.docx *.odt *.txt; videos: *.mp4 *.mov *.mkv *.avi); "
                'a word that must be in the name becomes "*word*"; ["*"] when the name does not matter.\n'
                'text: words that must appear inside the files – only when the user asks about content, otherwise "".\n'
                "min_mb, max_mb: size limits in megabytes, 0 = no limit.\n"
                'after, before: modification date range as YYYY-MM-DD (inclusive), "" = no limit.\n'
                f"Description: {sentence}\n"
                "Reply only with JSON.")

    class SearchCriteria:
        """Kritériá hľadania z odpovede (masky bez lomiek, dátumy len v tvare RRRR-MM-DD)."""

        def __init__(self, obj: dict | None = None) -> None:
            self.masks: list[str] = ["*"]
            self.text = ""
            self.min_bytes = self.max_bytes = 0
            self.after: datetime.datetime | None = None
            self.before: datetime.datetime | None = None
            if not obj:
                return
            raw = obj.get("masks")
            masks = [m.strip() for m in raw if isinstance(m, str)] if isinstance(raw, list) else []
            masks = [m for m in masks if m and "/" not in m and "\\" not in m and len(m) <= 80]
            self.masks = masks[:20] or ["*"]
            self.text = obj["text"][:200] if isinstance(obj.get("text"), str) else ""

            def size(key: str) -> int:
                mb = obj.get(key)
                if isinstance(mb, bool) or not isinstance(mb, (int, float)):
                    return 0
                return int(mb * 1024 * 1024) if 0 < mb < 10_000_000 else 0
            self.min_bytes, self.max_bytes = size("min_mb"), size("max_mb")
            self.after = AIAPI.SearchCriteria.day(obj.get("after"), False)
            self.before = AIAPI.SearchCriteria.day(obj.get("before"), True)

        @staticmethod
        def day(text, end_of_day: bool) -> "datetime.datetime | None":
            if not isinstance(text, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", text):
                return None
            try:
                date = datetime.datetime.strptime(text, "%Y-%m-%d")
            except ValueError:
                return None
            return date + datetime.timedelta(days=1, seconds=-1) if end_of_day else date

        @property
        def is_filtered(self) -> bool:
            return self.min_bytes > 0 or self.max_bytes > 0 or self.after is not None or self.before is not None

        def accepts(self, size: int | None, modified: "datetime.datetime | None") -> bool:
            if self.min_bytes > 0 or self.max_bytes > 0:
                if size is None or (self.min_bytes > 0 and size < self.min_bytes) or (self.max_bytes > 0 and size > self.max_bytes):
                    return False
            if self.after is not None or self.before is not None:
                if modified is None or (self.after is not None and modified < self.after) \
                        or (self.before is not None and modified > self.before):
                    return False
            return True

        def summary(self) -> str:
            """„≥ 5 MB · 1. 6. 2024 – 31. 8. 2024“"""
            parts = []
            if self.min_bytes > 0:
                parts.append("≥ " + human_size(self.min_bytes))
            if self.max_bytes > 0:
                parts.append("≤ " + human_size(self.max_bytes))

            def show(value: "datetime.datetime | None") -> str:
                return QLocale().toString(QDate(value.year, value.month, value.day), QLocale.FormatType.ShortFormat) if value else "…"
            if self.after is not None or self.before is not None:
                parts.append(show(self.after) + " – " + show(self.before))
            return " · ".join(parts)

    EXCLUDE_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["patterns"],
                      "properties": {"patterns": {"type": "array", "items": {"type": "string"}}}}

    @staticmethod
    def exclude_prompt(sentence: str) -> str:
        return ("Turn the user's description of what to leave out of a copy into rsync exclude patterns (as used with --exclude): "
                'a folder name with a trailing slash (e.g. "node_modules/"), file patterns with * and ? (e.g. "*.tmp"). '
                "Include the usual names for a category (temporary files: *.tmp *~ .DS_Store Thumbs.db; videos: *.mp4 *.mov *.mkv *.avi). "
                'No include rules, no leading "+" or "-", no absolute paths.\n'
                f"Description: {sentence}\n"
                "Reply only with JSON.")

    @staticmethod
    def exclude_patterns(obj: dict) -> list[str]:
        """Masky z odpovede: bez pravidiel rsyncu (+ - ! :), bez nových riadkov, najviac 40."""
        seen: set[str] = set()
        result: list[str] = []
        raw = obj.get("patterns")
        for item in raw if isinstance(raw, list) else []:
            if not isinstance(item, str):
                continue
            pattern = item.strip(" \t")
            if (not pattern or len(pattern) > 100 or "," in pattern or "\n" in pattern or "\r" in pattern
                    or pattern.startswith(("+", "-", "!", ":", "/")) or pattern in seen):
                continue
            seen.add(pattern)
            result.append(pattern)
        return result[:40]

    SCHEDULE_SCHEMA = {"type": "object", "additionalProperties": False,
                       "required": ["when", "minutes", "date", "time", "weekdays", "hours", "style", "keep"],
                       "properties": {"when": {"type": "string", "enum": ["soon", "once", "daily", "weekdays", "interval"]},
                                      "minutes": {"type": "integer"}, "date": {"type": "string"}, "time": {"type": "string"},
                                      "weekdays": {"type": "array", "items": {"type": "integer"}}, "hours": {"type": "integer"},
                                      "style": {"type": "string", "enum": ["update", "versions", "snapshots", ""]},
                                      "keep": {"type": "integer"}}}

    @staticmethod
    def schedule_prompt(sentence: str) -> str:
        return (f"Today is {AIAPI.today()}. Turn the user's description of when to run a file transfer or backup into a schedule.\n"
                'when: "soon" (in N minutes), "once" (one date and time), "daily", "weekdays" (selected days every week), '
                '"interval" (every N hours).\n'
                'minutes: for "soon". date: YYYY-MM-DD for "once" (else ""). time: HH:MM (24 h) for once, daily, weekdays and '
                "the first run of interval. weekdays: ISO numbers 1 = Monday … 7 = Sunday for \"weekdays\" (working days = 1-5).\n"
                'hours: for "interval".\n'
                'style: "update" = one current copy, "versions" = keep old versions of changed files aside, '
                '"snapshots" = every run into a new dated folder; "" when not mentioned. keep: number of snapshots to keep, 0 = not mentioned.\n'
                f"Description: {sentence}\n"
                "Reply only with JSON.")

    TIDY_SCHEMA = {"type": "object", "additionalProperties": False, "required": ["moves"],
                   "properties": {"moves": {"type": "array", "items": {
                       "type": "object", "additionalProperties": False, "required": ["index", "folder"],
                       "properties": {"index": {"type": "integer"}, "folder": {"type": "string"}}}}}}

    @staticmethod
    def tidy_prompt(names: list[str], hint: str) -> str:
        listing = "\n".join(f"{i}: {n}" for i, n in enumerate(names))
        language = LANGUAGE_TITLES.get(LANG_CODE, "English")
        return ("Sort the files of one folder into subfolders by their names and types. Files (index: name):\n"
                f"{listing}\n\n"
                f"Rules: folder names in {language}, short and clear (e.g. Invoices, Photos/2024, Installers); at most two levels "
                'separated by "/"; reuse the same folder for similar files; leave out files that fit nowhere. '
                + (f"User's wishes: {hint}" if hint else "") + "\n"
                'Reply only with JSON like {"moves": [{"index": 0, "folder": "Photos/2024"}]}.')

    # Riadiace a všetky neviditeľné formátovacie znaky (smer textu: U+202E, mäkký spojovník, medzera nulovej šírky, BOM,
    # značky U+E0000…, oddeľovače riadkov) a „prázdne“ výplne (Hangul, Braille U+2800, U+180E). Spojovače U+200C/U+200D
    # ostanú (perzské a arabské písmo, emoji z viacerých častí).
    INVISIBLE_EXTRA = frozenset("\u00ad\u061c\u180e\u115f\u1160\u3164\uffa0\u2800")

    @staticmethod
    def visible_only(text: str) -> str:
        return "".join(c for c in text if c in "\u200c\u200d" or (
            unicodedata.category(c) not in ("Cc", "Cf", "Zl", "Zp") and c not in AIAPI.INVISIBLE_EXTRA
            and not 0x2028 <= ord(c) <= 0x202e and not 0x2060 <= ord(c) <= 0x2069 and not 0xE0000 <= ord(c) <= 0xE007F))

    @staticmethod
    def tidy_folder(raw: str) -> str | None:
        """Bezpečný cieľový podpriečinok: najviac 2 úrovne, žiadne „..“, „.“ na začiatku, zakázané znaky ani absolútna cesta."""
        parts = [re.sub(r'[:*?"<>|\0\n\r\t]', " ", p).strip() for p in AIAPI.visible_only(raw).replace("\\", "/").split("/")]
        parts = [p for p in parts if p]
        if not parts or len(parts) > 2 or any(p.startswith(".") or len(p) > 60 for p in parts):
            return None
        return "/".join(parts)

    @staticmethod
    def tidy_results(obj: dict, names: list[str]) -> dict[int, str]:
        result: dict[int, str] = {}
        moves = obj.get("moves")
        for item in moves if isinstance(moves, list) else []:
            if not isinstance(item, dict):
                continue
            index = item.get("index")
            if isinstance(index, str) and index.strip().isdigit():
                index = int(index)
            elif isinstance(index, float) and index.is_integer():
                index = int(index)
            if isinstance(index, bool) or not isinstance(index, int) or not 0 <= index < len(names):
                continue
            folder = AIAPI.tidy_folder(item["folder"]) if isinstance(item.get("folder"), str) else None
            if folder is None:
                continue
            # Do priečinka s menom niektorého zo súborov sa nepresúva (napr. súbor „Fotky“ a priečinok „Fotky/“).
            first = folder.split("/")[0].casefold()
            if any(name.casefold() == first for name in names):
                continue
            result[index] = folder
        return result

    @staticmethod
    def compare_prompt(left: str, right: str, items: list[dict]) -> str:
        kinds = {"onlyLeft": "only left", "onlyRight": "only right", "newerLeft": "newer left",
                 "newerRight": "newer right", "differs": "different content"}
        counts: dict[str, int] = {}
        for item in items:
            key = kinds.get(item.get("kind"), "?")
            counts[key] = counts.get(key, 0) + 1
        lines = "\n".join(f"{kinds.get(i.get('kind'), '?')}: {i.get('path')}" for i in items[:300])
        more = f" (first 300 of {len(items)})" if len(items) > 300 else ""
        return (f"Two folders were compared. Left: {left}  Right: {right}\n"
                f"Counts: {', '.join(f'{k} {v}' for k, v in sorted(counts.items()))}\n"
                f"Differences{more}:\n"
                f"{lines}\n\n"
                "Summarize in a few short sentences what differs (group by folders and file types, mention dates or numbers when visible) "
                "and what the user most likely wants to synchronize and in which direction. Do not invent files.")


class AIAnswerDialog(QDialog):
    """Samostatné okno s odpoveďou AI: otázka, čo sa odoslalo, odpoveď; dá sa zastaviť, skopírovať a uložiť."""
    done = Signal(bool, str)
    open_dialogs: list = []

    @staticmethod
    def explain(parent: QWidget, title: str, details: str) -> "AIAnswerDialog":
        """Chyba prenosu či pripojenia vysvetlená po ľudsky (len keď je AI cez API zapnutá). Odošle sa len text chyby –
        v ňom však môžu byť cesty a názvy súborov, preto sa najprv ukáže a odošle až po kliknutí na Odoslať."""
        language = LANGUAGE_TITLES.get(LANG_CODE, "English")
        system = ("You help users of Rsync Commander, a file manager that copies files with rsync and ssh, understand an error. "
                  "Explain briefly and in plain words what went wrong and what the user can do about it. "
                  f"Answer in {language}. Never ask for passwords or private keys.")
        prompt = f"{title}\n\n{details}"
        return AIAnswerDialog.review(parent, T("Vysvetliť chybu: %s") % title, system, prompt, prompt,
                                     T("Odošle sa len text chyby do %s.") % AIAPI.endpoint_host(AIAPI.provider()), str(Path.home()))

    @staticmethod
    def review(parent: QWidget, title: str, system: str, prompt: str, shown: str, note: str, folder: str) -> "AIAnswerDialog":
        """Najprv ukáže, čo presne sa odošle (cesty, názvy), a odošle až po kliknutí na Odoslať."""
        dialog = AIAnswerDialog(parent, title, [], folder, sent=shown, note=note, sent_heading=T("Odošle sa:"))
        dialog.pending = (system, prompt)
        dialog._register()
        dialog._busy(False)
        dialog.send_button.setVisible(True)
        dialog.status.setText(T("Skontrolujte, čo sa odošle, a kliknite na Odoslať."))
        dialog.show()
        return dialog

    def __init__(self, parent: QWidget, question: str, items: list, folder: str, sent: str | None = None,
                 note: str | None = None, sent_heading: str | None = None) -> None:
        super().__init__(parent)
        self.folder = folder
        self.cancelled = False
        self.pending: tuple[str, str] | None = None
        self.setWindowTitle(T("Odpoveď AI"))
        self.setModal(False)
        self.setAttribute(Qt.WidgetAttribute.WA_DeleteOnClose)
        self.resize(660, 540)
        provider = AIAPI.provider()
        heading = QLabel(question or T("(bez otázky)"))
        heading.setWordWrap(True)
        heading.setTextFormat(Qt.TextFormat.PlainText)
        font = heading.font()
        font.setBold(True)
        heading.setFont(font)
        info = QLabel(f"{AIAPI.short(provider)} · {AIAPI.model(provider)} · " + (
            note or (AIAPI.summary(items, provider) if sent is None else T("Odošle sa len text chyby do %s.") % AIAPI.endpoint_host(provider))))
        info.setWordWrap(True)
        info.setTextFormat(Qt.TextFormat.PlainText)
        info.setStyleSheet("color: palette(placeholder-text)")
        self.answer = QPlainTextEdit()
        self.answer.setReadOnly(True)
        if sent is not None:
            self.answer.setPlainText((sent_heading or T("Odoslané:")) + "\n\n" + sent)
            self.answer.setStyleSheet("color: palette(placeholder-text)")
        self.status = QLabel()
        self.status.setTextFormat(Qt.TextFormat.PlainText)
        self.status.setStyleSheet("color: palette(placeholder-text)")
        self.stop_button = QPushButton(T("Zastaviť"))
        self.stop_button.clicked.connect(self._stop)
        self.copy_button = QPushButton(T("Kopírovať"))
        self.copy_button.clicked.connect(lambda: QApplication.clipboard().setText(self.answer.toPlainText()))
        self.save_button = QPushButton(T("Uložiť…"))
        self.save_button.clicked.connect(self._save)
        self.send_button = QPushButton(T("Odoslať"))
        self.send_button.setVisible(False)
        self.send_button.clicked.connect(self._send)
        bottom = QHBoxLayout()
        bottom.addWidget(self.status, 1)
        for button in (self.stop_button, self.copy_button, self.save_button, self.send_button):
            button.setAutoDefault(False)
            bottom.addWidget(button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(16, 16, 16, 16)
        layout.addWidget(heading)
        layout.addWidget(info)
        layout.addWidget(self.answer, 1)
        layout.addLayout(bottom)
        self.done.connect(self._finished)

    def _register(self) -> None:
        if self not in AIAnswerDialog.open_dialogs:
            AIAnswerDialog.open_dialogs.append(self)
            self.destroyed.connect(lambda *_: AIAnswerDialog.open_dialogs.remove(self) if self in AIAnswerDialog.open_dialogs else None)

    def _send(self) -> None:
        if self.pending is None:
            return
        (system, prompt), self.pending = self.pending, None
        self.send_button.setVisible(False)
        self.start(system, prompt, [])

    def start(self, system: str, prompt: str, items: list) -> None:
        self._register()
        self._busy(True)
        self.status.setText(T("Čakám na odpoveď…"))
        self.show()

        def work() -> None:
            try:
                text, ok = AIAPI.send(system, prompt, items), True
            except AIAPI.Failure as error:
                text, ok = str(error), False
            try:
                self.done.emit(ok, text)
            except RuntimeError:
                pass  # okno je už zavreté
        threading.Thread(target=work, daemon=True).start()

    def _busy(self, on: bool) -> None:
        self.stop_button.setVisible(on)
        self.copy_button.setEnabled(not on)
        self.save_button.setEnabled(not on)

    def _stop(self) -> None:
        self.cancelled = True
        self._busy(False)
        self.status.setText(T("Zastavené."))

    def _finished(self, ok: bool, text: str) -> None:
        if self.cancelled:
            return
        self._busy(False)
        self.answer.setPlainText(text)
        self.answer.setStyleSheet("")
        if ok:
            self.status.setText("")
        else:
            self.status.setText(T("Nepodarilo sa."))
            self.answer.setStyleSheet("color: #e5484d")

    def _save(self) -> None:
        target, _ = QFileDialog.getSaveFileName(self, T("Uložiť…"), os.path.join(self.folder, T("Odpoveď AI") + ".md"))
        if target:
            try:
                Path(target).write_text(self.answer.toPlainText(), encoding="utf-8")
            except OSError as error:
                self.status.setText(str(error))


FILL_GREEN = "color: #2e9d55"
FILL_RED = "color: #e5484d"
FILL_DIM = "color: palette(placeholder-text)"


class AIFillRow(QWidget):
    """Riadok „Opíšte slovami“: AI z vety vyplní formulár. Odošle sa len veta (poznámka pod poľom to hovorí);
    bez zapnutej AI cez API je riadok skrytý. To isté ako AIFillRow na macOS."""
    answered = Signal(bool, object)

    def __init__(self, placeholder: str, system: str, schema: dict, prompt, sends: str | None = None,
                 parent: QWidget | None = None) -> None:
        super().__init__(parent)
        self.system, self.schema, self.prompt = system, schema, prompt
        # Zapíše výsledok do formulára; vráti text pre poznámku (alebo None). Chyba AIAPI.Failure sa ukáže červene.
        self.apply = None
        self.running = False
        self.field = QLineEdit()
        self.field.setPlaceholderText(placeholder)
        self.field.setClearButtonEnabled(True)
        self.field.installEventFilter(self)
        self.button = QPushButton(T("Vyplniť (AI)"))
        self.button.setAutoDefault(False)
        self.button.clicked.connect(self.go)
        self.note = QLabel(sends or T("Odošle sa len táto veta do %s.") % AIAPI.endpoint_host(AIAPI.provider()))
        self.note.setTextFormat(Qt.TextFormat.PlainText)
        self.note.setWordWrap(True)
        self.note.setStyleSheet(FILL_DIM)
        row = QHBoxLayout()
        row.setContentsMargins(0, 0, 0, 0)
        row.addWidget(self.field, 1)
        row.addWidget(self.button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(3)
        layout.addLayout(row)
        layout.addWidget(self.note)
        self.answered.connect(self._answered)
        self.setVisible(AIAPI.ready())

    def eventFilter(self, watched, event) -> bool:  # noqa: N802
        # Enter v poli odošle vetu, no nesmie stlačiť predvolené tlačidlo okna (Naplánovať, Hľadať …).
        if watched is self.field and event.type() == QEvent.Type.KeyPress and event.key() in (Qt.Key.Key_Return, Qt.Key.Key_Enter):
            self.go()
            return True
        return super().eventFilter(watched, event)

    def go(self) -> None:
        sentence = self.field.text().strip()
        if not sentence or self.running:
            return
        self.running = True
        self.button.setEnabled(False)
        self.note.setStyleSheet(FILL_DIM)
        self.note.setText(T("Čakám na odpoveď…"))
        prompt = self.prompt(sentence[:500])

        def work() -> None:
            try:
                result = (True, AIAPI.fill(self.system, prompt, self.schema))
            except Exception as error:  # noqa: BLE001 – chyba služby aj nečakaná sa ukáže v poznámke
                result = (False, str(error))
            try:
                self.answered.emit(*result)
            except RuntimeError:
                pass  # okno je už zavreté
        threading.Thread(target=work, daemon=True).start()

    def _answered(self, ok: bool, result) -> None:
        self.running = False
        self.button.setEnabled(True)
        if ok:
            try:
                text = self.apply(result) if self.apply else None
            except AIAPI.Failure as error:
                ok, result = False, str(error)
            else:
                self.note.setStyleSheet(FILL_GREEN)
                self.note.setText("✓ " + (text or T("Vyplnené – skontrolujte to.")))
        if not ok:
            self.note.setStyleSheet(FILL_RED)
            self.note.setText(str(result))


class TidyDialog(QDialog):
    """Roztriedenie priečinka cez AI: AI dostane len názvy súborov (nie obsah) a navrhne podpriečinky. Návrh je v tabuľke,
    dá sa upraviť a odznačiť; presúva sa až po kliknutí, nič sa neprepíše a kým je okno otvorené, dá sa to vrátiť späť.
    To isté ako TidyController na macOS."""
    LIMIT = 300
    suggested = Signal(int, bool, object)
    changed = Signal()

    @staticmethod
    def files(folder: str, show_hidden: bool) -> tuple[list[str], bool]:
        """Súbory priamo v priečinku (bez skrytých, bez podpriečinkov), najviac LIMIT."""
        names: list[str] = []
        try:
            with os.scandir(folder) as entries:
                for entry in entries:
                    if not show_hidden and entry.name.startswith("."):
                        continue
                    try:
                        if entry.is_file(follow_symlinks=False):
                            names.append(entry.name)
                    except OSError:
                        continue
        except OSError:
            pass
        names.sort(key=lambda n: (folded(n), n))
        return names[:TidyDialog.LIMIT], len(names) > TidyDialog.LIMIT

    def __init__(self, parent: QWidget, folder: str, show_hidden: bool) -> None:
        super().__init__(parent)
        self.folder = folder
        self.run = 0
        self.running = False
        self.filling = False
        # Vykonané presuny (odkiaľ, kam) a priečinky, ktoré appka vytvorila – pre „Vrátiť späť“.
        self.moved: list[tuple[str, str]] = []
        self.created: list[str] = []
        names, more = self.files(folder, show_hidden)
        self.rows = [{"name": n, "folder": "", "checked": False} for n in names]
        self.setWindowTitle(T("Roztriediť priečinok (AI)"))
        self.resize(720, 520)
        title = QLabel(T("Roztriediť priečinok (AI)"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        place = QLabel(folder)
        place.setTextFormat(Qt.TextFormat.PlainText)
        place.setStyleSheet(FILL_DIM)
        self.hint = QLineEdit()
        self.hint.setPlaceholderText(T("Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť"))
        self.hint.setClearButtonEnabled(True)
        self.suggest = QPushButton(T("Navrhnúť"))
        self.suggest.setAutoDefault(False)
        self.suggest.setEnabled(bool(self.rows))
        self.suggest.clicked.connect(self.suggest_tapped)
        self.hint.returnPressed.connect(self.suggest_tapped)
        hint_row = QHBoxLayout()
        hint_row.addWidget(self.hint, 1)
        hint_row.addWidget(self.suggest)
        self.table = QTableWidget(0, 3)
        self.table.setHorizontalHeaderLabels(["", T("Súbor"), T("Presunúť do")])
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setAlternatingRowColors(True)
        self.table.setShowGrid(False)
        self.table.verticalHeader().hide()
        header = self.table.horizontalHeader()
        header.setHighlightSections(False)
        header.setDefaultAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignVCenter)
        header.setSectionResizeMode(0, QHeaderView.ResizeMode.ResizeToContents)
        header.setSectionResizeMode(1, QHeaderView.ResizeMode.Stretch)
        header.resizeSection(2, 260)
        self.table.itemChanged.connect(self._item_changed)
        self.status = QLabel(T("V priečinku nie sú žiadne súbory.") if not self.rows else
                             T("Navrhnúť odošle len názvy týchto súborov (%d) do %s, nie ich obsah.")
                             % (len(self.rows), AIAPI.endpoint_host(AIAPI.provider()))
                             + (" " + T("Priečinok má viac súborov – berie sa prvých %d.") % self.LIMIT if more else ""))
        self.status.setTextFormat(Qt.TextFormat.PlainText)
        self.status.setWordWrap(True)
        self.status.setStyleSheet(FILL_DIM)
        close = QPushButton(T("Zavrieť"))
        close.setAutoDefault(False)
        close.clicked.connect(self.reject)
        self.undo = QPushButton(T("Vrátiť späť"))
        self.undo.setAutoDefault(False)
        self.undo.setVisible(False)
        self.undo.clicked.connect(self.undo_tapped)
        self.move_button = QPushButton(T("Presunúť označené"))
        self.move_button.setAutoDefault(False)
        self.move_button.setEnabled(False)
        self.move_button.clicked.connect(self.move_tapped)
        bottom = QHBoxLayout()
        bottom.addStretch(1)
        bottom.addWidget(close)
        bottom.addWidget(self.undo)
        bottom.addWidget(self.move_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(place)
        layout.addLayout(hint_row)
        layout.addWidget(self.table, 1)
        layout.addWidget(self.status)
        layout.addLayout(bottom)
        self.suggested.connect(self._suggested)
        self.fill()
        self.hint.setFocus()

    # Tabuľka

    def fill(self) -> None:
        self.filling = True
        editable = not self.moved
        self.table.setRowCount(len(self.rows))
        red = QColor("#e5484d")
        for number, row in enumerate(self.rows):
            check = QTableWidgetItem()
            check.setFlags(Qt.ItemFlag.ItemIsEnabled | (Qt.ItemFlag.ItemIsUserCheckable if editable else Qt.ItemFlag.NoItemFlags))
            check.setCheckState(Qt.CheckState.Checked if row["checked"] else Qt.CheckState.Unchecked)
            name = QTableWidgetItem(row["name"])
            name.setFlags(Qt.ItemFlag.ItemIsEnabled | Qt.ItemFlag.ItemIsSelectable)
            name.setToolTip(plain(row["name"]))
            target = QTableWidgetItem(row["folder"])
            target.setFlags(Qt.ItemFlag.ItemIsEnabled | Qt.ItemFlag.ItemIsSelectable
                            | (Qt.ItemFlag.ItemIsEditable if editable else Qt.ItemFlag.NoItemFlags))
            if row["folder"] and AIAPI.tidy_folder(row["folder"]) is None:
                target.setForeground(red)
            for column, item in enumerate((check, name, target)):
                self.table.setItem(number, column, item)
        self.filling = False
        self.refresh_buttons()

    def _item_changed(self, cell: QTableWidgetItem) -> None:
        if self.filling or cell.row() >= len(self.rows):
            return
        row = self.rows[cell.row()]
        if cell.column() == 0:
            row["checked"] = cell.checkState() == Qt.CheckState.Checked
        elif cell.column() == 2:
            valid = AIAPI.tidy_folder(cell.text()) is not None
            row["folder"], row["checked"] = cell.text(), valid
            self.filling = True
            self.table.item(cell.row(), 0).setCheckState(Qt.CheckState.Checked if valid else Qt.CheckState.Unchecked)
            cell.setForeground(QColor("#e5484d") if cell.text() and not valid else self.palette().text())
            self.filling = False
        self.refresh_buttons()

    def refresh_buttons(self) -> None:
        self.move_button.setEnabled(not self.moved and any(r["checked"] and AIAPI.tidy_folder(r["folder"]) for r in self.rows))

    def _say(self, text: str, style: str = FILL_DIM) -> None:
        self.status.setStyleSheet(style)
        self.status.setText(text)

    # Návrh od AI

    def suggest_tapped(self) -> None:
        if self.running or not self.rows:
            return
        names = [r["name"] for r in self.rows]
        wishes = self.hint.text().strip()[:300]
        prompt = AIAPI.tidy_prompt(names, wishes)
        self.running = True
        self.run += 1
        run = self.run
        self.suggest.setEnabled(False)
        self._say(T("Čakám na odpoveď…"))

        def work() -> None:
            try:
                result = (True, AIAPI.fill("You organize files into folders for a file manager.", prompt, AIAPI.TIDY_SCHEMA))
            except Exception as error:  # noqa: BLE001 – chyba sa ukáže v stavovom riadku
                result = (False, str(error))
            try:
                self.suggested.emit(run, *result)
            except RuntimeError:
                pass  # okno je už zavreté
        threading.Thread(target=work, daemon=True).start()

    def _suggested(self, run: int, ok: bool, result) -> None:
        if run != self.run:
            return
        self.running = False
        self.suggest.setEnabled(not self.moved)
        if not ok:
            self._say(str(result), FILL_RED)
            return
        moves = AIAPI.tidy_results(result, [r["name"] for r in self.rows])
        for index, row in enumerate(self.rows):
            row["folder"] = moves.get(index, "")
            row["checked"] = index in moves
        self.fill()
        self._say(T("AI nenavrhla žiadne presuny.") if not moves else
                  T("Návrh: %d súborov do %d priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.")
                  % (len(moves), len(set(moves.values()))))

    # Presun a vrátenie späť

    def move_tapped(self) -> None:
        failures: list[str] = []
        for row in self.rows:
            target = AIAPI.tidy_folder(row["folder"])
            if not row["checked"] or target is None:
                continue
            directory = os.path.join(self.folder, *target.split("/"))
            source = os.path.join(self.folder, row["name"])
            destination = os.path.join(directory, row["name"])
            try:
                # Každá úroveň musí byť skutočný priečinok (nie odkaz, ktorý by viedol mimo); chýbajúce sa vytvoria
                # a zapamätajú (Fotky aj Fotky/2024).
                level = self.folder
                for part in target.split("/"):
                    level = os.path.join(level, part)
                    if os.path.lexists(level):
                        if os.path.islink(level) or not os.path.isdir(level):
                            raise FileExistsError(errno.EEXIST, os.strerror(errno.EEXIST), target)
                    else:
                        os.mkdir(level)
                        self.created.append(level)
                root = os.path.realpath(self.folder)
                if not os.path.realpath(directory).startswith(root.rstrip(os.sep) + os.sep):
                    raise PermissionError(errno.EACCES, os.strerror(errno.EACCES), target)
                # Nič sa neprepíše: rovnaký názov v cieli = súbor ostane na mieste.
                if os.path.lexists(destination):
                    raise FileExistsError(errno.EEXIST, os.strerror(errno.EEXIST), row["name"])
                os.rename(source, destination)
                self.moved.append((source, destination))
            except OSError as error:
                failures.append(f"{row['name']}: {error.strerror or error}")
        self.changed.emit()
        self.suggest.setEnabled(False)
        self.undo.setVisible(bool(self.moved))
        self.fill()
        text = T("Presunuté: %d.") % len(self.moved)
        text += (" " + T("Kým je okno otvorené, dá sa to vrátiť späť.") if not failures
                 else " " + T("Nepresunuté: %d") % len(failures) + " – " + "; ".join(failures[:3]))
        self._say(text, FILL_GREEN if not failures else "color: #c77700")

    def undo_tapped(self) -> None:
        failed = 0
        for source, destination in reversed(self.moved):
            try:
                if os.path.lexists(source):
                    raise FileExistsError(source)
                os.rename(destination, source)
            except OSError:
                failed += 1
        # Vytvorené priečinky sa zmažú len prázdne (od najhlbšieho).
        for directory in reversed(self.created):
            try:
                os.rmdir(directory)
            except OSError:
                pass
        self.moved, self.created = [], []
        self.undo.setVisible(False)
        self.suggest.setEnabled(bool(self.rows))
        self.fill()
        self.changed.emit()
        self._say(T("Vrátené späť.") if failed == 0 else
                  T("Vrátené späť, okrem %d súborov (na pôvodnom mieste je už iný súbor).") % failed,
                  FILL_DIM if failed == 0 else "color: #c77700")

    def done(self, result: int) -> None:
        self.run += 1
        super().done(result)


class AIAPISettingsTab(QWidget):
    """Karta „AI s kľúčom“ v Nastaveniach: služba, kľúč, model, vyskúšanie."""
    finished = Signal(str, bool, object)

    def __init__(self) -> None:
        super().__init__()

        def note(text: str) -> QLabel:
            label = QLabel(text)
            label.setWordWrap(True)
            label.setStyleSheet("color: palette(placeholder-text)")
            return label

        heading = QLabel(T("AI s vlastným kľúčom"))
        font = heading.font()
        font.setBold(True)
        heading.setFont(font)
        intro = CollapsibleNote(T("S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je bezpečne uložený v systéme (%s). Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu.") % self.store())
        self.enable_box = QCheckBox(T("Zapnúť AI priamo v appke (cez API)"))
        self.enable_box.setChecked(AIAPI.enabled())
        self.enable_box.clicked.connect(lambda on: Prefs.set("aiApiEnabled", bool(on)))
        self.provider_box = QComboBox()
        for name in AIAPI.PROVIDERS:
            self.provider_box.addItem(AIAPI.title(name), name)
        self.provider_box.setCurrentIndex(max(0, self.provider_box.findData(AIAPI.provider())))
        self.provider_box.activated.connect(self._provider_chosen)
        self.base = QLineEdit(AIAPI.custom_base())
        self.base.setPlaceholderText("http://localhost:11434/v1")
        self.base.textChanged.connect(lambda text: Prefs.set("aiApiBaseURL", text.strip()))
        self.base_label = QLabel(T("Adresa:"))
        self.key_field = QLineEdit()
        self.key_field.setEchoMode(QLineEdit.EchoMode.Password)
        self.key_field.setPlaceholderText(T("vložte kľúč"))
        save = QPushButton(T("Uložiť"))
        save.clicked.connect(self._save_key)
        delete = QPushButton(T("Odstrániť"))
        delete.clicked.connect(self._delete_key)
        key_row = QHBoxLayout()
        key_row.addWidget(self.key_field, 1)
        key_row.addWidget(save)
        key_row.addWidget(delete)
        self.key_status = QLabel()
        self.key_link = QLabel()
        self.key_link.setTextFormat(Qt.TextFormat.RichText)
        self.key_link.setTextInteractionFlags(Qt.TextInteractionFlag.LinksAccessibleByMouse)
        self.key_link.linkActivated.connect(open_external)
        status_row = QHBoxLayout()
        status_row.addWidget(self.key_status)
        status_row.addWidget(self.key_link)
        status_row.addStretch(1)
        self.model_box = QComboBox()
        self.model_box.setEditable(True)
        self.model_box.setMinimumWidth(240)
        self.model_box.currentTextChanged.connect(lambda text: Prefs.set(f"aiApiModel.{self.chosen()}", text.strip()))
        load = QPushButton(T("Načítať zoznam"))
        load.clicked.connect(self._load_models)
        model_row = QHBoxLayout()
        model_row.addWidget(self.model_box, 1)
        model_row.addWidget(load)
        test = QPushButton(T("Vyskúšať"))
        test.clicked.connect(self._test)
        test_row = QHBoxLayout()
        test_row.addWidget(test)
        test_row.addStretch(1)
        self.status = QLabel()
        self.status.setWordWrap(True)
        self.status.setTextFormat(Qt.TextFormat.PlainText)
        form = QFormLayout()
        form.addRow(T("Služba:"), self.provider_box)
        form.addRow(self.base_label, self.base)
        form.addRow(T("Kľúč:"), key_row)
        form.addRow("", status_row)
        form.addRow(T("Model:"), model_row)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 16, 18, 16)
        layout.setSpacing(9)
        layout.addWidget(heading)
        layout.addWidget(intro)
        layout.addWidget(self.enable_box)
        layout.addLayout(form)
        layout.addLayout(test_row)
        layout.addWidget(self.status)
        layout.addWidget(CollapsibleNote(T("Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete.")))
        layout.addStretch(1)
        self.finished.connect(self._finished)
        self.refresh()

    def chosen(self) -> str:
        return self.provider_box.currentData() or "anthropic"

    @staticmethod
    def store() -> str:
        return T("Správca poverení Windowsu") if ON_WINDOWS else T("peňaženka systému cez secret-tool")

    def refresh(self) -> None:
        provider = self.chosen()
        custom = provider == "custom"
        self.base.setVisible(custom)
        self.base_label.setVisible(custom)
        self.model_box.blockSignals(True)
        self.model_box.clear()
        if AIAPI.DEFAULT_MODELS.get(provider):
            self.model_box.addItem(AIAPI.DEFAULT_MODELS[provider])
        self.model_box.setCurrentText(AIAPI.model(provider))
        self.model_box.blockSignals(False)
        self.key_field.clear()
        if AIAPI.key(provider) is not None:
            self.key_status.setText(T("✓ Kľúč je uložený (%s).") % self.store())
            self.key_status.setStyleSheet("color: #2e9d4a")
        else:
            self.key_status.setText(T("Kľúč zatiaľ nie je uložený.") if AIAPI.needs_key(provider) else T("Kľúč netreba (len ak ho server vyžaduje)."))
            self.key_status.setStyleSheet("color: #c77700" if AIAPI.needs_key(provider) else "color: palette(placeholder-text)")
        link = T("Stiahnuť Ollama") if custom else T("Kde získať kľúč")
        self.key_link.setText(f'<a href="{AIAPI.KEY_PAGES[provider]}">{html.escape(link)}</a>')
        self._status(T("Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).") if custom else "")

    def _status(self, text: str, color: str = "palette(placeholder-text)") -> None:
        self.status.setText(text)
        self.status.setStyleSheet(f"color: {color}")

    def _provider_chosen(self, _index: int) -> None:
        Prefs.set("aiApiProvider", self.chosen())
        self.refresh()

    def _save_key(self) -> None:
        key = self.key_field.text().strip()
        if not key:
            return
        if not Secrets.available():
            self._status(T("Kľúč sa nepodarilo uložiť – chýba secret-tool (sudo apt install libsecret-tools)."), "#e5484d")
            return
        if Secrets.set(AIAPI.key_account(self.chosen()), key):
            if not AIAPI.enabled():
                Prefs.set("aiApiEnabled", True)
                self.enable_box.setChecked(True)
            self.refresh()
        else:
            self._status(T("Kľúč sa nepodarilo uložiť (%s).") % self.store(), "#e5484d")

    def _delete_key(self) -> None:
        Secrets.delete(AIAPI.key_account(self.chosen()))
        self.refresh()

    def _run(self, kind: str, job) -> None:
        def work() -> None:
            try:
                result, ok = job(), True
            except AIAPI.Failure as error:
                result, ok = str(error), False
            try:
                self.finished.emit(kind, ok, result)
            except RuntimeError:
                pass
        threading.Thread(target=work, daemon=True).start()

    def _load_models(self) -> None:
        provider = self.chosen()
        self._status(T("Načítavam…"))
        self._run("models:" + provider, lambda: AIAPI.list_models(provider))

    def _test(self) -> None:
        provider = self.chosen()
        Prefs.set(f"aiApiModel.{provider}", self.model_box.currentText().strip())
        if not AIAPI.model(provider):
            self._status(T("Najprv vyberte model."))
            return
        self._status(T("Pýtam sa %s…") % AIAPI.short(provider))
        self._run("test:" + provider, lambda: AIAPI.send("You are a connection test.", "Reply with the single word OK.", [], provider=provider))

    def _finished(self, kind: str, ok: bool, result) -> None:
        action, provider = kind.split(":", 1)
        if provider != self.chosen():
            return
        if not ok:
            self._status(result, "#e5484d")
        elif action == "test":
            self._status(T("✓ Funguje. Odpoveď: %s") % str(result)[:80], "#2e9d4a")
        else:
            current = self.model_box.currentText()
            self.model_box.blockSignals(True)
            self.model_box.clear()
            self.model_box.addItems(result)
            self.model_box.setCurrentText(current or (result[0] if result else ""))
            self.model_box.blockSignals(False)
            if not current and result:
                Prefs.set(f"aiApiModel.{provider}", result[0])
            self._status(T("Modelov: %s. Vyberte jeden zo zoznamu.") % len(result) if result else T("Služba nevrátila žiadne modely."))


class FileDiff:
    """Porovnanie dvoch súborov podľa obsahu: textové riadok po riadku (unified diff, farebne), binárne bajt po bajte.
    To isté ako FileDiff.swift na macOS."""
    SIZE_LIMIT = 50 * 1024 * 1024
    OUTPUT_LIMIT = 2 * 1024 * 1024

    @staticmethod
    def pair(active: list, passive: list, passive_folder: str) -> tuple[str, str] | None:
        """Dva označené v aktívnom paneli, alebo súbor v aktívnom a rovnomenný (inak ten pod kurzorom) v druhom."""
        files = [e for e in active if not e.is_dir and not e.is_parent]
        if len(files) == 2:
            return files[0].path, files[1].path
        if len(files) != 1:
            return None
        if passive_folder:
            twin = os.path.join(passive_folder, files[0].name)
            if os.path.normcase(twin) != os.path.normcase(files[0].path) and os.path.isfile(twin):
                return files[0].path, twin
        others = [e for e in passive if not e.is_dir and not e.is_parent]
        return (files[0].path, others[0].path) if len(others) == 1 and others[0].path != files[0].path else None

    @staticmethod
    def is_text(path: str) -> bool:
        try:
            with open(path, "rb") as handle:
                return b"\0" not in handle.read(8192)
        except OSError:
            return False

    @staticmethod
    def compare(left: str, right: str) -> tuple[str, str]:
        """("same" | "text" | "binary" | "failed", text)."""
        for path in (left, right):
            if not Checksum.regular(path):
                return "failed", T("Súbor „%s“ sa nedá prečítať.") % os.path.basename(path)
            try:
                size = os.path.getsize(path)
            except OSError:
                return "failed", T("Súbor „%s“ sa nedá prečítať.") % os.path.basename(path)
            if size > FileDiff.SIZE_LIMIT:
                return "failed", T("Súbor „%s“ je na porovnanie priveľký (viac ako 50 MB).") % os.path.basename(path)
        if FileDiff.is_text(left) and FileDiff.is_text(right):
            try:
                # Bajty, ktoré nie sú platné UTF-8 (napr. súbor v cp1250), ostanú rozlíšiteľné ako „\xe9“ –
                # dva súbory líšiace sa len v nich by sa inak javili ako rovnaké.
                with open(left, encoding="utf-8", errors="backslashreplace", newline="") as a, \
                        open(right, encoding="utf-8", errors="backslashreplace", newline="") as b:
                    first, second = a.read().splitlines(keepends=True), b.read().splitlines(keepends=True)
            except OSError as error:
                return "failed", str(error)
            if first == second:
                return "same", ""
            import difflib
            lines, size = [], 0
            for line in difflib.unified_diff(first, second, os.path.basename(left), os.path.basename(right)):
                line = line if line.endswith(("\n", "\r")) else line + "\n"
                size += len(line)
                if size > FileDiff.OUTPUT_LIMIT:
                    break
                lines.append(line.rstrip("\r\n") + "\n")
            return "text", "".join(lines)
        try:
            with open(left, "rb") as a, open(right, "rb") as b:
                offset = 0
                while True:
                    x, y = a.read(1 << 20), b.read(1 << 20)
                    if x != y:
                        common = min(len(x), len(y))
                        index = next((i for i in range(common) if x[i] != y[i]), common)
                        if index == common and len(x) != len(y):
                            return "binary", T("Jeden súbor je začiatkom druhého, druhý je dlhší.")
                        return "binary", T("Súbory sa líšia: %s") % (T("prvý rozdiel je na bajte %s") % (offset + index + 1))
                    if not x:
                        return "same", ""
                    offset += len(x)
        except OSError as error:
            return "failed", str(error)

    @staticmethod
    def tools() -> list[tuple[str, list[str]]]:
        """Nainštalované nástroje na porovnávanie: (názov, príkaz bez súborov)."""
        found = []
        candidates = [("Meld", "meld", []), ("KDiff3", "kdiff3", []), ("Kompare", "kompare", []),
                      ("Visual Studio Code", "code", ["--diff"])]
        for name, command, extra in candidates:
            path = shutil.which(command)
            if path and ON_WINDOWS and path.lower().endswith((".cmd", ".bat")):
                # Dávkový súbor by názvy súborov rozobral cez cmd (napr. „x&calc“) – VS Code sa spustí priamo cez Code.exe.
                exe = os.path.join(os.path.dirname(os.path.dirname(path)), "Code.exe") if command == "code" else ""
                path = exe if exe and os.path.isfile(exe) else None
            if path:
                found.append((name, [path] + extra))
        if ON_WINDOWS:
            for root in (os.environ.get("ProgramFiles", r"C:\Program Files"), os.environ.get("LOCALAPPDATA", "")):
                for relative in (r"WinMerge\WinMergeU.exe", r"Programs\WinMerge\WinMergeU.exe"):
                    path = os.path.join(root, relative) if root else ""
                    if path and os.path.isfile(path) and not any(n == "WinMerge" for n, _c in found):
                        found.append(("WinMerge", [path]))
        return found


class FileDiffDialog(QDialog):
    compared = Signal(str, str)

    def __init__(self, parent: QWidget, left: str, right: str) -> None:
        super().__init__(parent)
        self.left, self.right = left, right
        self.result: tuple[str, str] | None = None
        self.setWindowTitle(T("Porovnať súbory"))
        self.resize(900, 600)
        title = QLabel(T("Porovnať súbory"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        first, second = QLabel("− " + left), QLabel("+ " + right)
        first.setStyleSheet("color: #d0342c")
        second.setStyleSheet("color: #2e9d4a")
        self.view = QTextEdit()
        self.view.setReadOnly(True)
        self.view.setLineWrapMode(QTextEdit.LineWrapMode.NoWrap)
        self.view.setFont(QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont))
        self.status = QLabel(T("Porovnávam…"))
        bottom = QHBoxLayout()
        bottom.addWidget(self.status, 1)
        tools = FileDiff.tools()
        if tools:
            button = QToolButton()
            button.setText(T("Otvoriť v…"))
            button.setPopupMode(QToolButton.ToolButtonPopupMode.InstantPopup)
            menu = QMenu(button)
            for name, command in tools:
                menu.addAction(name).triggered.connect(lambda _=False, c=command: self.open_in(c))
            button.setMenu(menu)
            bottom.addWidget(button)
        close = QPushButton(T("Zavrieť"))
        close.clicked.connect(self.reject)
        bottom.addWidget(close)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(first)
        layout.addWidget(second)
        layout.addWidget(self.view, 1)
        layout.addLayout(bottom)
        self.compared.connect(self.show_result)
        threading.Thread(target=lambda: self.compared.emit(*FileDiff.compare(left, right)), daemon=True).start()

    def show_result(self, kind: str, text: str) -> None:
        self.result = (kind, text)
        if kind == "same":
            self.status.setText(T("✓ Súbory sú rovnaké."))
            self.status.setStyleSheet("color: #2e9d4a")
        elif kind == "text":
            lines = text.splitlines()
            added = sum(1 for line in lines if line.startswith("+") and not line.startswith("+++"))
            removed = sum(1 for line in lines if line.startswith("-") and not line.startswith("---"))
            self.status.setText(T("Riadky navyše: %d, chýbajúce: %d") % (added, removed)
                                + (" " + T("(výpis je skrátený)") if len(text) >= FileDiff.OUTPUT_LIMIT - 1000 else ""))
            parts = []
            for line in lines:
                escaped = html.escape(line) or "&nbsp;"
                if line.startswith(("+++", "---")):
                    parts.append(f'<span style="color: gray">{escaped}</span>')
                elif line.startswith("@@"):
                    parts.append(f'<span style="color: #2f6fd6">{escaped}</span>')
                elif line.startswith("+"):
                    parts.append(f'<span style="color: #2e9d4a; background: rgba(46,157,74,0.12)">{escaped}</span>')
                elif line.startswith("-"):
                    parts.append(f'<span style="color: #d0342c; background: rgba(208,52,44,0.12)">{escaped}</span>')
                else:
                    parts.append(escaped)
            self.view.setHtml('<pre style="margin: 0">' + "\n".join(parts) + "</pre>")
        else:
            self.status.setText(("✗ " if kind == "binary" else "") + text)
            self.status.setStyleSheet("color: #d0342c")

    def open_in(self, command: list[str]) -> None:
        if ON_WINDOWS and command[0].lower().endswith((".cmd", ".bat")):
            return
        subprocess.Popen(command + [self.left, self.right], start_new_session=not ON_WINDOWS)  # noqa: S603


class Duplicates:
    """Hľadanie duplicít podľa obsahu: rovnaká veľkosť → súčet prvých 64 kB → SHA-256 celého súboru.
    Prázdne a skryté súbory a odkazy sa preskakujú. To isté ako Duplicates.swift na macOS."""
    FILE_LIMIT = 200_000
    HEAD = 65536

    @staticmethod
    def digest(path: str, limit: int | None, cancelled) -> str | None:
        hasher = hashlib.sha256()
        try:
            with open(path, "rb") as handle:
                read = 0
                while limit is None or read < limit:
                    if cancelled():
                        return None
                    chunk = handle.read(1 << 20 if limit is None else min(1 << 20, limit - read))
                    if not chunk:
                        break
                    hasher.update(chunk)
                    read += len(chunk)
        except OSError:
            return None
        return hasher.hexdigest()

    @staticmethod
    def find(folder: str, progress=lambda _t: None, cancelled=lambda: False) -> list[list[tuple[str, int, float]]]:
        """Skupiny (cesta, veľkosť, čas zmeny, zariadenie, inode), každá aspoň dva súbory; najväčšie plytvanie navrchu, v skupine od najstaršieho."""
        by_size: dict[int, list[tuple[str, int, float, int, int]]] = {}
        count = 0
        for where, dirs, files in os.walk(folder, onerror=lambda _e: None):
            if cancelled():
                return []
            dirs[:] = [d for d in dirs if not d.startswith(".")]
            for name in files:
                if name.startswith("."):
                    continue
                path = os.path.join(where, name)
                try:
                    info = os.lstat(path)
                except OSError:
                    continue
                if not stat.S_ISREG(info.st_mode) or info.st_size < 1:
                    continue
                by_size.setdefault(info.st_size, []).append((path, info.st_size, info.st_mtime, info.st_dev, info.st_ino))
                count += 1
                if count % 500 == 0:
                    progress(T("Prechádzam súbory: %d") % count)
                if count >= Duplicates.FILE_LIMIT:
                    break
            if count >= Duplicates.FILE_LIMIT:
                break
        groups = []
        candidates = [same for same in by_size.values() if len(same) > 1]
        for index, same in enumerate(candidates):
            if cancelled():
                return []
            progress(T("Porovnávam obsah: %d z %d") % (index + 1, len(candidates)))
            by_head: dict[str, list] = {}
            for item in same:
                head = Duplicates.digest(item[0], Duplicates.HEAD, cancelled)
                if head:
                    by_head.setdefault(head, []).append(item)
            for heads in by_head.values():
                if len(heads) < 2:
                    continue
                if heads[0][1] <= Duplicates.HEAD:
                    groups.append(heads)
                    continue
                by_full: dict[str, list] = {}
                for item in heads:
                    full = Duplicates.digest(item[0], None, cancelled)
                    if full:
                        by_full.setdefault(full, []).append(item)
                groups += [g for g in by_full.values() if len(g) > 1]
        groups = [sorted(g, key=lambda item: item[2]) for g in groups]
        return sorted(groups, key=lambda g: -(len(g) - 1) * g[0][1])

    @staticmethod
    def wasted(groups) -> int:
        return sum((len(g) - 1) * g[0][1] for g in groups)


class SpaceUsage:
    """„Čo zaberá miesto“: veľkosť každej položky priečinka cez du (aj na serveri cez SSH), na Windowse
    vlastným prechodom. To isté ako SpaceUsage.swift na macOS."""
    @staticmethod
    def command(folder: str) -> str:
        """Príkaz pre shell (Linux, macOS, server), to isté ako SpaceUsage.command na macOS: najprv typ každej položky
        („T<TAB>D|F<TAB>názov“), potom jeden du pre všetky („kB<TAB>./názov“) – pevný odkaz zdieľaný viacerými
        položkami sa tak započíta len raz a du beží namiesto shellu. Názvy s novým riadkom sa vynechajú – inak by sa
        nimi dal podvrhnúť riadok (napr. s názvom „..“) a Do koša by mierilo inam."""
        quoted = shlex.quote(folder or ".")
        return (f"cd -- {quoted} || exit 1; nl=$(printf '\\n_'); nl=${{nl%_}}; set --; for f in * .[!.]* ..?*; do "
                'case $f in *"$nl"*) continue;; esac; { [ -e "$f" ] || [ -L "$f" ]; } || continue; '
                't=F; [ -d "$f" ] && [ ! -L "$f" ] && t=D; printf \'T\\t%s\\t%s\\n\' "$t" "$f"; set -- "$@" "./$f"; done; '
                "[ $# -gt 0 ] || exit 0; if [ $# -gt 4000 ]; then printf '%s\\0' \"$@\" | xargs -0 du -sk -x -- 2>/dev/null; exit 0; fi; "
                'exec du -sk -x -- "$@" 2>/dev/null')

    @staticmethod
    def plain_name(name: str) -> bool:
        """Obyčajný názov položky v priečinku: nie prázdny, „.“, „..“, bez lomky a nového riadku."""
        if any(ord(c) < 0x20 or c in "/\x7f\x85\u2028\u2029" for c in name):
            return False  # riadiace znaky a oddeľovače riadkov: nimi by sa dal podvrhnúť riadok alebo zmiasť potvrdenie
        return bool(name) and name not in (".", "..") and not (ON_WINDOWS and "\\" in name)

    @staticmethod
    def parse(output: str) -> tuple[int, list[tuple[str, int, bool]]]:
        """(celkom, [(názov, bajty, je priečinok)] od najväčšej) z výstupu príkazu command."""
        types, seen, sizes = [], set(), {}
        for line in output.split("\n"):  # nie splitlines(): to delí aj na \r, \x85, U+2028… v názve súboru
            fields = line.split("\t", 2)
            if len(fields) == 3 and fields[0] == "T" and fields[1] in ("D", "F"):
                if SpaceUsage.plain_name(fields[2]) and fields[2] not in seen:
                    seen.add(fields[2])
                    types.append((fields[2], fields[1] == "D"))
                continue
            size, _, name = line.partition("\t")
            if size.isdigit() and name.startswith("./"):
                sizes[name[2:]] = int(size) * 1024
        items = [(name, sizes.get(name, 0), is_dir) for name, is_dir in types]
        items.sort(key=lambda i: (-i[1], i[0]))
        return sum(i[1] for i in items), items

    @staticmethod
    def file_size(entry, seen: set) -> int:
        """Veľkosť súboru; pevný odkaz (hard link) na už zarátaný súbor je 0 – ako du. Na Windowse scandir nedáva
        číslo súboru ani počet odkazov, os.lstat áno, no je pomalší: preto len pri súboroch od 1 MiB."""
        size = entry.stat(follow_symlinks=False).st_size
        if size >= 1 << 20:
            info = os.lstat(entry.path)
            if info.st_nlink > 1 and info.st_ino:
                key = (info.st_dev, info.st_ino)
                if key in seen:
                    return 0
                seen.add(key)
        return size

    @staticmethod
    def walk_size(path: str, cancelled, seen: set | None = None) -> int:
        """Veľkosť priečinka bez du (Windows): súčet súborov, odkazy a spojenia (junction) sa nenasledujú."""
        seen = set() if seen is None else seen
        total, stack = 0, [path]
        while stack and not cancelled():
            try:
                with os.scandir(stack.pop()) as entries:
                    for entry in entries:
                        try:
                            if entry.is_symlink() or getattr(entry, "is_junction", lambda: False)():
                                continue
                            if entry.is_dir(follow_symlinks=False):
                                stack.append(entry.path)
                            else:
                                total += SpaceUsage.file_size(entry, seen)
                        except OSError:
                            continue
            except OSError:
                continue
        return total

    @staticmethod
    def local(folder: str, cancelled=lambda: False) -> tuple[int, list[tuple[str, int, bool]]]:
        if not ON_WINDOWS:
            # Vlastná skupina procesov: po zatvorení okna či prechode inam sa zastaví sh aj bežiace du.
            process = subprocess.Popen(["/bin/sh", "-c", SpaceUsage.command(folder)], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                       stdin=subprocess.DEVNULL, start_new_session=True)
            chunks: list[bytes] = []
            reader = threading.Thread(target=lambda: chunks.append(process.stdout.read()), daemon=True)
            reader.start()
            while reader.is_alive():
                reader.join(0.2)
                if cancelled():
                    try:
                        os.killpg(process.pid, signal.SIGTERM)
                    except OSError:
                        pass
                    break
            process.wait()
            return SpaceUsage.parse(b"".join(chunks).decode("utf-8", "surrogateescape")) if not cancelled() else (0, [])
        items, seen = [], set()
        try:
            entries = list(os.scandir(folder))
        except OSError:
            entries = []
        for entry in entries:
            if cancelled():
                break
            try:
                is_dir = entry.is_dir(follow_symlinks=False) and not getattr(entry, "is_junction", lambda: False)()
                size = SpaceUsage.walk_size(entry.path, cancelled, seen) if is_dir else SpaceUsage.file_size(entry, seen)
            except OSError:
                continue
            items.append((entry.name, size, is_dir))
        items.sort(key=lambda i: (-i[1], i[0]))
        return sum(i[1] for i in items), items


class SpaceDialog(QDialog):
    """Okno „Čo zaberá miesto“ nad priečinkom panela: dvojklik na priečinok ide dovnútra, Hore späť."""
    loaded = Signal(int, int, object)

    def __init__(self, parent: "MainWindow", folder: str) -> None:
        super().__init__(parent)
        self.window_ = parent
        self.folder = folder
        self.items: list[tuple[str, int, bool]] = []
        self.total = 0
        self.run = 0
        self.target: tuple[str, str] | None = None
        self.trashed = False
        self.setWindowTitle(T("Čo zaberá miesto"))
        self.resize(720, 540)
        title = QLabel(T("Čo zaberá miesto"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        self.place = QLabel()
        self.place.setTextFormat(Qt.TextFormat.PlainText)
        self.place.setStyleSheet("color: palette(placeholder-text)")
        self.table = QTableWidget(0, 3)
        self.table.setHorizontalHeaderLabels([T("Názov"), T("Veľkosť"), ""])
        self.table.verticalHeader().hide()
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setAlternatingRowColors(True)
        self.table.horizontalHeader().setSectionResizeMode(0, QHeaderView.ResizeMode.Stretch)
        self.table.horizontalHeader().setSectionResizeMode(1, QHeaderView.ResizeMode.ResizeToContents)
        self.table.horizontalHeader().setSectionResizeMode(2, QHeaderView.ResizeMode.Fixed)
        self.table.horizontalHeader().resizeSection(2, 180)
        self.table.setTextElideMode(Qt.TextElideMode.ElideMiddle)
        self.table.itemSelectionChanged.connect(self.update_buttons)
        self.table.itemDoubleClicked.connect(lambda _item: self.open_item())
        self.status = QLabel()
        self.status.setTextFormat(Qt.TextFormat.PlainText)
        self.up_button = QPushButton(T("O úroveň vyššie"))
        self.up_button.clicked.connect(self.go_up)
        self.show_button = QPushButton(T("Ukázať v paneli"))
        self.show_button.clicked.connect(self.show_item)
        self.trash_button = QPushButton(T("Presunúť do koša…"))
        self.trash_button.clicked.connect(self.trash)
        self.trash_button.setVisible(not is_remote(folder))
        close = QPushButton(T("Zavrieť"))
        close.clicked.connect(self.reject)
        bottom = QHBoxLayout()
        bottom.addWidget(self.status, 1)
        for button in (self.up_button, self.show_button, self.trash_button, close):
            button.setAutoDefault(False)
            bottom.addWidget(button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(self.place)
        layout.addWidget(self.table, 1)
        layout.addLayout(bottom)
        self.loaded.connect(self._loaded)
        self.load()

    notice: str | None = None  # správa, ktorá sa po najbližšom načítaní ukáže namiesto súčtu

    def load(self) -> None:
        self.run += 1
        run, folder = self.run, self.folder
        self.items, self.total = [], 0
        self.table.setRowCount(0)
        self.place.setText(folder)
        self.status.setText(T("Počítam veľkosti…"))
        self.update_buttons()

        def work() -> None:
            if is_remote(folder):
                host, path = split_remote(folder)
                code, output = self.window_._ssh(host, "sh -c " + shlex.quote(SpaceUsage.command(path)), want_output=True, timeout=3600,
                                                 cancelled=lambda: run != self.run)
                result = SpaceUsage.parse(output)
                if code != 0 and not result[1] and run == self.run:
                    self.notice = T("Server neodpovedal včas.") if code == 124 else (output.strip()[-300:] or f"ssh {code}")
            else:
                result = SpaceUsage.local(folder, lambda: run != self.run)
            try:
                self.loaded.emit(run, result[0], result[1])
            except RuntimeError:
                pass
        threading.Thread(target=work, daemon=True).start()

    def _loaded(self, run: int, total: int, items) -> None:
        if run != self.run:
            return
        self.total, self.items = total, items
        self.table.setRowCount(len(items))
        for row, (name, size, is_dir) in enumerate(items):
            self.table.setItem(row, 0, QTableWidgetItem(("📁 " if is_dir else "") + name))
            size_item = QTableWidgetItem(human_size(size))
            size_item.setTextAlignment(Qt.AlignmentFlag.AlignRight | Qt.AlignmentFlag.AlignVCenter)
            self.table.setItem(row, 1, size_item)
            bar = QProgressBar()
            bar.setRange(0, 1000)
            bar.setValue(int(size * 1000 / total) if total else 0)
            bar.setTextVisible(False)
            bar.setMaximumHeight(14)
            bar.setToolTip(f"{size * 100 / total:.1f} %" if total else "")
            self.table.setCellWidget(row, 2, bar)
        self.status.setText(self.notice or (T("Spolu %s · položiek: %s") % (human_size(total), len(items)) if items
                                            else T("Priečinok je prázdny alebo sa nedá prečítať.")))
        self.notice = None
        self.update_buttons()

    def selected(self) -> list[tuple[str, int, bool]]:
        return [self.items[i.row()] for i in self.table.selectionModel().selectedRows() if i.row() < len(self.items)]

    def parent_folder(self) -> str | None:
        if is_remote(self.folder):
            host, path = split_remote(self.folder)
            if path in ("", "/"):
                return None
            head = path.rstrip("/").rpartition("/")[0]
            return f"{host}:{head or ('/' if path.startswith('/') else '')}"
        if ON_WINDOWS and os.path.splitdrive(self.folder)[1] in ("", "\\", "/"):
            return None  # koreň disku: „C:“ bez lomky by znamenalo pracovný priečinok appky, nie disk
        up = os.path.dirname(self.folder.rstrip("/\\")) or self.folder
        return None if os.path.normcase(up) == os.path.normcase(self.folder) else up

    def update_buttons(self) -> None:
        chosen = self.selected()
        self.up_button.setEnabled(self.parent_folder() is not None)
        self.show_button.setEnabled(len(chosen) == 1)
        self.trash_button.setEnabled(bool(chosen))

    def open_item(self) -> None:
        chosen = self.selected()
        if len(chosen) != 1:
            return
        if chosen[0][2]:
            self.folder = child_of(self.folder, chosen[0][0])
            self.load()
        else:
            self.show_item()

    def go_up(self) -> None:
        up = self.parent_folder()
        if up is not None:
            self.folder = up
            self.load()

    def show_item(self) -> None:
        chosen = self.selected()
        if len(chosen) == 1:
            self.target = (self.folder, chosen[0][0])
            self.accept()

    def trash(self) -> None:
        chosen = [c for c in self.selected() if SpaceUsage.plain_name(c[0])]
        if not chosen or is_remote(self.folder):
            return
        size = sum(c[1] for c in chosen)
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander",
                          T("Presunúť „%s“ do koša?") % chosen[0][0] if len(chosen) == 1 else T("Presunúť položky (%d) do koša?") % len(chosen),
                          parent=self)
        box.setInformativeText(T("Uvoľní sa približne %s, keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.") % human_size(size))
        go = box.addButton(T("Presunúť do koša"), QMessageBox.ButtonRole.AcceptRole)
        shred = None
        if shred_offered():
            shred = box.addButton(T("Prepísať a zmazať…"), QMessageBox.ButtonRole.DestructiveRole)
            box.setInformativeText(box.informativeText() + "\n\n" + T("Ponuku „Prepísať a zmazať“ vypnete v Nastaveniach → Súbory a prenosy → Súbory."))
        cancel = box.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
        box.setEscapeButton(cancel)
        self.trash_box = box   # pre testy
        box.exec()
        if shred is not None and box.clickedButton() is shred:
            def reloaded() -> None:
                self.trashed = True
                self.load()
                self.window_.left.reload()
                self.window_.right.reload()
            ShredDialog.start(self.window_, [os.path.join(self.folder, c[0]) for c in chosen], reloaded)
            return
        if box.clickedButton() is not go:
            return
        failed = [c[0] for c in chosen if not QFile.moveToTrash(os.path.join(self.folder, c[0]))]
        self.trashed = True
        self.load()
        # Ukáže sa po načítaní, inak by správu hneď prepísal súčet.
        self.notice = T("Do koša sa nepodarilo presunúť: %s") % ", ".join(failed) if failed else None

    def done(self, result: int) -> None:
        self.run += 1
        super().done(result)


class DuplicatesDialog(QDialog):
    found = Signal(int, object)
    progressed = Signal(int, str)

    def __init__(self, parent: QWidget, folder: str) -> None:
        super().__init__(parent)
        self.folder = folder
        self.groups: list = []
        self.marked: set[str] = set()
        self.run = 0
        self.searching = False
        self.target: tuple[str, str] | None = None
        self.trashed = False
        self.setWindowTitle(T("Hľadať duplicity"))
        self.resize(860, 540)
        title = QLabel(T("Hľadať duplicity"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        place = QLabel(T("Rovnaký obsah v priečinku %s a jeho podpriečinkoch") % folder)
        place.setStyleSheet("color: palette(placeholder-text)")
        self.table = QTableWidget(0, 2)
        self.table.setHorizontalHeaderLabels([T("Súbor"), T("Zmenené")])
        self.table.verticalHeader().hide()
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setSelectionMode(QAbstractItemView.SelectionMode.SingleSelection)
        self.table.horizontalHeader().setSectionResizeMode(0, QHeaderView.ResizeMode.Stretch)
        self.table.horizontalHeader().setSectionResizeMode(1, QHeaderView.ResizeMode.ResizeToContents)
        self.table.setTextElideMode(Qt.TextElideMode.ElideMiddle)
        self.table.itemChanged.connect(self._item_changed)
        self.table.itemSelectionChanged.connect(self.update_buttons)
        self.table.itemDoubleClicked.connect(lambda _item: self.show_file())
        self.status = QLabel(T("Hľadám…"))
        self.mark_button = QPushButton(T("Označiť všetky okrem najstaršieho"))
        self.mark_button.setToolTip(T("V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál)."))
        self.mark_button.clicked.connect(self.mark_all)
        self.show_button = QPushButton(T("Ukázať v paneli"))
        self.show_button.clicked.connect(self.show_file)
        self.panel_button = QPushButton(T("Všetky do panela"))
        self.panel_button.setToolTip(T("Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. Backspace sa vráti do priečinka."))
        self.panel_button.clicked.connect(self.to_panel)
        self.virtual: tuple[str, list[str]] | None = None
        self.trash_button = QPushButton(T("Presunúť označené do koša…"))
        self.trash_button.clicked.connect(self.trash)
        close = QPushButton(T("Zavrieť"))
        close.clicked.connect(self.reject)
        for button in (self.mark_button, self.show_button, self.panel_button, self.trash_button, close):
            button.setAutoDefault(False)
        # Stav na vlastnom riadku – vedľa piatich tlačidiel by sa nezmestil (ako na macOS).
        bottom = QHBoxLayout()
        for button in (self.mark_button, self.show_button, self.panel_button, self.trash_button):
            bottom.addWidget(button)
        bottom.addStretch(1)
        bottom.addWidget(close)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(place)
        layout.addWidget(self.table, 1)
        layout.addWidget(self.status)
        layout.addLayout(bottom)
        self.found.connect(self._found)
        self.progressed.connect(lambda run, text: run == self.run and self.status.setText(text))
        self.update_buttons()
        self.search()

    def search(self) -> None:
        self.run += 1
        run = self.run
        self.searching = True
        threading.Thread(target=lambda: self.found.emit(run, Duplicates.find(
            self.folder, lambda text: self.progressed.emit(run, text), lambda: run != self.run)), daemon=True).start()

    def _found(self, run: int, groups) -> None:
        if run != self.run:
            return
        self.searching = False
        self.groups = groups
        self.fill()

    def relative(self, path: str) -> str:
        return os.path.relpath(path, self.folder).replace(os.sep, "/")

    def fill(self) -> None:
        self.table.blockSignals(True)
        self.table.setRowCount(0)
        self.rows: list[tuple[int, int] | None] = []
        for g, group in enumerate(self.groups):
            row = self.table.rowCount()
            self.table.insertRow(row)
            header = QTableWidgetItem(f"{len(group)} × {human_size(group[0][1])}")
            font = header.font()
            font.setBold(True)
            header.setFont(font)
            header.setFlags(Qt.ItemFlag.ItemIsEnabled)
            self.table.setItem(row, 0, header)
            self.table.setSpan(row, 0, 1, 2)
            self.rows.append(None)
            for f, (path, _size, mtime, *_ident) in enumerate(group):
                row = self.table.rowCount()
                self.table.insertRow(row)
                item = QTableWidgetItem(self.relative(path))
                item.setToolTip(plain(path))
                item.setFlags(Qt.ItemFlag.ItemIsEnabled | Qt.ItemFlag.ItemIsSelectable | Qt.ItemFlag.ItemIsUserCheckable)
                item.setCheckState(Qt.CheckState.Checked if path in self.marked else Qt.CheckState.Unchecked)
                self.table.setItem(row, 0, item)
                date = QTableWidgetItem(QDateTime.fromSecsSinceEpoch(int(mtime)).toString("yyyy-MM-dd HH:mm"))
                date.setFlags(Qt.ItemFlag.ItemIsEnabled | Qt.ItemFlag.ItemIsSelectable)
                # Celý dátum aj v štýle Windows 11 (ten okolo textu pridáva viac miesta, než ráta „podľa obsahu“).
                metrics = self.table.fontMetrics()
                date.setSizeHint(QSize(metrics.horizontalAdvance(date.text()) + 24, metrics.height() + 8))
                self.table.setItem(row, 1, date)
                self.rows.append((g, f))
        self.table.blockSignals(False)
        self.update_status()
        self.update_buttons()

    def _item_changed(self, item: QTableWidgetItem) -> None:
        place = self.rows[item.row()] if item.row() < len(self.rows) else None
        if place is None or item.column() != 0:
            return
        path = self.groups[place[0]][place[1]][0]
        if item.checkState() == Qt.CheckState.Checked:
            self.marked.add(path)
        else:
            self.marked.discard(path)
        self.update_status()
        self.update_buttons()

    def update_status(self) -> None:
        if self.searching:
            return
        if not self.groups:
            self.status.setText(T("Žiadne duplicity sa nenašli."))
            return
        text = T("Skupín: %d, navyše zaberajú %s") % (len(self.groups), human_size(Duplicates.wasted(self.groups)))
        if self.marked:
            size = sum(item[1] for g in self.groups for item in g if item[0] in self.marked)
            text += " · " + T("označené: %d (%s)") % (len(self.marked), human_size(size))
        self.status.setText(text)

    def selected_place(self):
        rows = self.table.selectionModel().selectedRows()
        if not rows or rows[0].row() >= len(self.rows):
            return None
        return self.rows[rows[0].row()]

    def update_buttons(self) -> None:
        self.mark_button.setEnabled(bool(self.groups))
        self.panel_button.setEnabled(bool(self.groups))
        self.trash_button.setEnabled(bool(self.marked))
        self.show_button.setEnabled(self.selected_place() is not None)

    def mark_all(self) -> None:
        self.marked = {item[0] for g in self.groups for item in g[1:]}
        self.fill()

    def to_panel(self) -> None:
        paths = [item[0] for group in self.groups for item in group]
        if not paths:
            return
        self.virtual = (T("Duplicity (%d skupín)") % len(self.groups), paths)
        self.accept()

    def show_file(self) -> None:
        place = self.selected_place()
        if place is None:
            return
        path = self.groups[place[0]][place[1]][0]
        self.target = (os.path.dirname(path), os.path.basename(path))
        self.accept()

    def trash(self) -> None:
        # Nikdy nezmizne celá skupina: aspoň jeden súbor z každej musí ostať.
        if any(all(item[0] in self.marked for item in g) for g in self.groups):
            QMessageBox.warning(self, T("V niektorej skupine sú označené všetky súbory"),
                                T("Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova."))
            return
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Presunúť označené súbory (%d) do koša?") % len(self.marked), parent=self)
        box.setInformativeText(T("Z koša ich ešte môžete vrátiť."))
        go = box.addButton(T("Presunúť do koša"), QMessageBox.ButtonRole.AcceptRole)
        shred = None
        if shred_offered():
            shred = box.addButton(T("Prepísať a zmazať…"), QMessageBox.ButtonRole.DestructiveRole)
            box.setInformativeText(box.informativeText() + "\n\n" + T("Ponuku „Prepísať a zmazať“ vypnete v Nastaveniach → Súbory a prenosy → Súbory."))
        cancel = box.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
        box.setEscapeButton(cancel)
        self.trash_box = box   # pre testy
        box.exec()
        if shred is not None and box.clickedButton() is shred:
            paths = sorted(self.marked)

            def unchanged(item) -> bool:
                try:
                    info = os.lstat(item[0])
                except OSError:
                    return False
                return (stat.S_ISREG(info.st_mode) and info.st_size == item[1] and int(info.st_mtime) == int(item[2])
                        and (len(item) < 5 or (info.st_dev, info.st_ino) == (item[3], item[4])))
            for group in self.groups:
                if any(item[0] in self.marked for item in group) and (
                        not all(unchanged(item) for item in group if item[0] in self.marked)
                        or not any(unchanged(item) for item in group if item[0] not in self.marked)):
                    plain_warning(self, T("medzitým sa zmenil, nezmazaný"), "")
                    return

            def reloaded() -> None:
                gone = {path for path in paths if not os.path.lexists(path)}
                self.trashed = self.trashed or bool(gone)
                self.groups = [g for g in ([item for item in g if item[0] not in gone] for g in self.groups) if len(g) > 1]
                self.marked -= gone
                self.fill()
                main = self.parent()
                if hasattr(main, "left"):
                    main.left.reload()
                    main.right.reload()
            ShredDialog.start(self.parent(), paths, reloaded)
            return
        if box.clickedButton() is not go:
            return
        failed = {path for path in self.marked if not QFile.moveToTrash(path)}
        gone = self.marked - failed
        self.trashed = self.trashed or bool(gone)
        self.groups = [g for g in ([item for item in g if item[0] not in gone] for g in self.groups) if len(g) > 1]
        self.marked = failed
        self.fill()
        if failed:
            self.status.setText(T("Do koša sa nepodarilo presunúť: %d") % len(failed))

    def done(self, result: int) -> None:
        self.run += 1
        super().done(result)


TFTPFailed, TFTP, SerialFailed = rsc_devices.TFTPFailed, rsc_devices.TFTP, rsc_devices.SerialFailed


class TFTPDialog(QDialog):
    progressed = Signal(object, object)
    finished_transfer = Signal(object)

    def __init__(self, parent: QWidget, folder: str, file: str | None) -> None:
        super().__init__(parent)
        self.folder, self.file = folder, file
        self.running = False
        self.cancelled = False
        self.downloaded: str | None = None
        self.target = ""
        self.setWindowTitle(T("TFTP – zariadenie v sieti"))
        title = QLabel(T("TFTP – zariadenie v sieti"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        note = QLabel(T("Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti."))
        note.setWordWrap(True)
        note.setStyleSheet("color: palette(placeholder-text)")
        self.host = QLineEdit(Prefs.text("tftpHost", ""))
        self.host.setPlaceholderText("192.168.1.1")
        self.port = QLineEdit(str(Favorites.settings().value("tftpPort", 69)))
        self.port.setMaximumWidth(80)
        self.mode = QComboBox()
        self.mode.addItems([T("Odoslať súbor do zariadenia"), T("Stiahnuť súbor zo zariadenia")])
        if file is None:
            self.mode.setCurrentIndex(1)
            self.mode.model().item(0).setEnabled(False)
        self.mode.currentIndexChanged.connect(self.mode_changed)
        self.name = QLineEdit(os.path.basename(file) if file else "")
        self.name.setPlaceholderText(T("napr. firmware.bin"))
        form = QFormLayout()
        form.addRow(T("Zariadenie:"), self.host)
        form.addRow(T("Port:"), self.port)
        form.addRow(T("Smer:"), self.mode)
        form.addRow(T("Názov v zariadení:"), self.name)
        self.bar = QProgressBar()
        self.bar.setVisible(False)
        self.status = QLabel("")
        self.status.setWordWrap(True)
        close = QPushButton(T("Zavrieť"))
        close.setAutoDefault(False)
        close.clicked.connect(self.reject)
        self.go_button = QPushButton()
        self.go_button.setDefault(True)
        self.go_button.clicked.connect(self.go)
        bottom = QHBoxLayout()
        bottom.addStretch(1)
        bottom.addWidget(close)
        bottom.addWidget(self.go_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(note)
        layout.addLayout(form)
        layout.addWidget(self.bar)
        layout.addWidget(self.status)
        layout.addLayout(bottom)
        self.resize(560, 0)
        self.progressed.connect(self._progress)
        self.finished_transfer.connect(self._finished)
        self.mode_changed()

    _upload = False

    def uploading(self) -> bool:
        return self.mode.currentIndex() == 0

    def mode_changed(self, *_args) -> None:
        self.go_button.setText(T("Odoslať") if self.uploading() else T("Stiahnuť"))
        self.status.setText(T("Odošle sa: %s") % (self.file or "") if self.uploading() else T("Uloží sa do: %s") % self.folder)

    def go(self) -> None:
        if self.running:
            return
        host, name = self.host.text().strip(), self.name.text().strip()
        try:
            port = int(self.port.text().strip())
        except ValueError:
            port = 0
        if not 0 < port < 65536:
            self.status.setText(T("Port je číslo od 1 do 65535."))
            return
        if not re.fullmatch(r"[A-Za-z0-9.:%_-]+", host):
            self.status.setText(T("Zadajte adresu zariadenia, napr. 192.168.1.1."))
            return
        if not name or "\0" in name:
            self.status.setText(T("Zadajte názov súboru v zariadení."))
            return
        Prefs.set("tftpHost", host)
        Prefs.set("tftpPort", port)
        upload = self._upload = self.uploading()  # smer platí pre celý prenos, aj keby sa medzitým prepla voľba
        if not upload:
            local = TFTP.local_name(name)
            if local is None:
                self.status.setText(T("Zadajte názov súboru v zariadení."))
                return
            self.target = os.path.join(self.folder, local)
            if os.path.isdir(self.target) and not os.path.islink(self.target):
                self.status.setText(T("V priečinku je podpriečinok s menom „%s“ – zvoľte iný názov.") % local)
                return
            if os.path.exists(self.target) and QMessageBox.question(
                    self, T("„%s“ už v priečinku je") % local, T("Prepísať ho súborom zo zariadenia?")) != QMessageBox.StandardButton.Yes:
                return
        self.running, self.cancelled = True, False
        self.go_button.setEnabled(False)
        self.bar.setVisible(True)
        self.bar.setRange(0, 1000 if upload else 0)
        self.bar.setValue(0)
        self.status.setText(T("Odosielam…") if upload else T("Sťahujem…"))

        def work() -> None:
            report = lambda done, total: self.progressed.emit(done, total)  # noqa: E731
            try:
                if upload:
                    TFTP.put(self.file, host, port, name, report, lambda: self.cancelled)
                else:
                    TFTP.get(name, host, port, self.target, report, lambda: self.cancelled)
                self.finished_transfer.emit(None)
            except TFTPFailed as error:
                self.finished_transfer.emit(str(error))
            except OSError as error:
                self.finished_transfer.emit(str(error))
        threading.Thread(target=work, daemon=True).start()

    def _progress(self, done, total) -> None:
        if total:
            self.bar.setValue(int(done * 1000 / total))
        self.status.setText((T("Odosielam…") if self._upload else T("Sťahujem…")) + " " + human_size(done))

    def _finished(self, failure) -> None:
        self.running = False
        self.go_button.setEnabled(True)
        self.bar.setRange(0, 1000)
        self.bar.setValue(0 if failure else 1000)
        if failure:
            self.status.setText("✗ " + failure)
        elif self._upload:
            self.status.setText(T("✓ Odoslané."))
        else:
            self.downloaded = self.target
            self.status.setText(T("✓ Stiahnuté do „%s“.") % os.path.basename(self.target))

    def done(self, result: int) -> None:
        self.cancelled = True
        super().done(result)


class SerialConsole(rsc_devices.SerialConsole):
    """Sériová konzola zo spoločného modulu; okno ju otvára v termináli (Linux) alebo v PuTTY (Windows)."""

    @staticmethod
    def open(tool: str, port: str, speed: int, log: str | None) -> bool:
        """Spustí konzolu; na Linuxe v termináli s krátkou nápovedou pred ňou. False = terminál sa nenašiel."""
        command = SerialConsole.command(tool, port, speed, log)
        if SerialConsole.tool_name(tool) == "minicom":
            SerialConsole.write_minirc()
        if ON_WINDOWS:
            subprocess.Popen(command, cwd=str(Path.home()))  # noqa: S603 – PuTTY je okno, nie konzola
            return True
        wrapped = ["/bin/sh", "-c", 'printf "%s\\n" "$1"; sleep 2; shift; exec "$@"', "sh", SerialConsole.hint(tool)] + command
        return Terminals.open(None, wrapped)


class SerialConsoleDialog(QDialog):
    """Výber kábla a rýchlosti, „Otvoriť konzolu“. Ako SerialConsoleController na macOS."""
    detected = Signal(object)

    def __init__(self, parent: QWidget, folder: str | None) -> None:
        super().__init__(parent)
        self.folder = folder
        self.running = False
        self.closed = False
        self.known: list[tuple[str, str]] | None = None
        self.pending_log: str | None = None
        self.setWindowTitle(T("Sériová konzola"))
        title = QLabel(T("Sériová konzola"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        note = QLabel(T("Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál).")
                      if not ON_WINDOWS else
                      T("Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v PuTTY."))
        note.setWordWrap(True)
        note.setStyleSheet("color: palette(placeholder-text)")
        self.port = QComboBox()
        self.port.setMinimumWidth(380)
        self.speed = QComboBox()
        self.speed.addItem(T("Zistiť automaticky"), 0)
        for speed in SerialConsole.SPEEDS:
            self.speed.addItem(f"{speed} b/s", speed)
        try:
            saved = int(Favorites.settings().value("serialSpeed", 0) or 0)
        except (TypeError, ValueError):
            saved = 0
        self.speed.setCurrentIndex(max(0, self.speed.findData(saved)))
        self.log = QCheckBox(T("Uložiť záznam relácie do priečinka panela"))
        self.log.setChecked(folder is not None and Prefs.flag("serialLog"))
        self.log.setEnabled(folder is not None)
        if folder is None:
            self.log.setToolTip(T("Záznam sa ukladá do priečinka na disku – otvorte ho v paneli."))
        form = QFormLayout()
        form.addRow(T("Kábel:"), self.port)
        form.addRow(T("Rýchlosť:"), self.speed)
        form.addRow("", self.log)
        self.status = QLabel("")
        self.status.setWordWrap(True)
        self.status.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        close = QPushButton(T("Zavrieť"))
        close.setAutoDefault(False)
        close.clicked.connect(self.reject)
        self.open_button = QPushButton(T("Otvoriť konzolu"))
        self.open_button.setDefault(True)
        self.open_button.clicked.connect(self.open_console)
        bottom = QHBoxLayout()
        bottom.addStretch(1)
        bottom.addWidget(close)
        bottom.addWidget(self.open_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(note)
        layout.addLayout(form)
        layout.addWidget(self.status)
        layout.addLayout(bottom)
        self.resize(580, 0)
        self.detected.connect(self._detected)
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.refresh_ports)
        self.timer.start(1500)  # kábel zapojený až teraz sa ukáže sám
        self.refresh_ports()

    def done(self, result: int) -> None:
        self.closed = True
        self.timer.stop()
        super().done(result)

    def refresh_ports(self) -> None:
        found = SerialConsole.ports()
        if found == self.known:
            return
        previous = self.port.currentData() or Prefs.text("serialPort", "")
        # Kábel zapojený pri otvorenom okne má prednosť, inak naposledy použitý.
        appeared = next((p for p in found if p not in self.known), None) if self.known is not None else None
        self.known = found
        self.port.clear()
        for path, title in found:
            self.port.addItem(title, path)
        if not found:
            self.port.addItem(T("Nenašiel sa žiadny kábel – zapojte USB konzolový kábel"), None)
        wanted = appeared[0] if appeared else previous
        index = self.port.findData(wanted)
        if index >= 0:
            self.port.setCurrentIndex(index)
        self.port.setEnabled(bool(found))
        self.open_button.setEnabled(bool(found) and not self.running)

    def open_console(self) -> None:
        port = self.port.currentData()
        if self.running or not port:
            return
        tool = SerialConsole.tool()
        if not tool:
            if ON_WINDOWS:
                self._offer_putty()
            else:
                offer_packages(self, ["tio"], T("sériovú konzolu"), self.open_console)
            return
        if not ON_WINDOWS and not os.access(port, os.R_OK | os.W_OK):
            self.status.setText("✗ " + SerialConsole.access_hint(port))
            return
        chosen = int(self.speed.currentData() or 0)
        Prefs.set("serialPort", port)
        Prefs.set("serialSpeed", chosen)
        Prefs.set("serialLog", self.log.isChecked())
        log = SerialConsole.free_log_path(self.folder, port) if self.log.isChecked() and self.folder else None
        if chosen:
            self._launch(tool, port, chosen, log, "")
            return
        self.running = True
        self.open_button.setEnabled(False)
        self.status.setText(T("Zisťujem rýchlosť linky…"))

        def work() -> None:
            try:
                result = SerialConsole.detect(port, lambda: self.closed)
            except SerialFailed as error:
                result = str(error)
            except OSError as error:
                result = str(error)
            try:
                self.detected.emit((result, tool, port, log))
            except RuntimeError:  # okno sa medzitým zavrelo
                pass
        threading.Thread(target=work, daemon=True).start()

    def _detected(self, payload) -> None:
        result, tool, port, log = payload
        self.running = False
        self.open_button.setEnabled(bool(self.known))
        if self.closed:
            return
        if isinstance(result, str):
            self.status.setText("✗ " + result)
            return
        speed, reply = result
        if speed:
            note = T("✓ Rýchlosť %d b/s") % speed + (T(" – zariadenie odpovedá: %s") % reply if reply else "")
            self._launch(tool, port, speed, log, note)
        else:
            self._launch(tool, port, 9600, log, T("Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť."))

    def _launch(self, tool: str, port: str, speed: int, log: str | None, note: str) -> None:
        try:
            opened = SerialConsole.open(tool, port, speed, log)
        except OSError as error:
            self.status.setText("✗ " + str(error))
            return
        if not opened:
            self.status.setText("✗ " + T("Terminál sa nenašiel"))
            return
        hint = SerialConsole.hint(tool)
        self.status.setText((note or T("✓ Konzola je otvorená (%d b/s).") % speed) + ("\n" + hint if hint else ""))

    def _offer_putty(self) -> None:
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Na sériovú konzolu treba PuTTY"), parent=self)
        winget = shutil.which("winget")
        if winget:
            box.setInformativeText(T("Nainštalovať ho teraz cez winget? Potom znova kliknite na „Otvoriť konzolu“."))
            go = box.addButton(T("Nainštalovať"), QMessageBox.ButtonRole.AcceptRole)
            box.addButton(QMessageBox.StandardButton.Cancel)
            box.setDefaultButton(go)
        else:
            box.setInformativeText(T("Stiahnite ho z putty.org a nainštalujte."))
            go = None
        box.exec()
        if go is not None and box.clickedButton() is go:
            subprocess.Popen([winget, "install", "--id", "PuTTY.PuTTY", "-e"], creationflags=0x00000010)  # noqa: S603 – CREATE_NEW_CONSOLE


class Attributes:
    """Hromadná zmena dátumu zmeny a atribútov (len na čítanie, skrytý, spustiteľný), voliteľne aj obsahu priečinkov;
    dátum aj z EXIF fotky. To isté ako Attributes.swift na macOS."""
    LIMIT = 100_000

    @staticmethod
    def exif_date(path: str) -> float | None:
        """Dátum fotenia (DateTimeOriginal, inak DateTimeDigitized) z EXIF v JPEG alebo TIFF ako čas v sekundách."""
        try:
            if not Checksum.regular(path):  # rúra či zariadenie by okno zasekli
                return None
            with open(path, "rb") as handle:
                data = handle.read(256 * 1024)
        except OSError:
            return None
        if data[:2] == b"\xff\xd8":
            index = 2
            tiff = None
            while index + 4 <= len(data) and data[index] == 0xFF:
                marker, length = data[index + 1], int.from_bytes(data[index + 2:index + 4], "big")
                if marker == 0xE1 and data[index + 4:index + 10] == b"Exif\0\0":
                    tiff = data[index + 10:index + 2 + length]
                    break
                if marker in (0xDA, 0xD9):
                    break
                index += 2 + length
        elif data[:4] in (b"II*\0", b"MM\0*"):
            tiff = data
        else:
            return None
        if not tiff or len(tiff) < 8:
            return None
        order = "little" if tiff[:2] == b"II" else "big"

        def u16(at: int) -> int:
            return int.from_bytes(tiff[at:at + 2], order)

        def u32(at: int) -> int:
            return int.from_bytes(tiff[at:at + 4], order)

        def entries(offset: int):
            if offset + 2 > len(tiff):
                return
            for n in range(min(u16(offset), 512)):
                at = offset + 2 + n * 12
                if at + 12 > len(tiff):
                    return
                yield u16(at), u16(at + 2), u32(at + 4), at + 8

        exif_offset = next((u32(value) for tag, _t, _c, value in entries(u32(4)) if tag == 0x8769), None)
        if exif_offset is None:
            return None
        found = {}
        for tag, kind, count, value in entries(exif_offset):
            if tag in (0x9003, 0x9004) and kind == 2 and count >= 19:
                start = u32(value)
                found[tag] = tiff[start:start + 19].decode("ascii", "replace")
        text = found.get(0x9003) or found.get(0x9004)
        if not text:
            return None
        try:
            return time.mktime(time.strptime(text, "%Y:%m:%d %H:%M:%S"))
        except (ValueError, OverflowError):
            return None

    @staticmethod
    def expand(paths: list[str], recursive: bool) -> list[str]:
        result = []
        for path in paths:
            result.append(path)
            if recursive and os.path.isdir(path) and not os.path.islink(path):
                for where, dirs, files in os.walk(path):
                    for name in dirs + files:
                        result.append(os.path.join(where, name))
                        if len(result) >= Attributes.LIMIT:
                            return result
        return result

    @staticmethod
    def set_hidden(path: str, on: bool) -> None:
        if ON_WINDOWS:
            import ctypes
            attributes = ctypes.windll.kernel32.GetFileAttributesW(path)
            if attributes == 0xFFFFFFFF:
                raise OSError(T("Súbor sa nedá prečítať."))
            attributes = attributes | 0x2 if on else attributes & ~0x2
            if not ctypes.windll.kernel32.SetFileAttributesW(path, attributes):
                raise OSError(T("Súbor sa nedá zapísať."))
        elif sys.platform == "darwin":
            flags = os.stat(path).st_flags
            os.chflags(path, flags | stat.UF_HIDDEN if on else flags & ~stat.UF_HIDDEN)

    @staticmethod
    def apply(paths: list[str], date: str = "keep", when: float = 0.0, read_only: str = "keep", hidden: str = "keep",
              executable: str = "keep", recursive: bool = False) -> dict:
        """date: keep | now | exif | fixed (s `when`); ostatné: keep | on | off. Vráti počty a zlyhané cesty."""
        outcome = {"changed": 0, "without_exif": 0, "failed": []}
        for path in Attributes.expand(paths, recursive):
            try:
                info = os.lstat(path)
            except OSError:
                outcome["failed"].append(path)
                continue
            if stat.S_ISLNK(info.st_mode):
                continue
            is_dir = stat.S_ISDIR(info.st_mode)
            new_time = None
            if date == "now":
                new_time = time.time()
            elif date == "fixed":
                new_time = when
            elif date == "exif" and not is_dir:
                new_time = Attributes.exif_date(path)
                if new_time is None:
                    outcome["without_exif"] += 1
            mode = stat.S_IMODE(info.st_mode)
            original = mode
            if read_only == "on":
                mode &= ~0o222
            elif read_only == "off":
                mode |= 0o200
            if not is_dir and not ON_WINDOWS:
                if executable == "on":
                    mode |= 0o100 | (0o010 if mode & 0o040 else 0) | (0o001 if mode & 0o004 else 0)
                elif executable == "off":
                    mode &= ~0o111
            try:
                # Cez otvorený súbor bez nasledovania odkazu: podstrčený odkaz nič mimo nezmení. Dátum skôr než práva.
                if (new_time is not None or mode != original) and hasattr(os, "O_NOFOLLOW"):
                    handle = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | getattr(os, "O_NONBLOCK", 0))
                    try:
                        now = os.fstat(handle)
                        if (now.st_dev, now.st_ino) != (info.st_dev, info.st_ino) or not (
                                stat.S_ISREG(now.st_mode) or stat.S_ISDIR(now.st_mode)):
                            raise OSError(T("Súbor sa nedá zapísať."))
                        if new_time is not None:
                            os.utime(handle, (info.st_atime, new_time))
                        if mode != original:
                            os.fchmod(handle, mode)
                    finally:
                        os.close(handle)
                elif new_time is not None or mode != original:
                    if new_time is not None:
                        os.utime(path, (info.st_atime, new_time))
                    if mode != original:
                        os.chmod(path, mode)
                if hidden != "keep":
                    Attributes.set_hidden(path, hidden == "on")
            except OSError:
                outcome["failed"].append(path)
                continue
            if new_time is not None or mode != original or (hidden != "keep" and (ON_WINDOWS or sys.platform == "darwin")):
                outcome["changed"] += 1
        return outcome


class AttributesDialog(QDialog):
    def __init__(self, parent: QWidget, paths: list[str]) -> None:
        super().__init__(parent)
        self.paths = paths
        self.changed_any = False
        self.setWindowTitle(T("Zmeniť dátum a atribúty"))
        title = QLabel(T("Zmeniť dátum a atribúty"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        summary = QLabel(os.path.basename(paths[0]) if len(paths) == 1 else T("položiek: %d") % len(paths))
        summary.setStyleSheet("color: palette(placeholder-text)")
        self.date = QComboBox()
        self.date.addItems([T("Nemeniť"), T("Teraz"), T("Podľa EXIF (dátum fotenia)"), T("Nastaviť na:")])
        self.when = QDateTimeEdit()
        self.when.setCalendarPopup(True)
        self.when.setDisplayFormat("yyyy-MM-dd HH:mm:ss")
        try:
            self.when.setDateTime(QDateTime.fromSecsSinceEpoch(int(os.path.getmtime(paths[0]))))
        except OSError:
            self.when.setDateTime(QDateTime.currentDateTime())
        date_row = QHBoxLayout()
        date_row.addWidget(self.date)
        date_row.addWidget(self.when)
        self.switches = {}
        for key in ("read_only", "hidden", "executable"):
            combo = QComboBox()
            combo.addItems([T("Nemeniť"), T("Zapnúť"), T("Vypnúť")])
            combo.currentIndexChanged.connect(self.update_state)
            self.switches[key] = combo
        # Skrytý súbor na Linuxe je len bodka v názve; spustiteľnosť na Windowse určuje prípona.
        self.switches["hidden"].setEnabled(ON_WINDOWS or sys.platform == "darwin")
        self.switches["executable"].setEnabled(not ON_WINDOWS)
        self.recursive = QCheckBox(T("Aj všetko v označených priečinkoch"))
        self.recursive.setEnabled(any(os.path.isdir(p) for p in paths))
        self.date.currentIndexChanged.connect(self.update_state)
        form = QFormLayout()
        form.addRow(T("Dátum zmeny:"), date_row)
        form.addRow(T("Len na čítanie:"), self.switches["read_only"])
        form.addRow(T("Skrytý:"), self.switches["hidden"])
        form.addRow(T("Spustiteľný:"), self.switches["executable"])
        form.addRow("", self.recursive)
        self.status = QLabel("")
        self.status.setWordWrap(True)
        close = QPushButton(T("Zavrieť"))
        close.setAutoDefault(False)
        close.clicked.connect(self.reject)
        self.apply_button = QPushButton(T("Použiť"))
        self.apply_button.setDefault(True)
        self.apply_button.clicked.connect(self.apply)
        bottom = QHBoxLayout()
        bottom.addStretch(1)
        bottom.addWidget(close)
        bottom.addWidget(self.apply_button)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(summary)
        layout.addLayout(form)
        layout.addWidget(self.status)
        layout.addLayout(bottom)
        self.update_state()

    def choice(self, key: str) -> str:
        return ("keep", "on", "off")[self.switches[key].currentIndex()]

    def update_state(self, *_args) -> None:
        self.when.setEnabled(self.date.currentIndex() == 3)
        self.apply_button.setEnabled(self.date.currentIndex() != 0 or any(c.currentIndex() for c in self.switches.values()))

    def apply(self) -> None:
        outcome = Attributes.apply(self.paths, ("keep", "now", "exif", "fixed")[self.date.currentIndex()],
                                   self.when.dateTime().toSecsSinceEpoch(), self.choice("read_only"), self.choice("hidden"),
                                   self.choice("executable"), self.recursive.isChecked() and self.recursive.isEnabled())
        self.changed_any = self.changed_any or outcome["changed"] > 0
        text = T("Zmenené: %d") % outcome["changed"]
        if outcome["without_exif"]:
            text += " · " + T("bez dátumu v EXIF: %d") % outcome["without_exif"]
        if outcome["failed"]:
            text += " · " + T("nepodarilo sa: %d (napr. %s)") % (len(outcome["failed"]), os.path.basename(outcome["failed"][0]))
        self.status.setText(text)


class NearbySearch(QObject):
    """Výsledok hľadania v sieti pre jedno okno „Pripojiť sa k serveru“ (zanikne s ním)."""
    found = Signal(object)


class Discovery:
    """Počítače v miestnej sieti ohlásené cez mDNS / DNS-SD (SSH, SFTP, SMB) – malý klient bez ďalších knižníc.
    Otázka ide z obyčajného portu, takže zariadenia odpovedajú priamo naň (RFC 6762, 6.7). To isté ako
    Discovery.swift na macOS."""
    TYPES = {"_ssh._tcp.local": "ssh", "_sftp-ssh._tcp.local": "ssh", "_smb._tcp.local": "smb"}
    HOST_OK = re.compile(r"^[A-Za-z0-9._-]+$")

    @staticmethod
    def query() -> bytes:
        packet = struct.pack("!HHHHHH", 0, 0, len(Discovery.TYPES), 0, 0, 0)
        for name in Discovery.TYPES:
            packet += b"".join(bytes([len(p)]) + p.encode() for p in name.split(".")) + b"\0" + struct.pack("!HH", 12, 1)
        return packet

    @staticmethod
    def read_name(data: bytes, offset: int) -> tuple[str, int]:
        """Meno z paketu aj so skrátením (kompresiou); vráti meno a pozíciu za ním."""
        labels, end, jumps = [], None, 0
        while offset < len(data):
            length = data[offset]
            if length == 0:
                offset += 1
                break
            if length & 0xC0 == 0xC0:
                if offset + 1 >= len(data) or jumps > 20:
                    raise ValueError("bad name")
                end = end if end is not None else offset + 2
                offset = ((length & 0x3F) << 8) | data[offset + 1]
                jumps += 1
                continue
            labels.append(data[offset + 1:offset + 1 + length].decode("utf-8", "replace"))
            offset += 1 + length
        else:
            raise ValueError("bad name")
        return ".".join(labels), end if end is not None else offset

    @staticmethod
    def parse(data: bytes, records: dict) -> None:
        """Záznamy PTR, SRV a A z odpovede do `records` (ptr: typ → inštancie, srv: inštancia → (cieľ, port), a: meno → IP)."""
        if len(data) < 12:
            return
        counts = struct.unpack("!HHHH", data[4:12])
        offset = 12
        for _ in range(counts[0]):
            _name, offset = Discovery.read_name(data, offset)
            offset += 4
        for _ in range(counts[1] + counts[2] + counts[3]):
            name, offset = Discovery.read_name(data, offset)
            if offset + 10 > len(data):
                return
            kind, _klass, _ttl, length = struct.unpack("!HHIH", data[offset:offset + 10])
            start = offset + 10
            offset = start + length
            if offset > len(data):
                return
            lower = name.lower()
            if kind == 12:
                records["ptr"].setdefault(lower, set()).add(Discovery.read_name(data, start)[0])
            elif kind == 33 and length >= 7:
                port = struct.unpack("!H", data[start + 4:start + 6])[0]
                records["srv"][lower] = (Discovery.read_name(data, start + 6)[0], port)
            elif kind == 1 and length == 4:
                records["a"][lower] = socket.inet_ntoa(data[start:start + 4])

    @staticmethod
    def results(records: dict) -> list[tuple[str, str, int, str]]:
        """(názov, adresa, port, „ssh“/„smb“), zoradené podľa názvu."""
        found = set()
        for service, kind in Discovery.TYPES.items():
            for instance in records["ptr"].get(service, ()):
                target = records["srv"].get(instance.lower())
                if not target:
                    continue
                host = target[0].rstrip(".")
                if not Discovery.HOST_OK.match(host):
                    host = records["a"].get(target[0].lower(), "")
                if host and Discovery.HOST_OK.match(host):
                    label = instance[:-len(service) - 1] if instance.lower().endswith("." + service) else instance
                    found.add((label, host, target[1], kind))
        return sorted(found, key=lambda item: (folded(item[0]), item[3]))

    @staticmethod
    def avahi_unescape(text: str) -> str:
        """avahi-browse -p píše bajty mimo ASCII ako \\DDD (desiatkovo) – napr. „u\\197\\190“ → „už“."""
        raw = re.sub(rb"\\(\d{3})", lambda m: bytes([int(m.group(1))]), text.encode("utf-8", "surrogateescape"))
        return raw.decode("utf-8", "replace")

    @staticmethod
    def parse_avahi(output: str) -> list[tuple[str, str, int, str]]:
        """Riadky „=;rozhranie;IPv4;meno;typ;doména;počítač;adresa;port;txt“ z avahi-browse -rpkt."""
        found = set()
        for line in output.splitlines():
            parts = line.split(";")
            if len(parts) < 9 or parts[0] != "=":
                continue
            kind = Discovery.TYPES.get(parts[4] + ".local")
            host = parts[6].rstrip(".")
            if not Discovery.HOST_OK.match(host):
                host = parts[7]
            try:
                port = int(parts[8])
            except ValueError:
                continue
            if kind and Discovery.HOST_OK.match(host):
                found.add((Discovery.avahi_unescape(parts[3]), host, port, kind))
        return sorted(found, key=lambda item: (folded(item[0]), item[3]))

    @staticmethod
    def search(seconds: float = 2.5) -> list[tuple[str, str, int, str]]:
        """Linux s avahi: systémový démon (firewall nevadí). Inak vlastná otázka mDNS: s portom 5353, keď sa dá
        (odpovede chodia multicastom), inak z náhodného portu (odpoveď príde priamo, ak ju firewall pustí)."""
        avahi = shutil.which("avahi-browse") if not ON_WINDOWS else None
        if avahi:
            found = []
            for service in Discovery.TYPES:
                try:
                    done = subprocess.run([avahi, "-rpkt", service[:-len(".local")]], capture_output=True, text=True,
                                          timeout=seconds + 3, errors="replace")
                    found += Discovery.parse_avahi(done.stdout)
                except (OSError, subprocess.SubprocessError):
                    pass
            if found:
                return sorted(set(found), key=lambda item: (folded(item[0]), item[3]))
        records = {"ptr": {}, "srv": {}, "a": {}}
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            if hasattr(socket, "SO_REUSEPORT"):
                try:
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
                except OSError:
                    pass
            try:
                sock.bind(("", 5353))
                sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP,
                                socket.inet_aton("224.0.0.251") + socket.inet_aton("0.0.0.0"))
            except OSError:
                pass  # port 5353 má iný program – ostane náhodný port
            sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 255)
            sock.settimeout(0.3)
            packet = Discovery.query()
            deadline = time.monotonic() + seconds
            sent = 0
            while time.monotonic() < deadline:
                if sent < 3 and time.monotonic() > deadline - seconds + sent * 0.8:
                    try:
                        sock.sendto(packet, ("224.0.0.251", 5353))
                    except OSError:
                        pass
                    sent += 1
                try:
                    data, _sender = sock.recvfrom(9000)
                except (socket.timeout, OSError):
                    continue
                try:
                    Discovery.parse(data, records)
                except (ValueError, struct.error, IndexError):
                    continue
        finally:
            sock.close()
        return Discovery.results(records)


class Options(QWidget):
    """Voľby prenosu pod panelmi, tie isté ako na macOS; pamätajú sa medzi spusteniami."""

    changed = Signal()

    def __init__(self, settings: QSettings) -> None:
        super().__init__()
        self.settings = settings

        def box(title: str, key: str, default: bool, tip: str = "") -> QCheckBox:
            check = QCheckBox(T(title))
            check.setChecked(settings.value("option/" + key, default, type=bool))
            check.setToolTip(T(tip) if tip else "")
            check.setFocusPolicy(Qt.FocusPolicy.NoFocus)
            check.toggled.connect(lambda on, k=key: settings.setValue("option/" + k, on))
            check.toggled.connect(lambda _on: self.changed.emit())
            return check

        self.verify = box("Po prenose overiť", "verify", True,
                          "Po prenose spustí druhý prechod s kontrolnými súčtami. Pri presune sa zdroj zmaže až po úspešnom overení.")
        # Skúška nanečisto sa nepamätá: po reštarte by prekvapila, že sa nič neprenáša.
        self.dry_run = QCheckBox(T("Skúška nanečisto"))
        self.dry_run.setToolTip(T("Nič sa nezmení, iba sa vypíše, čo by sa stalo."))
        self.dry_run.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.dry_run.toggled.connect(lambda _on: self.changed.emit())
        self.limit = QDoubleSpinBox()
        self.limit.setRange(0, 10000)
        self.limit.setDecimals(1)
        self.limit.setButtonSymbols(QDoubleSpinBox.ButtonSymbols.NoButtons)
        self.limit.setAlignment(Qt.AlignmentFlag.AlignRight)
        self.limit.setMaximumWidth(70)
        self.limit.setToolTip(T("0 = bez limitu."))
        self.limit.setValue(float(settings.value("option/limit", 0.0, type=float)))
        self.limit.valueChanged.connect(lambda value: settings.setValue("option/limit", value))
        self.limit.valueChanged.connect(lambda _value: self.changed.emit())
        first = QHBoxLayout()
        first.setContentsMargins(0, 0, 0, 0)
        first.setSpacing(18)
        first.addWidget(self.verify)
        first.addWidget(self.dry_run)
        first.addStretch(1)
        limit_row = QHBoxLayout()
        limit_row.setSpacing(6)
        limit_row.addWidget(QLabel(T("Limit")))
        limit_row.addWidget(self.limit)
        limit_row.addWidget(QLabel("MB/s"))
        first.addLayout(limit_row)

        self.more_toggle = QToolButton()
        self.more_toggle.setText(T("Ďalšie voľby"))
        self.more_toggle.setCheckable(True)
        self.more_toggle.setAutoRaise(True)
        self.more_toggle.setToolButtonStyle(Qt.ToolButtonStyle.ToolButtonTextBesideIcon)
        self.more_toggle.setArrowType(Qt.ArrowType.RightArrow)
        self.more_toggle.setFocusPolicy(Qt.FocusPolicy.NoFocus)

        self.archive = box("Archívny režim (-a)", "archive", True, "Zachová práva, vlastníka a časy.")
        self.partial = box("Naviazať na čiastočné súbory (--partial)", "partial", True)
        self.compress = box("Kompresia (-z)", "compress", False, "Užitočné pri prenose cez sieť.")
        self.checksum = box("Porovnávať kontrolným súčtom (--checksum)", "checksum", False,
                            "Zmeny zisťuje obsahom namiesto veľkosti a času. Pomalšie.")
        self.xattrs = box("Rozšírené atribúty (xattr)", "xattrs", False)
        self.ds_store = box("Vynechať .DS_Store", "dsStore", True)
        self.excludes = QLineEdit(settings.value("option/excludes", "", type=str))
        self.excludes.setPlaceholderText(T("vzory oddelené čiarkou, napr. *.tmp, node_modules"))
        self.excludes.editingFinished.connect(lambda: settings.setValue("option/excludes", self.excludes.text()))
        self.excludes.textChanged.connect(lambda _text: self.changed.emit())
        self.extra = QLineEdit(settings.value("option/extra", "", type=str))
        self.extra.setPlaceholderText(T("napr. --max-size=2G"))
        self.extra.editingFinished.connect(lambda: settings.setValue("option/extra", self.extra.text()))
        self.extra.textChanged.connect(lambda _text: self.changed.emit())
        self.more = QWidget()
        more_layout = QVBoxLayout(self.more)
        more_layout.setContentsMargins(18, 0, 0, 0)
        more_layout.setSpacing(6)
        for group in ((self.archive, self.partial, self.compress), (self.checksum, self.xattrs, self.ds_store)):
            row = QHBoxLayout()
            row.setSpacing(18)
            for check in group:
                row.addWidget(check)
            row.addStretch(1)
            more_layout.addLayout(row)
        form = QFormLayout()
        form.setContentsMargins(0, 0, 0, 0)
        # ✨ pri poli Vynechať: opíšte slovami, čo vynechať, a AI doplní masky (len keď je AI cez API zapnutá).
        self.ai_exclude = QToolButton()
        self.ai_exclude.setText("✨")
        self.ai_exclude.setAutoRaise(True)
        self.ai_exclude.setToolTip(T("Opísať slovami, čo vynechať (AI)"))
        self.ai_exclude.setVisible(AIAPI.ready())
        self.ai_exclude.clicked.connect(self.ask_excludes)
        excludes_row = QHBoxLayout()
        excludes_row.setContentsMargins(0, 0, 0, 0)
        excludes_row.addWidget(self.excludes, 1)
        excludes_row.addWidget(self.ai_exclude)
        form.addRow(T("Vynechať"), excludes_row)
        form.addRow(T("Vlastné parametre"), self.extra)
        more_layout.addLayout(form)

        def toggled(on: bool) -> None:
            self.more.setVisible(on)
            self.more_toggle.setArrowType(Qt.ArrowType.DownArrow if on else Qt.ArrowType.RightArrow)
            settings.setValue("option/more", on)
        self.more_toggle.toggled.connect(toggled)
        self.more.setVisible(False)
        self.more_toggle.setChecked(settings.value("option/more", False, type=bool))

        layout = QVBoxLayout(self)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(6)
        layout.addLayout(first)
        layout.addWidget(self.more_toggle, 0, Qt.AlignmentFlag.AlignLeft)
        layout.addWidget(self.more)
        # Príkaz, ktorý by sa spustil pri kopírovaní (dá sa označiť a skopírovať).
        self.preview = QLineEdit()
        self.preview.setReadOnly(True)
        self.preview.setFrame(False)
        self.preview.setFocusPolicy(Qt.FocusPolicy.ClickFocus)
        self.preview.setToolTip(T("Príkaz, ktorý by sa spustil pri kopírovaní"))
        mono = QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont)
        mono.setPointSizeF(max(7.0, self.font().pointSizeF() * 0.85))
        self.preview.setFont(mono)
        self.preview.setStyleSheet("QLineEdit { background: transparent; color: palette(placeholder-text); }")
        layout.addWidget(self.preview)

    def refresh_ai(self) -> None:
        self.ai_exclude.setVisible(AIAPI.ready())

    def add_excludes(self, obj: dict) -> list[str]:
        """Nové masky z odpovede AI sa pridajú k poľu Vynechať (už zadané sa nezdvoja); vráti pridané."""
        patterns = AIAPI.exclude_patterns(obj)
        if not patterns:
            raise AIAPI.Failure(T("AI nenavrhla žiadne masky."))
        current = [p.strip() for p in self.excludes.text().split(",") if p.strip()]
        added = [p for p in patterns if p not in current]
        self.excludes.setText(", ".join(current + added))
        return added

    def ask_excludes(self) -> None:
        """Malé okno „Čo vynechať?“: veta → masky do poľa Vynechať (odošle sa len veta)."""
        dialog = QDialog(self)
        dialog.setWindowTitle(T("Čo vynechať?"))
        title = QLabel(T("Čo vynechať?"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)
        row = AIFillRow(T("napr. bez node_modules, dočasných súborov a videí"), "You write rsync exclude patterns for a file manager.",
                        AIAPI.EXCLUDE_SCHEMA, AIAPI.exclude_prompt)

        def apply(obj: dict) -> str:
            added = self.add_excludes(obj)
            if added:
                QTimer.singleShot(900, dialog.accept)  # po chvíli sa okno zavrie, poznámka je ešte vidieť
            return T("Doplnené: %s") % " ".join(added)
        row.apply = apply
        row.setVisible(True)
        layout = QVBoxLayout(dialog)
        layout.addWidget(title)
        layout.addWidget(row)
        dialog.setMinimumWidth(460)
        dialog.exec()

    def flags(self) -> list[str]:
        """Prepínače pre jadro (`--headless`)."""
        flags: list[str] = []
        if self.excludes.text().strip():
            flags += ["--excludes", self.excludes.text().strip()]
        if self.extra.text().strip():
            flags += ["--extra-args", self.extra.text().strip()]
        if self.limit.value() > 0:
            flags += ["--bw", f"{self.limit.value():g}"]
        for check, flag, when in ((self.verify, "--no-verify", False), (self.dry_run, "--dry-run", True),
                                  (self.archive, "--no-archive", False), (self.partial, "--no-partial", False),
                                  (self.compress, "--compress", True), (self.checksum, "--checksum-compare", True),
                                  (self.xattrs, "--xattrs", True), (self.ds_store, "--keep-ds-store", False)):
            if check.isChecked() == when:
                flags.append(flag)
        return flags


class RemoteEditor(QObject):
    """Úprava súborov na serveri: súbor sa stiahne do dočasného priečinka, otvorí v editore
    a po každom uložení sa nahrá späť. Sledovanie trvá, kým appka beží."""

    status = Signal(str)
    failure = Signal(str, str)

    def __init__(self, parent: QObject) -> None:
        super().__init__(parent)
        self.root = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "rsync-commander" / "edit"
        # Zvyšky z minulého behu už nikto nesleduje.
        shutil.rmtree(self.root, ignore_errors=True)
        self.sessions: list[dict] = []
        self.open_editor = open_in_editor
        self.timer = QTimer(self)
        self.timer.setInterval(1000)
        self.timer.timeout.connect(self.check)

    @staticmethod
    def state(path: Path) -> tuple[int, int] | None:
        try:
            info = os.lstat(path)
        except OSError:
            return None
        # Len obyčajný súbor: odkaz zo servera by editor zaviedol k inému súboru na tomto počítači.
        if not stat.S_ISREG(info.st_mode):
            return None
        return info.st_mtime_ns, info.st_size

    def _engine(self, arguments: list[str], done) -> None:
        """Jeden súbor tam alebo späť cez jadro (to isté ssh, port aj kľúč ako pri prenosoch)."""
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())

        def finished(code, _status) -> None:
            lines = bytes(process.readAllStandardOutput()).decode("utf-8", "replace").split("\n")
            process.deleteLater()
            result = {}
            for line in reversed(lines):
                try:
                    result = json.loads(line)
                    break
                except json.JSONDecodeError:
                    continue
            done(code == 0 and bool(result.get("ok")), result.get("error") or result.get("text") or f"rsync {code}")
        process.finished.connect(finished)
        process.start(ENGINE, [*ENGINE_LANGUAGE, "--headless", "copy", *arguments, "--json", "--no-verify", "--no-partial"])

    def edit(self, remote: str) -> None:
        existing = next((s for s in self.sessions if s["remote"] == remote), None)
        if existing:
            self.open_editor([str(existing["local"])])
            return
        folder = self.root / uuid.uuid4().hex
        try:
            folder.mkdir(mode=0o700, parents=True)
        except OSError as error:
            self.failure.emit(T("Súbor sa nepodarilo stiahnuť"), str(error))
            return
        name = os.path.basename(split_remote(remote)[1])
        self.status.emit(T("Sťahujem %s zo servera…") % name)

        def downloaded(ok: bool, message: str) -> None:
            local = folder / name
            state = self.state(local)
            if not ok or state is None:
                if ok and os.path.lexists(local):
                    message = T("Na serveri je to odkaz alebo zvláštny súbor, nie obyčajný súbor.")
                shutil.rmtree(folder, ignore_errors=True)
                self.failure.emit(T("Súbor sa nepodarilo stiahnuť"), message)
                return
            self.sessions.append({"remote": remote, "local": local, "state": state, "uploading": False})
            self.timer.start()
            problem = self.open_editor([str(local)])
            if problem:
                self.failure.emit(T("Súbor sa nepodarilo otvoriť"), problem)
                return
            self.status.emit(T("%s: otvorené v editore. Po každom uložení sa nahrá späť na server.") % name)
        self._engine([str(folder), remote], downloaded)

    def check(self) -> None:
        # Časovač namiesto sledovania súboru: editory často ukladajú tak, že súbor nahradia novým.
        for session in self.sessions:
            state = self.state(session["local"])
            if session["uploading"] or state is None or state == session["state"]:
                continue
            session["state"] = state
            self.upload(session)

    def upload(self, session: dict) -> None:
        session["uploading"] = True
        host, path = split_remote(session["remote"])
        name = os.path.basename(path)
        self.status.emit(T("Nahrávam %s na server…") % name)
        parent = os.path.dirname(path)
        target = f"{host}:{parent}" if parent else f"{host}:"

        def uploaded(ok: bool, message: str) -> None:
            session["uploading"] = False
            if ok:
                self.status.emit(T("✓ %s nahrané na server (%s)") % (name, time.strftime("%H:%M:%S")))
            else:
                self.status.emit(T("✗ %s sa nepodarilo nahrať na server") % name)
                self.failure.emit(T("Zmeny sa nepodarilo nahrať na server"), f"{session['remote']}\n\n{message}\n\n"
                                  + T("Súbor ostáva otvorený v editore – po ďalšom uložení sa nahrávanie skúsi znova."))
        # --ignore-times: nahrať vždy, aj keď má súbor po úprave rovnakú veľkosť a čas v tej istej sekunde.
        self._engine([target, str(session["local"]), "--extra-args", "--ignore-times"], uploaded)


class CompareDialog(QDialog):
    """Rozdiely medzi panelmi: pri každom súbore zaškrtávacie políčko a smer prenosu (ako na macOS)."""

    STATES = {"onlyLeft": ("len vľavo", "len vľavo"), "onlyRight": ("len vpravo", "len vpravo"),
              "newerLeft": ("novší vľavo", "novší vľavo – prepíše sa starším"),
              "newerRight": ("novší vpravo – prepíše sa starším", "novší vpravo"),
              "differs": ("líši sa, rovnaký čas", "líši sa, rovnaký čas")}

    def __init__(self, parent: QWidget, left: str, right: str, options: "Options") -> None:
        super().__init__(parent)
        self.left, self.right, self.options = left, right, options
        self.items: list[dict] = []
        self.jobs: list[Job] = []
        self.process: QProcess | None = None
        self.setWindowTitle(T("Porovnanie priečinkov"))
        self.resize(820, 540)
        self.setMinimumSize(640, 360)

        def dim(text: str) -> QLabel:
            label = QLabel(text)
            label.setStyleSheet("color: palette(placeholder-text)")
            label.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
            return label

        title = QLabel(T("Porovnanie priečinkov"))
        font = title.font()
        font.setBold(True)
        title.setFont(font)

        check_all = QPushButton(T("Označiť všetko"))
        check_all.clicked.connect(lambda: self.set_checked(True, range(len(self.items))))
        check_none = QPushButton(T("Zrušiť označenie"))
        check_none.clicked.connect(lambda: self.set_checked(False, range(len(self.items))))
        self.checksum = QCheckBox(T("Porovnať aj obsah súborov (kontrolné súčty, pomalšie)"))
        self.checksum.setToolTip(T("Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny."))
        self.again = QPushButton(T("Porovnať znova"))
        self.again.clicked.connect(self.start)
        # Zhrnutie rozdielov cez AI: odošlú sa len cesty a druh rozdielu, nie obsah súborov (najprv sa ukáže čo).
        self.summarize = QPushButton(T("Zhrnúť (AI)"))
        self.summarize.setAutoDefault(False)
        self.summarize.setEnabled(False)
        self.summarize.setVisible(AIAPI.ready())
        self.summarize.clicked.connect(self.summarize_ai)
        tools = QHBoxLayout()
        tools.addWidget(check_all)
        tools.addWidget(check_none)
        tools.addStretch(1)
        tools.addWidget(self.checksum)
        tools.addWidget(self.summarize)
        tools.addWidget(self.again)

        self.table = QTableWidget(0, 4)
        self.table.setHorizontalHeaderLabels(["", T("Smer"), T("Súbor"), T("Stav")])
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setSelectionMode(QAbstractItemView.SelectionMode.ExtendedSelection)
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.table.setAlternatingRowColors(True)
        self.table.setShowGrid(False)
        self.table.verticalHeader().hide()
        self.table.verticalHeader().setDefaultSectionSize(self.fontMetrics().height() + 8)
        header = self.table.horizontalHeader()
        header.setDefaultAlignment(Qt.AlignmentFlag.AlignLeft | Qt.AlignmentFlag.AlignVCenter)
        header.setHighlightSections(False)
        header.setSectionResizeMode(0, QHeaderView.ResizeMode.ResizeToContents)
        header.setSectionResizeMode(1, QHeaderView.ResizeMode.ResizeToContents)
        header.setSectionResizeMode(2, QHeaderView.ResizeMode.Stretch)
        header.setSectionResizeMode(3, QHeaderView.ResizeMode.ResizeToContents)
        self.table.cellClicked.connect(self._clicked)
        self.table.itemChanged.connect(self._item_changed)
        space = QShortcut(QKeySequence("Space"), self.table, activated=self.toggle_selected)
        space.setContext(Qt.ShortcutContext.WidgetShortcut)

        self.status = dim("")
        hint = dim(T("Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže."))
        hint.setWordWrap(True)
        close = QPushButton(T("Zavrieť"))
        close.setAutoDefault(False)
        close.clicked.connect(self.reject)
        self.sync = QPushButton(T("Synchronizovať označené"))
        self.sync.setDefault(True)
        self.sync.clicked.connect(self.synchronize)
        for button in (check_all, check_none, self.again):
            button.setAutoDefault(False)
        bottom = QHBoxLayout()
        bottom.addWidget(hint, 1)
        bottom.addWidget(close)
        bottom.addWidget(self.sync)

        layout = QVBoxLayout(self)
        layout.setContentsMargins(18, 18, 18, 18)
        layout.addWidget(title)
        layout.addWidget(dim(T("Vľavo: %s") % left))
        layout.addWidget(dim(T("Vpravo: %s") % right))
        layout.addSpacing(4)
        layout.addLayout(tools)
        layout.addWidget(self.table, 1)
        layout.addWidget(self.status)
        layout.addSpacing(6)
        layout.addLayout(bottom)
        self.filling = False
        # True, keď je posledné porovnanie dokončené (aj neúspešne).
        self.compared = False
        QTimer.singleShot(0, self.start)

    # Porovnanie

    def summarize_ai(self) -> None:
        if not self.items:
            return
        prompt = AIAPI.compare_prompt(self.left, self.right, self.items)
        language = LANGUAGE_TITLES.get(LANG_CODE, "English")
        self.ai_review = AIAnswerDialog.review(
            self, T("Zhrnutie porovnania"), f"You explain folder comparisons for users of a file manager. Answer in {language}.",
            prompt, prompt, T("Odošlú sa len cesty rozdielov (%d), nie obsah súborov, do %s.")
            % (min(len(self.items), 300), AIAPI.endpoint_host(AIAPI.provider())), str(Path.home()))

    def start(self) -> None:
        self.stop()
        self.compared = False
        self.items = []
        self.summarize.setEnabled(False)
        self.fill()
        self.status.setText(T("Porovnávam…"))
        self.again.setEnabled(False)
        self.sync.setEnabled(False)
        if not ENGINE:
            self.status.setText(T("Jadro rsynccommander sa nenašlo"))
            return
        arguments = [*ENGINE_LANGUAGE, "--compare", self.left, self.right, "--json"]
        if self.checksum.isChecked():
            arguments.append("--checksum")
        # Porovnanie berie tie isté voľby ako prenos: archívny režim a čo sa vynecháva.
        if not self.options.archive.isChecked():
            arguments.append("--no-archive")
        if not self.options.ds_store.isChecked():
            arguments.append("--keep-ds-store")
        if self.options.excludes.text().strip():
            arguments += ["--excludes", self.options.excludes.text().strip()]
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())
        process.finished.connect(lambda *_: self._finished(process))
        self.process = process
        process.start(ENGINE, arguments)

    def stop(self) -> None:
        if self.process:
            process, self.process = self.process, None
            process.kill()
            process.waitForFinished(2000)

    def _finished(self, process: QProcess) -> None:
        if process is not self.process:
            return
        self.process = None
        self.compared = True
        self.again.setEnabled(True)
        raw = bytes(process.readAllStandardOutput()).decode("utf-8", "replace").strip()
        try:
            answer = json.loads(raw.split("\n")[-1]) if raw else {"error": bytes(process.readAllStandardError()).decode("utf-8", "replace").strip() or "?"}
        except (json.JSONDecodeError, IndexError):
            answer = {"error": raw[:300] or "?"}
        self.items = [i for i in answer.get("items", []) if isinstance(i, dict) and i.get("kind") in self.STATES]
        self.summarize.setEnabled(bool(self.items))
        self.fill()
        if answer.get("error"):
            self.status.setText(T("Porovnanie zlyhalo: %s") % answer["error"])
        else:
            self.update_status()

    # Tabuľka

    @staticmethod
    def can_flip(item: dict) -> bool:
        # Pri súbore, ktorý je len na jednej strane, sa smer zmeniť nedá.
        return item["kind"] not in ("onlyLeft", "onlyRight")

    def fill(self) -> None:
        self.filling = True
        self.table.setRowCount(len(self.items))
        for row in range(len(self.items)):
            for column in range(4):
                self.table.setItem(row, column, QTableWidgetItem())
            # Nejednoznačný názov (nový riadok) sa označiť nedá – synchronizovať sa nesmie.
            flags = Qt.ItemFlag.ItemIsEnabled | Qt.ItemFlag.ItemIsSelectable
            if not self.items[row].get("ambiguous"):
                flags |= Qt.ItemFlag.ItemIsUserCheckable
            self.table.item(row, 0).setFlags(flags)
            self.table.item(row, 1).setTextAlignment(Qt.AlignmentFlag.AlignCenter)
            self._show(row)
        self.filling = False

    def _show(self, row: int) -> None:
        item = self.items[row]
        filling, self.filling = self.filling, True
        checked = bool(item["checked"])
        self.table.item(row, 0).setCheckState(Qt.CheckState.Checked if checked else Qt.CheckState.Unchecked)
        arrow = self.table.item(row, 1)
        arrow.setText("≠" if item["kind"] == "differs" and not checked else ("→" if item["toRight"] else "←"))
        arrow.setToolTip(T("Kliknutím otočíte smer prenosu") if self.can_flip(item) else "")
        self.table.item(row, 2).setText(item["path"])
        self.table.item(row, 2).setToolTip(plain(item["path"]))
        self.table.item(row, 3).setText(T(self.STATES[item["kind"]][0 if item["toRight"] else 1]))
        dim = self.palette().placeholderText() if hasattr(self.palette(), "placeholderText") else self.palette().mid()
        normal = self.palette().text()
        for column in (1, 2):
            self.table.item(row, column).setForeground(normal if checked else dim)
        self.table.item(row, 3).setForeground(dim)
        self.filling = filling

    def _item_changed(self, cell: QTableWidgetItem) -> None:
        if self.filling or cell.column() != 0:
            return
        self.set_checked(cell.checkState() == Qt.CheckState.Checked, [cell.row()])

    def _clicked(self, row: int, column: int) -> None:
        if column == 1 and row < len(self.items) and self.can_flip(self.items[row]) and not self.items[row].get("ambiguous"):
            self.items[row]["toRight"] = not self.items[row]["toRight"]
            self.items[row]["checked"] = True
            self._show(row)
            self.update_status()

    def set_checked(self, value: bool, rows) -> None:
        for row in rows:
            if row < len(self.items) and not self.items[row].get("ambiguous"):
                self.items[row]["checked"] = value
                self._show(row)
        self.update_status()

    def toggle_selected(self) -> None:
        rows = sorted({index.row() for index in self.table.selectionModel().selectedRows()})
        if rows and rows[0] < len(self.items):
            self.set_checked(not self.items[rows[0]]["checked"], rows)

    def update_status(self) -> None:
        checked = [i for i in self.items if i["checked"]]
        self.sync.setEnabled(bool(checked))
        self.sync.setText(T("Synchronizovať označené (%d)") % len(checked) if checked else T("Synchronizovať označené"))
        if not self.items:
            self.status.setText(T("Priečinky sa zhodujú – nie je čo prenášať."))
            return
        to_right = sum(1 for i in checked if i["toRight"])
        unclear = sum(1 for i in self.items if i["kind"] == "differs" and not i["checked"])
        text = T("Rozdielov: %d · označené doprava: %d, doľava: %d") % (len(self.items), to_right, len(checked) - to_right)
        if unclear:
            text += T(" · nerozhodnuté: %d") % unclear
        self.status.setText(text)

    # Synchronizácia

    def synchronize(self) -> None:
        # Nejednoznačné názvy (nový riadok) sa nesynchronizujú nikdy – mohol by sa preniesť iný súbor.
        checked = [i for i in self.items if i["checked"] and not i.get("ambiguous")]
        if not checked:
            return
        # Skúška nanečisto tu neplatí: kto klikne na Synchronizovať, chce preniesť.
        flags = [f for f in self.options.flags() if f != "--dry-run"]
        for to_right, source, target in ((True, self.left, self.right), (False, self.right, self.left)):
            paths = [i["path"] for i in checked if i["toRight"] == to_right]
            if not paths:
                continue
            # Zoznam pre `rsync --files-from`; jadro ho po prenose zmaže.
            handle, name = tempfile.mkstemp(prefix="rsc-files-", suffix=".txt")
            with os.fdopen(handle, "w", encoding="utf-8") as file:
                # Každý záznam s "./": rsync inak berie riadky začínajúce # alebo ; za komentár.
                file.write("\n".join("./" + p for p in paths) + "\n")
            title = f"{T('Synchronizovať')}: {len(paths)} → {target}"
            self.jobs.append(Job("copy", target, [source], ["--contents", "--files-from", name, *flags], title))
        self.accept()

    def done(self, result: int) -> None:
        self.stop()
        super().done(result)


class PreviewWindow(QDialog):
    """Rýchly náhľad označenej položky (medzerník): obrázok, začiatok textového súboru, inak ikona a údaje."""
    TEXT_LIMIT = 256 * 1024

    def __init__(self, window: "MainWindow") -> None:
        super().__init__(window)
        self.window_ = window
        self.setWindowTitle(T("Náhľad"))
        self.resize(640, 520)
        self.image = QLabel()
        self.image.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.image.setMinimumSize(1, 1)
        self.text = QPlainTextEdit()
        self.text.setReadOnly(True)
        self.text.setFont(QFontDatabase.systemFont(QFontDatabase.SystemFont.FixedFont))
        self.text.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.info = QLabel()
        self.info.setAlignment(Qt.AlignmentFlag.AlignCenter)
        self.info.setWordWrap(True)
        self.info.setTextInteractionFlags(Qt.TextInteractionFlag.NoTextInteraction)
        layout = QVBoxLayout(self)
        layout.addWidget(self.image, 1)
        layout.addWidget(self.text, 1)
        layout.addWidget(self.info)
        self.pixmap: QPixmap | None = None
        self.kind = ""
        self.pane: "Pane | None" = None
        self.entries: list = []  # viac označených položiek: šípky vľavo/vpravo medzi nimi listujú
        self.index = 0

    def show_selection(self, pane: "Pane", entries: list) -> None:
        self.pane, self.entries, self.index = pane, list(entries), 0
        self.show_entry(pane, self.entries[0] if self.entries else None)
        self._count()

    def _count(self) -> None:
        if len(self.entries) > 1:
            self.setWindowTitle(f"{self.windowTitle().split('  (')[0]}  ({self.index + 1}/{len(self.entries)})")

    def step(self, delta: int) -> None:
        if len(self.entries) > 1 and self.pane is not None:
            self.index = (self.index + delta) % len(self.entries)
            self.show_entry(self.pane, self.entries[self.index])
            self._count()

    def show_entry(self, pane: "Pane", entry: "Entry | None") -> None:
        self.pixmap, self.kind = None, "info"
        if entry is None or entry.is_parent:
            self.image.clear()
            self.image.show()
            self.text.hide()
            self.info.setText("")
            self.setWindowTitle(T("Náhľad"))
            return
        self.setWindowTitle(entry.name)
        details = [entry.name]
        mime = QMimeDatabase().mimeTypeForFile(entry.name, QMimeDatabase.MatchMode.MatchExtension)
        size = pane.model.shown_size(entry)
        details.append(" · ".join(filter(None, [
            T("Priečinok") if entry.is_dir else mime.comment(),
            human_size(size) if size is not None else "",
            QLocale().toString(QDateTime.fromSecsSinceEpoch(entry.mtime), QLocale.FormatType.ShortFormat) if entry.mtime else ""])))
        local = pane.plain and not pane.remote and not entry.is_dir
        if local and not Checksum.regular(entry.path):
            local = False  # rúra či zariadenie: čítanie by okno zaseklo
        if local:
            reader = QImageReader(entry.path)
            reader.setAutoTransform(True)
            if reader.canRead():
                size_px = reader.size()
                # Veľký obrázok sa číta zmenšený, aby náhľad nezabral pamäť.
                if size_px.isValid() and max(size_px.width(), size_px.height()) > 2400:
                    reader.setScaledSize(size_px.scaled(2400, 2400, Qt.AspectRatioMode.KeepAspectRatio))
                image = reader.read()
                if not image.isNull():
                    self.pixmap, self.kind = QPixmap.fromImage(image), "image"
                    if size_px.isValid():
                        details.append(f"{size_px.width()} × {size_px.height()}")
            if self.kind != "image":
                try:
                    with open(entry.path, "rb") as handle:
                        data = handle.read(self.TEXT_LIMIT + 1)
                except OSError:
                    data = b"\0"
                if data and b"\0" not in data[:8192]:
                    shown = data[:self.TEXT_LIMIT].decode("utf-8", "replace")
                    if len(data) > self.TEXT_LIMIT:
                        shown += "\n…"
                    self.text.setPlainText(shown)
                    self.kind = "text"
        if self.kind == "info":
            self.pixmap = pane.model._icon(entry).pixmap(128, 128)
        self.text.setVisible(self.kind == "text")
        self.image.setVisible(self.kind != "text")
        self.info.setText("\n".join(details))
        self._scale()

    def _scale(self) -> None:
        if self.pixmap is None or self.kind == "text":
            return
        if self.kind == "image":
            area = self.image.size()
            fits = self.pixmap.width() <= area.width() and self.pixmap.height() <= area.height()
            self.image.setPixmap(self.pixmap if fits else self.pixmap.scaled(
                area, Qt.AspectRatioMode.KeepAspectRatio, Qt.TransformationMode.SmoothTransformation))
        else:
            self.image.setPixmap(self.pixmap)

    def resizeEvent(self, event) -> None:  # noqa: N802
        super().resizeEvent(event)
        self._scale()

    def keyPressEvent(self, event) -> None:  # noqa: N802
        """Medzerník a Esc náhľad zavrú; šípky fungujú aj pri otvorenom náhľade – posúvajú výber v paneli."""
        if event.key() in (Qt.Key.Key_Space, Qt.Key.Key_Escape) or (
                event.key() == Qt.Key.Key_Y and event.modifiers() == Qt.KeyboardModifier.ControlModifier):
            self.close()
        elif len(self.entries) > 1 and event.key() in (Qt.Key.Key_Left, Qt.Key.Key_Up, Qt.Key.Key_Right, Qt.Key.Key_Down):
            self.step(-1 if event.key() in (Qt.Key.Key_Left, Qt.Key.Key_Up) else 1)
        elif event.key() in (Qt.Key.Key_Up, Qt.Key.Key_Down, Qt.Key.Key_PageUp, Qt.Key.Key_PageDown, Qt.Key.Key_Home,
                             Qt.Key.Key_End):
            QApplication.sendEvent(self.window_.active.table, event)
        else:
            super().keyPressEvent(event)


def plain_warning(parent: QWidget, title: str, text: str) -> None:
    """Upozornenie s menami súborov ako obyčajný text (QMessageBox by inak text s <…> vykreslil ako HTML)."""
    box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander", title, parent=parent)
    box.setTextFormat(Qt.TextFormat.PlainText)
    box.setInformativeText(text)
    for label in box.findChildren(QLabel):
        label.setTextFormat(Qt.TextFormat.PlainText)
    box.exec()


class WipeDeviceDialog(QDialog):
    """Vymazať celý USB kľúč alebo kartu: výber zariadenia, systém súborov a meno, poctivé upozornenie a súčet na
    potvrdenie (ako „Prepísať a zmazať“). Predvolené tlačidlo je Zrušiť. Zoznam sa zisťuje vo vlákne."""

    def __init__(self, parent: QWidget) -> None:
        super().__init__(parent)
        self.setWindowTitle(T("Vymazať celý USB kľúč alebo kartu"))
        self.devices: list[dict] = []
        self.choice: dict | None = None
        self.loading = False
        self._thread: threading.Thread | None = None
        self._found: list[dict] | None = None
        layout = QVBoxLayout(self)
        layout.setSpacing(10)
        title = QLabel(T("Vymazať celý USB kľúč alebo kartu"))
        bold = title.font()
        bold.setBold(True)
        title.setFont(bold)
        layout.addWidget(title)
        for text in rsc_wipe.warning_text():
            note = QLabel(text)
            note.setTextFormat(Qt.TextFormat.PlainText)
            note.setWordWrap(True)
            note.setStyleSheet("padding: 6px 8px; border-radius: 6px; color: #1f2d1b; background: #fbe6c6; border: 1px solid #d9ad6a;")
            layout.addWidget(note)
        row = QHBoxLayout()
        self.list = QListWidget()
        self.list.setMinimumHeight(90)
        self.refresh_button = QPushButton(T("Obnoviť zoznam"))
        self.refresh_button.setAutoDefault(False)
        self.refresh_button.clicked.connect(self.refresh)
        row.addWidget(self.list, 1)
        row.addWidget(self.refresh_button, 0, Qt.AlignmentFlag.AlignTop)
        layout.addLayout(row)
        self.details = QLabel("")
        self.details.setTextFormat(Qt.TextFormat.PlainText)
        self.details.setWordWrap(True)
        layout.addWidget(self.details)
        self.fs = QComboBox()
        self.fs.addItem("exFAT", "exfat")
        self.fs.addItem("FAT32", "fat32")
        self.name = QLineEdit("USB")
        form = QFormLayout()
        form.addRow(T("Systém súborov:"), self.fs)
        form.addRow(T("Meno nového oddielu:"), self.name)
        layout.addLayout(form)
        self.status = QLabel("")
        self.status.setTextFormat(Qt.TextFormat.PlainText)
        self.status.setWordWrap(True)
        layout.addWidget(self.status)
        # Zreteľný riadok tesne nad potvrdením: zariadenie bez sériového čísla sa dá overiť len slabšie.
        self.no_serial = QLabel("")
        self.no_serial.setTextFormat(Qt.TextFormat.PlainText)
        self.no_serial.setWordWrap(True)
        self.no_serial.setStyleSheet("padding: 6px 8px; border-radius: 6px; font-weight: bold; color: #4a1010; background: #f8d0d0; border: 1px solid #c05050;")
        self.no_serial.setVisible(False)
        layout.addWidget(self.no_serial)
        question, self.answer = rsc_shred.captcha()
        prompt_row = QHBoxLayout()
        prompt = QLabel(T("Na potvrdenie napíšte výsledok:") + " " + question)
        prompt.setFont(bold)
        self.field = QLineEdit()
        self.field.setPlaceholderText("?")
        self.field.setFixedWidth(60)
        prompt_row.addWidget(prompt)
        prompt_row.addWidget(self.field)
        prompt_row.addStretch(1)
        layout.addLayout(prompt_row)
        buttons = QHBoxLayout()
        buttons.addStretch(1)
        self.go = QPushButton(T("Vymazať celé zariadenie"))
        self.go.setEnabled(False)
        self.go.setAutoDefault(False)
        self.go.clicked.connect(self._finish)
        cancel = QPushButton(T("Zrušiť"))
        cancel.setDefault(True)
        cancel.clicked.connect(self.reject)
        buttons.addWidget(self.go)
        buttons.addWidget(cancel)
        layout.addLayout(buttons)
        self.list.currentRowChanged.connect(lambda _row: self._describe())
        self.field.textChanged.connect(lambda _text: self._ready())
        self.setMinimumWidth(520)
        self.timer = QTimer(self)
        self.timer.timeout.connect(self._poll)
        QTimer.singleShot(0, self.refresh)

    def refresh(self) -> None:
        if self.loading:
            return
        self.loading = True
        self.refresh_button.setEnabled(False)
        self.status.setText(T("Hľadám zariadenia…"))
        self._found = None

        def work() -> None:
            try:
                self._found = rsc_wipe.list_devices()
            except Exception:  # noqa: BLE001
                self._found = []
        self._thread = threading.Thread(target=work, daemon=True)
        self._thread.start()
        self.timer.start(100)

    def _poll(self) -> None:
        if self._thread is not None and self._thread.is_alive():
            return
        self.timer.stop()
        self.loading = False
        self.refresh_button.setEnabled(True)
        self.show_devices(self._found or [])

    def show_devices(self, found: list[dict]) -> None:
        self.devices = found
        self.list.clear()
        for device in found:
            self.list.addItem(f"{device['id']}   {rsc_wipe.describe(device)}")
        if found:
            self.list.setCurrentRow(0)
            self.status.setText("")
        else:
            self.status.setText(T("Nenašiel sa žiadny USB kľúč ani pamäťová karta, ktoré by sa dali vymazať."))
        self._describe()

    def selected(self) -> dict | None:
        row = self.list.currentRow()
        return self.devices[row] if 0 <= row < len(self.devices) else None

    def _describe(self) -> None:
        device = self.selected()
        lines = []
        if device:
            lines.append(T("Vymaže sa celé zariadenie: %s") % rsc_wipe.describe(device))
            for part in device.get("partitions", []):
                lines.append("  · " + " ".join(x for x in (part.get("label") or T("(bez mena)"), human_size(part.get("size")),
                                                          part.get("fstype") or "", part.get("mountpoint") or "") if x))
            lines.append(rsc_wipe.detail_line(device))
            lines += ["! " + text for text in device["warnings"]]
        self.details.setText("\n".join(lines))
        note = rsc_wipe.identity_note(device) if device else ""
        self.no_serial.setText(note)
        self.no_serial.setVisible(bool(note))
        self._ready()

    def _ready(self) -> None:
        self.go.setEnabled(self.field.text().strip() == str(self.answer) and self.selected() is not None)

    def _finish(self) -> None:
        device = self.selected()
        if device is None or self.field.text().strip() != str(self.answer):
            return
        fs = self.fs.currentData()
        try:
            label = rsc_wipe.validate_label(fs, self.name.text())
        except rsc_wipe.WipeError as problem:
            self.status.setText("✗ " + str(problem))
            return
        self.choice = {"device": device, "fs": fs, "label": label}
        self.accept()

    @staticmethod
    def start(window: QWidget) -> None:
        if ON_MAC_QT:
            plain_warning(window, T("Celý kľúč sa na macOS maže v okne aplikácie (Nástroje → Vymazať celý USB kľúč alebo kartu…)."), "")
            return
        dialog = WipeDeviceDialog(window)
        window.wipe_dialog = dialog
        if dialog.exec() != QDialog.DialogCode.Accepted or not dialog.choice:
            return
        WipeProgressDialog(window, **dialog.choice).exec()


ON_MAC_QT = sys.platform == "darwin"


class WipeProgressDialog(QDialog):
    """Priebeh vymazania (vo vlákne), Zrušiť po varovaní, že kľúč ostane nepoužiteľný, a výsledok."""

    def __init__(self, parent: QWidget, device: dict, fs: str, label: str) -> None:
        super().__init__(parent)
        self.device, self.fs, self.label = device, fs, label
        self.cancel_event = threading.Event()
        self.feed: dict = {"fraction": None, "text": "", "result": None, "error": None, "done": False}
        self.setWindowTitle(T("Vymazávam: %s") % rsc_wipe.describe(device))
        layout = QVBoxLayout(self)
        self.text = QLabel(T("Vymazávam: %s") % rsc_wipe.describe(device))
        self.text.setTextFormat(Qt.TextFormat.PlainText)
        self.text.setWordWrap(True)
        self.bar = QProgressBar()
        self.bar.setRange(0, 100)
        self.step = QLabel("")
        self.step.setTextFormat(Qt.TextFormat.PlainText)
        self.step.setWordWrap(True)
        layout.addWidget(self.text)
        layout.addWidget(self.bar)
        layout.addWidget(self.step)
        buttons = QHBoxLayout()
        buttons.addStretch(1)
        self.stop = QPushButton(T("Zrušiť"))
        self.stop.setEnabled(rsc_wipe.can_cancel())
        if not rsc_wipe.can_cancel():
            self.stop.setToolTip(T("Vo Windowse sa už spustené vymazanie zrušiť nedá."))
        self.stop.clicked.connect(self.ask_cancel)
        self.close_button = QPushButton(T("Zavrieť"))
        self.close_button.setEnabled(False)
        self.close_button.clicked.connect(self.accept)
        buttons.addWidget(self.stop)
        buttons.addWidget(self.close_button)
        layout.addLayout(buttons)
        self.setMinimumWidth(460)
        self.thread = threading.Thread(target=self._work, daemon=True)
        self.timer = QTimer(self)
        self.timer.timeout.connect(self._tick)

    def _work(self) -> None:
        feed = self.feed
        try:
            feed["result"] = rsc_wipe.wipe(self.device, self.fs, self.label,
                                           lambda fraction, text: feed.update(fraction=fraction, text=text), self.cancel_event)
        except rsc_wipe.WipeCancelled as problem:
            feed["error"] = rsc_wipe.cancelled_text(problem)
        except rsc_wipe.WipeError as problem:
            feed["error"] = str(problem)
        except Exception as problem:  # noqa: BLE001 – pád vlákna nesmie vyzerať ako úspech
            feed["error"] = f"{type(problem).__name__}: {problem}"
        feed["done"] = True

    def exec(self) -> int:  # type: ignore[override]
        self.thread.start()
        self.timer.start(200)
        return super().exec()

    def _tick(self) -> None:
        feed = self.feed
        if feed["fraction"] is None:
            self.bar.setRange(0, 0) if not feed["done"] else self.bar.setRange(0, 100)
        else:
            self.bar.setRange(0, 100)
            self.bar.setValue(int(feed["fraction"] * 100))
        self.step.setText(feed["text"])
        if not feed["done"]:
            return
        self.timer.stop()
        self.stop.setEnabled(False)
        self.close_button.setEnabled(True)
        self.bar.setRange(0, 100)
        self.bar.setValue(100 if feed["result"] else self.bar.value())
        self.step.setText(("✓ " if feed["result"] else "✗ ") + (feed["result"] or feed["error"] or ""))

    def ask_cancel(self) -> None:
        if self.feed["done"] or self.cancel_event.is_set() or not rsc_wipe.can_cancel():
            return
        box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander", T("Zrušiť vymazanie?"), parent=self)
        box.setInformativeText(T("Kľúč ostane nepoužiteľný, kým ho znova nenaformátujete."))
        keep = box.addButton(T("Pokračovať"), QMessageBox.ButtonRole.RejectRole)
        stop = box.addButton(T("Zrušiť vymazanie"), QMessageBox.ButtonRole.DestructiveRole)
        box.setDefaultButton(keep)
        box.exec()
        if box.clickedButton() is stop:
            self.cancel_event.set()
            self.stop.setEnabled(False)
            self.step.setText(T("Rušenie…"))

    def reject(self) -> None:
        if self.feed["done"]:
            super().reject()
        else:
            self.ask_cancel()   # Esc ani krížik vymazanie nezastaví bez otázky

    def closeEvent(self, event) -> None:  # noqa: N802
        if self.feed["done"]:
            event.accept()
        else:
            event.ignore()
            self.ask_cancel()


class ShredDialog(QDialog):
    """„Prepísať a zmazať“: druh disku úprimne, súhrn, Kôš na kľúči, súčet na potvrdenie (ako na macOS)."""

    def __init__(self, parent: QWidget, paths: list[str], plan: "rsc_shred.Plan", info: "rsc_shred.DiskInfo",
                 trash: tuple[list[str], int, int]) -> None:
        super().__init__(parent)
        self.paths = paths
        self.plan = plan
        self.trash = trash
        self.choice = ""
        self.setWindowTitle("Rsync Commander")
        names = [os.path.basename(p.rstrip("/\\")) for p in paths]
        title = QLabel(T("Prepísať a zmazať „%s“?") % names[0] if len(paths) == 1 else T("Prepísať a zmazať položky (%d)?") % len(paths))
        title.setTextFormat(Qt.TextFormat.PlainText)
        bold = title.font()
        bold.setBold(True)
        title.setFont(bold)
        layout = QVBoxLayout(self)
        layout.setSpacing(10)
        layout.addWidget(title)
        warnings, good = rsc_shred.advice(info)

        def note(text: str, ok: bool) -> None:
            label = QLabel(text)
            label.setTextFormat(Qt.TextFormat.PlainText)
            label.setWordWrap(True)
            label.setStyleSheet("padding: 6px 8px; border-radius: 6px; color: #1f2d1b; "
                                + ("background: #e2efe0; border: 1px solid #a9c9a3;" if ok else "background: #fbe6c6; border: 1px solid #d9ad6a;"))
            layout.addWidget(label)
        for text in warnings:
            note(text, False)
        for text in good:
            note(text, True)
        summary = T("Prepíše sa súborov: %d (%s).") % (len(plan.files), human_size(plan.total))
        if plan.companions:
            summary += " " + T("Aj skryté súbory so značkami macOS (._meno): %d.") % len(plan.companions)
        summary += " " + T("Priebeh uvidíte v okne Prenosy, prepisovanie sa dá zrušiť.")
        for text in [summary] + ([T("Súbory s ďalším menom (pevný odkaz): %d – neprepíšu sa, lebo by sa zničili aj pod druhým menom; zmaže sa len toto meno.") % len(plan.hardlinks)] if plan.hardlinks else []) \
                + ([T("Vynechá sa:") + "\n" + "\n".join(plan.problems[:4])] if plan.problems else []):
            label = QLabel(text)
            label.setTextFormat(Qt.TextFormat.PlainText)   # mená súborov nie ako HTML
            label.setWordWrap(True)
            layout.addWidget(label)
        self.trash_box = QCheckBox(T("V Koši na tomto disku je %d položiek (%s). Prepísať aj tie.") % (trash[1], human_size(trash[2])))
        if trash[1]:
            layout.addWidget(self.trash_box)
        question, self.answer = rsc_shred.captcha()
        row = QHBoxLayout()
        prompt = QLabel(T("Na potvrdenie napíšte výsledok:") + " " + question)
        prompt.setFont(bold)
        self.field = QLineEdit()
        self.field.setPlaceholderText("?")
        self.field.setFixedWidth(60)
        row.addWidget(prompt)
        row.addWidget(self.field)
        row.addStretch(1)
        layout.addLayout(row)
        buttons = QHBoxLayout()
        buttons.addStretch(1)
        unreliable = rsc_shred.unreliable(info)
        self.go = QPushButton(T("Prepísať a zmazať aj tak") if unreliable else T("Prepísať a zmazať"))
        self.go.setEnabled(False)
        self.go.setAutoDefault(False)
        self.go.clicked.connect(lambda: self._finish("shred"))
        if unreliable:
            plain = QPushButton(T("Len zmazať natrvalo"))
            plain.setAutoDefault(False)
            plain.clicked.connect(lambda: self._finish("plain"))
            buttons.addWidget(plain)
        buttons.addWidget(self.go)
        cancel = QPushButton(T("Zrušiť"))
        cancel.setDefault(True)
        cancel.clicked.connect(self.reject)
        buttons.addWidget(cancel)
        layout.addLayout(buttons)
        self.field.textChanged.connect(self._typed)
        self.field.setFocus()
        self.setMinimumWidth(460)

    def _typed(self, text: str) -> None:
        self.go.setEnabled(text.strip() == str(self.answer))

    def _finish(self, choice: str) -> None:
        if choice == "shred" and self.field.text().strip() != str(self.answer):
            return
        self.choice = choice
        self.accept()

    planning = False

    @staticmethod
    def start(window: QWidget, paths: list[str], reload) -> None:
        """Plán, druh disku a Kôš sa zisťujú vo vlákne (veľký strom nezmrazí okno); potom sa ukáže dialóg."""
        if ShredDialog.planning:
            return
        busy = getattr(window, "transfers", None)  # hlavné okno; úloha prepisovania už beží
        if busy is not None and busy.shredding:
            plain_warning(window, T("Prepisovanie ešte beží"), "")
            return
        ShredDialog.planning = True
        folder = os.path.dirname(os.path.abspath(paths[0]))
        state: dict = {"result": None}

        def work() -> None:
            try:
                state["result"] = (rsc_shred.plan(paths), rsc_shred.disk_info(folder), rsc_shred.trash_summary(folder), None)
            except Exception as problem:  # noqa: BLE001
                state["result"] = (None, None, None, f"{type(problem).__name__}: {problem}")
        thread = threading.Thread(target=work, daemon=True)
        QApplication.setOverrideCursor(Qt.CursorShape.BusyCursor)
        thread.start()
        timer = QTimer(QApplication.instance())  # nie okno: pri zmene jazyka sa okno zruší a príznak by ostal navždy

        def tick() -> None:
            if thread.is_alive():
                return
            timer.stop()
            timer.deleteLater()
            QApplication.restoreOverrideCursor()
            ShredDialog.planning = False
            plan, info, trash, problem = state["result"] or (None, None, None, "?")
            if problem:
                plain_warning(window, T("Niektoré položky sa nepodarilo prepísať a zmazať"), problem)
                return
            ShredDialog._ask(window, paths, plan, info, trash, reload)
        timer.timeout.connect(tick)
        timer.start(50)

    @staticmethod
    def _ask(window: QWidget, paths: list[str], plan, info, trash, reload) -> None:
        dialog = ShredDialog(window, paths, plan, info, trash)
        if dialog.exec() != QDialog.DialogCode.Accepted:
            return
        if dialog.choice == "plain":
            outcome: dict = {"errors": None}

            def remove() -> None:
                try:
                    outcome["errors"] = rsc_shred.remove_permanently(paths)
                except Exception as problem:  # noqa: BLE001
                    outcome["errors"] = [f"{type(problem).__name__}: {problem}"]
            worker = threading.Thread(target=remove, daemon=True)
            QApplication.setOverrideCursor(Qt.CursorShape.BusyCursor)
            worker.start()
            waiter = QTimer(QApplication.instance())  # nie okno: môže sa medzitým zrušiť (zmena jazyka)

            def finished() -> None:
                if worker.is_alive():
                    return
                waiter.stop()
                waiter.deleteLater()
                QApplication.restoreOverrideCursor()
                try:
                    reload()
                except Exception:  # noqa: BLE001 – okno sa medzitým zatvorilo
                    pass
                if outcome["errors"]:
                    try:
                        plain_warning(window, T("Niektoré položky sa nepodarilo zmazať"), "\n".join(outcome["errors"][:8]))
                    except RuntimeError:
                        pass   # okno medzitým zaniklo (zmena jazyka)
            waiter.timeout.connect(finished)
            waiter.start(50)
            return
        if dialog.trash_box.isChecked():
            plan = rsc_shred.plan(paths, include=trash[0])
        ShredDialog.run(window, plan, reload, paths)

    @staticmethod
    def run(window: QWidget, plan: "rsc_shred.Plan", reload, paths: list[str] | None = None) -> None:
        """Prepisovanie vo vlákne; priebeh sa ukazuje ako úloha v okne Prenosy (stav mení len časovač v hlavnom vlákne)."""
        # Plán nenesie vybrané cesty: bez nich sa názov vezme z poslednej položky plánu (poradie: obsah pred priečinkom).
        names = [os.path.basename(p.rstrip("/\\")) for p in paths] if paths else [os.path.basename(plan.items[-1].path.rstrip("/\\")) if plan.items else "…"]
        title = T("Prepísať a zmazať: „%s“") % names[0] if len(names) == 1 else T("Prepísať a zmazať: položky (%d)") % len(names)
        task = ShredTask(title, plan.total)
        feed = {"done": 0, "path": "", "result": None, "left": False}

        def work() -> None:
            def step(done: int, path: str) -> None:
                feed["done"], feed["path"] = done, path
            try:
                feed["result"] = rsc_shred.run(plan, step, lambda: task.cancel_requested)
            except Exception as problem:  # noqa: BLE001 – pád vlákna nesmie vyzerať ako úspech
                feed["result"] = ([f"{type(problem).__name__}: {problem}"], None)
            try:  # či niečo ostalo (rozhoduje o zrušení): vo vlákne, sieťový disk by zmrazil okno
                feed["left"] = any(os.path.lexists(item.path) for item in plan.items)
            except Exception:  # noqa: BLE001
                feed["left"] = True
        task.thread = threading.Thread(target=work, daemon=True)
        transfers = window.transfers
        transfers.add_shred(task)
        window.show_transfers()
        task.thread.start()
        timer = QTimer(window)

        def tick() -> None:
            alive = task.thread.is_alive()
            if (task.done, task.current) != (feed["done"], feed["path"]):
                task.done, task.current = feed["done"], feed["path"]
                if alive:
                    transfers.changed.emit()
            if alive:
                return
            timer.stop()
            timer.deleteLater()
            errors, damaged = feed["result"] or ([], None)
            task.errors, task.damaged = list(errors), damaged
            if damaged or task.cancel_requested:
                left = feed["left"]
                task.state = "cancelled" if (damaged or (not errors and left)) else ("failed" if errors else "succeeded")
            else:
                task.state = "failed" if errors else "succeeded"
            transfers.changed.emit()
            try:
                show_warning()
            finally:
                try:
                    reload()
                except Exception:  # noqa: BLE001 – dialóg sa medzitým zatvoril
                    pass

        def show_warning() -> None:
            errors, damaged = feed["result"] or ([], None)
            if damaged:
                plain_warning(window, T("Prepisovanie zrušené"),
                              T("Súbor „%s“ sa stihol prepísať len čiastočne – jeho obsah je už poškodený, meno ostalo. Ostatné nezmazané položky sú nedotknuté.") % os.path.basename(damaged)
                              + ("\n\n" + "\n".join(errors[:8]) if errors else ""))
            elif errors:
                plain_warning(window, T("Niektoré položky sa nepodarilo prepísať a zmazať"), "\n".join(errors[:8]))
        timer.timeout.connect(tick)
        timer.start(100)


class SettingsDialog(QDialog):
    """Okno Nastavenia: jazyk, vzhľad, téma panelov, editor a správanie prenosov (ako na macOS)."""

    def __init__(self, window: "MainWindow", tab: str = "general") -> None:
        super().__init__(window)
        self.window_ = window
        self.setWindowTitle(T("Nastavenia"))

        self.language = QComboBox()
        self.codes = ["system", *LANGUAGES]
        self.language.addItems([T("Podľa systému")] + [LANGUAGE_TITLES[c] for c in LANGUAGES])
        self.language.setCurrentIndex(max(0, self.codes.index(Prefs.text("language", "system"))
                                          if Prefs.text("language", "system") in self.codes else 0))
        self.language.activated.connect(self._language_chosen)

        self.appearance = QComboBox()
        self.appearance.addItems([T("Podľa systému"), T("Svetlý"), T("Tmavý")])
        self.appearances = ["system", "light", "dark"]
        chosen = Prefs.text("appearance", "system")
        self.appearance.setCurrentIndex(self.appearances.index(chosen) if chosen in self.appearances else 0)
        self.appearance.activated.connect(self._appearance_chosen)

        self.theme = QComboBox()
        self.theme_ids = ["system"] + [key for key, _t, _v in Themes.PRESETS] + ["custom"]
        self.theme.addItems([T("Bežný vzhľad systému")] + [T(title) for _k, title, _v in Themes.PRESETS] + [T("Vlastné farby")])
        current = Themes.current_id()
        self.theme.setCurrentIndex(self.theme_ids.index(current) if current in self.theme_ids else 0)
        self.theme.activated.connect(self._theme_chosen)

        # Vlastné farby: šesť farieb a písmo.
        self.wells: dict[str, QPushButton] = {}
        grid = QGridLayout()
        titles = {"background": "Pozadie:", "text": "Súbory:", "folder": "Priečinky:", "selection": "Kurzor:",
                  "selectionText": "Text v kurzore:", "secondary": "Veľkosť a dátum:"}
        for index, key in enumerate(Themes.COLOR_KEYS):
            button = QPushButton()
            button.setFixedSize(44, 24)
            button.setAutoDefault(False)
            button.clicked.connect(lambda _=False, k=key: self._pick_color(k))
            self.wells[key] = button
            label = QLabel(T(titles[key]))
            label.setAlignment(Qt.AlignmentFlag.AlignRight | Qt.AlignmentFlag.AlignVCenter)
            grid.addWidget(label, index // 3, (index % 3) * 2)
            grid.addWidget(button, index // 3, (index % 3) * 2 + 1)
        grid.setColumnStretch(6, 1)
        self.monospaced = QCheckBox(T("Neproporcionálne písmo (ako v DOS-e)"))
        self.monospaced.clicked.connect(lambda _=False: self._custom_changed())

        self.editor = QComboBox()
        self.editor_commands: list[str] = []
        self._fill_editors()
        self.editor.activated.connect(self._editor_chosen)

        def toggle(title: str, key: str, hint: str) -> QCheckBox:
            box = QCheckBox(T(title))
            box.setChecked(Prefs.flag(key))
            box.setToolTip(T(hint))
            box.clicked.connect(lambda on, k=key: Prefs.set(k, bool(on)))
            return box
        self.overwrite = toggle("Pred prepísaním súborov v cieli sa opýtať", "askBeforeOverwrite",
                                "Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.")
        self.busy = QComboBox()
        for value, title in (("ask", "Opýtať sa"), ("queue", "Zaradiť do fronty"), ("now", "Spustiť hneď popri ňom")):
            self.busy.addItem(T(title), value)
        self.busy.setCurrentIndex(max(0, self.busy.findData(Prefs.when_busy())))
        self.busy.setToolTip(T("Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte."))
        self.busy.activated.connect(lambda _i: Prefs.set("whenBusy", self.busy.currentData()))
        self.offer_eject = toggle("Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie", OFFER_EJECT_KEY,
                                  "Keď panel opustí sieťový disk a nepoužíva ho druhý panel ani prenos, appka sa spýta, či ho vysunúť. Kým je disk pripojený, systém sa k serveru môže sám znova prihlásiť, aj na inej sieti.")
        self.updates = toggle("Raz denne skontrolovať, či vyšla nová verzia", "checkForUpdates",
                              "Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov.")
        self.recent_limit = QComboBox()
        for count in Recents.CHOICES:
            self.recent_limit.addItem(T("Nezobrazovať") if count == 0 else str(count), count)
        self.recent_limit.setCurrentIndex(max(0, self.recent_limit.findData(Recents.limit())))
        self.recent_limit.setToolTip(T("Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá."))
        self.recent_clear = QPushButton(T("Vymazať"))
        self.recent_clear.setAutoDefault(False)
        self.recent_clear.setToolTip(T("Zabudne všetky naposledy použité ciele."))
        self.recent_clear.setEnabled(bool(Recents.items()))

        def limit_chosen(_index: int) -> None:
            Recents.set_limit(int(self.recent_limit.currentData()))
            self.recent_clear.setEnabled(bool(Recents.items()))
        self.recent_limit.activated.connect(limit_chosen)
        self.recent_clear.clicked.connect(lambda: (Recents.clear(), self.recent_clear.setEnabled(False)))
        recent_row = QHBoxLayout()
        recent_row.addWidget(self.recent_limit)
        recent_row.addWidget(self.recent_clear)
        recent_row.addStretch(1)

        tools = QPushButton(T("Pomocné nástroje…"))
        tools.setAutoDefault(False)
        tools.clicked.connect(lambda: DependenciesDialog(self).exec())

        self.tray_box = QCheckBox(T("Zobrazovať ikonu v oznamovacej oblasti"))
        self.tray_box.setChecked(Prefs.flag("showMenuBarIcon"))
        self.tray_box.setEnabled(QSystemTrayIcon.isSystemTrayAvailable())
        self.tray_box.clicked.connect(self._tray_toggled)
        tray_note = QLabel(T("Zapnuté: po zatvorení okna ostane appka v oznamovacej oblasti, kde vidno aj priebeh prenosov. Vypnuté: zatvorením okna sa appka ukončí."))
        tray_note.setWordWrap(True)
        tray_note.setStyleSheet("color: palette(placeholder-text)")

        # Šesť kariet ako na macOS: Všeobecné · Vzhľad · Súbory a prenosy (Súbory / Prenosy) · Bezpečnosť · Terminál · AI (Základ / AI s kľúčom / MCP).
        def page() -> tuple[QWidget, QVBoxLayout]:
            widget = QWidget()
            box = QVBoxLayout(widget)
            box.setContentsMargins(24, 20, 24, 20)
            box.setSpacing(10)
            return widget, box

        def form() -> QFormLayout:
            layout = QFormLayout()
            layout.setLabelAlignment(Qt.AlignmentFlag.AlignRight | Qt.AlignmentFlag.AlignVCenter)
            return layout

        def hint(text: str) -> QLabel:
            label = QLabel(T(text))
            label.setWordWrap(True)
            label.setStyleSheet("color: palette(placeholder-text)")
            return label

        general, layout = page()
        layout.addWidget(self.tray_box)
        layout.addWidget(tray_note)
        language_form = form()
        language_form.addRow("Jazyk / Language:", self.language)
        layout.addLayout(language_form)
        layout.addWidget(self.updates)
        tools_row = QHBoxLayout()
        tools_row.addWidget(tools)
        tools_row.addStretch(1)
        layout.addLayout(tools_row)
        layout.addStretch(1)
        # Verzia nainštalovanej appky, malým písmom pod nastaveniami.
        version = QLabel(f"Rsync Commander {VERSION}")
        version.setStyleSheet("color: palette(placeholder-text)")
        small = version.font()
        small.setPointSizeF(small.pointSizeF() * 0.85)
        version.setFont(small)
        version.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
        layout.addWidget(version)

        looks, layout = page()
        looks_form = form()
        looks_form.addRow(T("Vzhľad:"), self.appearance)
        looks_form.addRow(T("Téma okna:"), self.theme)
        looks_form.addRow("", grid)
        looks_form.addRow("", self.monospaced)
        layout.addLayout(looks_form)
        layout.addStretch(1)

        files, layout = page()
        editor_form = form()
        editor_form.addRow("Editor (F4):", self.editor)
        layout.addLayout(editor_form)
        layout.addWidget(self.overwrite)
        self.offer_shred = QCheckBox(T("Pri mazaní ponúkať aj „Prepísať a zmazať“"))
        self.offer_shred.setChecked(shred_offered())
        self.offer_shred.clicked.connect(lambda on: set_shred_offered(bool(on)))
        layout.addWidget(self.offer_shred)
        shred_note = hint("Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé.")
        shred_note.setContentsMargins(22, 0, 0, 0)
        layout.addWidget(shred_note)
        recent_form = form()
        recent_form.addRow(T("Naposledy použité ciele:"), recent_row)
        layout.addLayout(recent_form)
        layout.addStretch(1)

        transfers_page, layout = page()
        busy_row = QHBoxLayout()
        busy_row.addWidget(QLabel(T("Keď už beží iný prenos:")))
        busy_row.addWidget(self.busy)
        busy_row.addStretch(1)
        layout.addLayout(busy_row)
        layout.addWidget(self.offer_eject)
        layout.addStretch(1)

        # Uložené heslá k serverom: osobne si ich vypne každý; pre celý počítač len správca (pkexec / UAC).
        security, layout = page()
        self.passwords_box = QCheckBox(T("Ukladať heslá k serverom do peňaženky systému"))
        self.passwords_box.setToolTip(T("Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z peňaženky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca počítača nezakázal."))
        self.passwords_box.clicked.connect(self._passwords_toggled)
        self.machine_label = QLabel()
        self.machine_label.setStyleSheet("color: palette(placeholder-text)")
        self.machine_button = QPushButton(T("Zmeniť pre celý počítač…"))
        self.machine_button.setAutoDefault(False)
        self.machine_button.clicked.connect(self._machine_clicked)
        machine_row = QHBoxLayout()
        machine_row.setContentsMargins(22, 0, 0, 0)
        machine_row.addWidget(self.machine_label)
        machine_row.addWidget(self.machine_button)
        machine_row.addStretch(1)
        layout.addWidget(self.passwords_box)
        layout.addLayout(machine_row)
        layout.addStretch(1)
        self._update_passwords()

        # Príkaz rscc v termináli: samotné rscc otvorí dva panely (súbor rscc-tui.json, ten istý ako číta rscc).
        terminal, layout = page()
        self.panes_box = QCheckBox(T("Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)"))
        self.panes_box.setToolTip(T("Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9."))
        self.panes_box.setChecked(rscc_panes_by_default())
        self.panes_box.clicked.connect(lambda on: set_rscc_panes_by_default(bool(on)))
        layout.addWidget(self.panes_box)
        layout.addStretch(1)

        self.files_tabs = QTabWidget()
        self.files_tabs.setDocumentMode(True)
        self.files_tabs.addTab(files, T("Súbory"))
        self.files_tabs.addTab(transfers_page, T("Prenosy"))
        # Karta AI: ako poslať súbory do Claude, ChatGPT, Gemini či Copilot a AI agent v termináli, s návodom a odkazmi.
        self.ai_tabs = QTabWidget()
        self.ai_tabs.setDocumentMode(True)
        self.ai_tab = AISettingsTab()
        self.ai_tabs.addTab(self.ai_tab, T("Základ"))
        self.ai_api_tab = AIAPISettingsTab()
        self.ai_tabs.addTab(self.ai_api_tab, T("AI s kľúčom"))
        self.mcp_tab = MCPSettingsTab()
        self.ai_tabs.addTab(self.mcp_tab, "MCP")

        self.tabs = QTabWidget()
        self.tabs.addTab(general, T("Všeobecné"))
        self.tabs.addTab(looks, T("Vzhľad"))
        self.tabs.addTab(self.files_tabs, T("Súbory a prenosy"))
        self.tabs.addTab(security, T("Bezpečnosť"))
        self.tabs.addTab(terminal, T("Terminál"))
        self.tabs.addTab(self.ai_tabs, "AI")
        if tab == "aiapi" or (tab == "ai" and AIAPI.enabled()):
            self.tabs.setCurrentWidget(self.ai_tabs)
            self.ai_tabs.setCurrentWidget(self.ai_api_tab)
        elif tab == "ai":
            self.tabs.setCurrentWidget(self.ai_tabs)
        close = QPushButton(T("Zavrieť"))
        close.setDefault(True)
        close.clicked.connect(self.reject)
        row = QHBoxLayout()
        row.addStretch(1)
        row.addWidget(close)
        outer = QVBoxLayout(self)
        outer.setContentsMargins(10, 10, 10, 10)
        outer.addWidget(self.tabs)
        outer.addLayout(row)
        self._load_custom()

    def _update_passwords(self) -> None:
        machine = machine_passwords_allowed()
        self.passwords_box.setEnabled(machine)
        self.passwords_box.setChecked(machine and personal_passwords_allowed())
        self.machine_label.setText(T("Pre všetkých používateľov tohto počítača: povolené") if machine
                                   else T("Pre všetkých používateľov tohto počítača: zakázané správcom"))

    def _passwords_toggled(self, on: bool) -> None:
        Prefs.set("saveServerPasswords", bool(on))
        self._update_passwords()
        if not on:
            self._offer_deleting_passwords()

    def _offer_deleting_passwords(self) -> None:
        """Po vypnutí: zmazať aj už uložené heslá? Len z peňaženky tohto používateľa."""
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Zmazať aj uložené heslá k serverom?"), parent=self)
        box.setInformativeText(T("Zmažú sa len heslá k serverom vo vašej peňaženke (API kľúče k AI ostanú). Ostatní používatelia tohto počítača majú vlastné peňaženky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije."))
        delete = box.addButton(T("Zmazať moje uložené heslá"), QMessageBox.ButtonRole.DestructiveRole)
        box.addButton(T("Nechať"), QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() is delete:
            QMessageBox.information(self, "Rsync Commander", T("Zmazané heslá k serverom: %d") % Secrets.delete_server_passwords())

    def _machine_clicked(self) -> None:
        allow = not machine_passwords_allowed()
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander",
                          T("Povoliť uložené heslá na tomto počítači?") if allow
                          else T("Zakázať uložené heslá pre všetkých používateľov tohto počítača?"), parent=self)
        box.setInformativeText((T("Používatelia si potom môžu heslá k serverom ukladať do svojich peňaženiek (každý si to môže sám vypnúť).") if allow
                                else T("Žiadny používateľ tohto počítača si heslo k serveru neuloží ani nepoužije z peňaženky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca."))
                               + "\n\n" + T("Systém sa opýta na heslo správcu. Nastavenie sa zapíše do %s.") % policy_path())
        go = box.addButton(T("Povoliť…") if allow else T("Zakázať…"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(QMessageBox.StandardButton.Cancel)
        box.exec()
        if box.clickedButton() is not go:
            return
        problem = set_machine_passwords(allow)
        self._update_passwords()
        if problem:
            QMessageBox.warning(self, "Rsync Commander", T("Nastavenie sa nepodarilo zmeniť") + "\n\n" + problem)
        elif problem is None and not allow:
            self._offer_deleting_passwords()

    def _tray_toggled(self, on: bool) -> None:
        Prefs.set("showMenuBarIcon", bool(on))
        self.window_.apply_tray()

    # Téma

    def _load_custom(self) -> None:
        """Farby vlastnej témy do ovládacích prvkov; upravovať sa dajú, len keď je zvolená."""
        theme = Themes.custom()
        enabled = Themes.current_id() == "custom"
        for key, button in self.wells.items():
            button.setStyleSheet(f"background: #{theme[key]}; border: 1px solid palette(mid); border-radius: 3px")
            button.setEnabled(enabled)
        self.monospaced.setChecked(bool(theme.get("monospaced", True)))
        self.monospaced.setEnabled(enabled)

    def _theme_chosen(self, index: int) -> None:
        chosen = self.theme_ids[max(0, index)]
        # Vlastné farby začínajú z témy, ktorá bola zvolená doteraz.
        if chosen == "custom" and not Themes.has_custom() and Themes.current():
            Prefs.set("themeCustom", json.dumps(Themes.current()))
        Prefs.set("themeID", chosen)
        self._load_custom()
        self.window_.apply_theme()

    def set_custom(self, key: str, value) -> None:
        theme = Themes.custom()
        theme[key] = value
        Prefs.set("themeCustom", json.dumps(theme))
        self._load_custom()
        self.window_.apply_theme()

    def _pick_color(self, key: str) -> None:
        color = QColorDialog.getColor(QColor("#" + Themes.custom()[key]), self)
        if color.isValid():
            self.set_custom(key, color.name()[1:].upper())

    def _custom_changed(self) -> None:
        self.set_custom("monospaced", self.monospaced.isChecked())

    # Editor

    def _fill_editors(self) -> None:
        """Zoznam nájdených editorov, zvolený (aj vlastný) a možnosť vybrať inú aplikáciu."""
        current = Prefs.text("editor", "")
        choices = [("", T("Automaticky ($VISUAL, $EDITOR, Kate…)"))] + [(c, t) for t, c in EDITORS if shutil.which(c)]
        if current and current not in [c for c, _t in choices]:
            choices.insert(1, (current, current))
        self.editor.clear()
        self.editor_commands = [c for c, _t in choices]
        self.editor.addItems([t for _c, t in choices])
        self.editor.insertSeparator(self.editor.count())
        self.editor.addItem(T("Iná aplikácia…"))
        self.editor.setCurrentIndex(self.editor_commands.index(current) if current in self.editor_commands else 0)

    def _editor_chosen(self, index: int) -> None:
        if 0 <= index < len(self.editor_commands):
            Prefs.set("editor", self.editor_commands[index])
            return
        path, _ = QFileDialog.getOpenFileName(self, T("Vyberte aplikáciu, v ktorej sa majú súbory upravovať"), "/usr/bin")
        if path and os.access(path, os.X_OK):
            Prefs.set("editor", shlex.quote(path))
        self._fill_editors()

    # Jazyk a vzhľad

    def _language_chosen(self, index: int) -> None:
        code = self.codes[max(0, index)]
        if code == Prefs.text("language", "system"):
            return
        Prefs.set("language", code)
        # Okno sa pri zmene jazyka postaví nanovo, preto až po dokončení tejto akcie.
        window = self.window_
        self.accept()
        QTimer.singleShot(0, window.rebuild)

    def _appearance_chosen(self, index: int) -> None:
        Prefs.set("appearance", self.appearances[max(0, index)])
        apply_appearance()


class DependenciesDialog(QDialog):
    """Prehľad pomocných nástrojov, na ktorých stoja funkcie okna: čo je nainštalované, na čo to je a ako doplniť, čo chýba."""

    @staticmethod
    def tools() -> list[dict]:
        def found(*names: str) -> str | None:
            if ON_WINDOWS:
                # Pribalené nástroje z MSYS2 ležia vedľa ssh; ostatné sa hľadajú v PATH.
                folder = os.path.dirname(ssh_tool())
                for name in names:
                    bundled = os.path.join(folder, name + ".exe")
                    if folder and os.path.isfile(bundled):
                        return bundled
            return next((shutil.which(n) for n in names if shutil.which(n)), None)
        if ON_WINDOWS:
            return DependenciesDialog.windows_tools(found)
        rsync, warning = found("rsync"), None
        if rsync:
            try:
                line = subprocess.run([rsync, "--version"], capture_output=True, text=True, timeout=10).stdout.splitlines()[0]
            except (OSError, IndexError, subprocess.TimeoutExpired):
                line = ""
            match = re.search(r"version\s+(\d+)\.(\d+)[.\d]*", line)
            if match:
                if (int(match.group(1)), int(match.group(2))) < (3, 1):
                    warning = T("funguje s obmedzeniami, odporúča sa 3.1 alebo novší")
                rsync = f"{match.group(0).split()[-1]} – {rsync}"
        return [
            {"name": T("Jadro rsynccommander"), "purpose": T("výpis priečinkov, archívy a prenosy – bez neho okno nič neprenesie"),
             "found": ENGINE, "hint": "./scripts/linux/build.sh && ./scripts/linux/install.sh"},
            {"name": "rsync", "purpose": T("kopírovanie, presun, zrkadlenie a overenie – jadro appky"), "found": rsync,
             "warning": warning, "hint": "sudo apt install rsync"},
            {"name": "ssh", "purpose": T("pripojenie na servery (SSH / SFTP)"), "found": found("ssh"),
             "hint": "sudo apt install openssh-client"},
            {"name": "bsdtar", "purpose": T("archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm"),
             "found": found("bsdtar"), "hint": "sudo apt install libarchive-tools"},
            {"name": "7-Zip", "purpose": T("archívy arj a tie 7z a rar, ktoré tar neprečíta"), "found": found("7zz", "7z", "7za"),
             "hint": "sudo apt install 7zip"},
            {"name": "secret-tool", "purpose": T("heslá k serverom uložené v peňaženke systému"), "found": found(Secrets.TOOL),
             "hint": "sudo apt install libsecret-tools"},
            {"name": "gio", "purpose": T("pripojenie diskov SMB, AFP a NFS"), "found": found("gio"),
             "hint": "sudo apt install gvfs-backends gvfs-fuse"},
            {"name": "libheif", "purpose": T("fotky HEIC v rýchlych akciách (konverzia, otočenie, PDF)"),
             "found": found("heif-convert") if heic_readable() and heic_writable() else None,
             "hint": "sudo apt install libheif-examples"},
            {"name": "pdfunite", "purpose": T("spájanie súborov PDF v rýchlej akcii Vytvoriť PDF"), "found": pdf_merge_tool(),
             "hint": "sudo apt install poppler-utils"},
            {"name": "tesseract", "purpose": T("rýchla akcia Rozpoznať text (OCR obrázkov a skenov PDF)"), "found": found("tesseract"),
             "hint": "sudo apt install tesseract-ocr tesseract-ocr-slk tesseract-ocr-ces"},
            DependenciesDialog.office_tool(),
        ]

    @staticmethod
    def windows_tools(found) -> list[dict]:
        """Na Windowse sú rsync a ssh pribalené k appke, tar je súčasťou systému."""
        system_tar = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "tar.exe")
        seven = next((p for p in (os.path.join(os.environ.get(v, ""), "7-Zip", "7z.exe") for v in ("ProgramFiles", "ProgramFiles(x86)"))
                      if os.path.isfile(p)), None)
        reinstall = T("preinštalujte Rsync Commander")
        return [
            {"name": T("Jadro rsynccommander"), "purpose": T("výpis priečinkov, archívy a prenosy – bez neho okno nič neprenesie"),
             "found": ENGINE, "hint": reinstall},
            {"name": "rsync", "purpose": T("kopírovanie, presun, zrkadlenie a overenie – jadro appky"), "found": found("rsync"),
             "hint": reinstall},
            {"name": "ssh", "purpose": T("pripojenie na servery (SSH / SFTP)"), "found": found("ssh"), "hint": reinstall},
            {"name": "tar", "purpose": T("archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm"),
             "found": system_tar if os.path.isfile(system_tar) else None, "hint": T("súčasť Windows 10 (1803) a novších")},
            {"name": "7-Zip", "purpose": T("archívy arj a tie 7z a rar, ktoré tar neprečíta"), "found": seven,
             "hint": "winget install 7zip.7zip"},
            {"name": "HEIC", "purpose": T("fotky HEIC v rýchlych akciách (konverzia do JPEG, PNG a PDF; na Windowse len čítanie)"),
             "found": T("rozšírenia Windowsu") if windows_heic() else None,
             "hint": "Microsoft Store: HEIF Image Extensions, HEVC Video Extensions"},
            {"name": "PDF", "purpose": T("spájanie súborov PDF v rýchlej akcii Vytvoriť PDF"), "found": pdf_merge_tool(),
             "hint": reinstall},
            DependenciesDialog.office_tool(),
        ]

    @staticmethod
    def office_tool() -> dict:
        """Kancelársky balík na dokumenty → PDF: všetky nájdené, ktoré to vedia, a poznámka o tých, čo nie.
        LibreOffice je veľký – „Nainštalovať chýbajúce“ ho neinštaluje, len ukáže príkaz."""
        usable = [s.name for s in office_suites(refresh=True) if s.engine]
        note = office_others_note()
        hint = ("Microsoft Office " + T("alebo") + " winget install TheDocumentFoundation.LibreOffice" if ON_WINDOWS
                else "sudo apt install libreoffice-writer libreoffice-calc libreoffice-impress")
        return {"name": "Office" if ON_WINDOWS else "LibreOffice",
                "purpose": T("dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF") + (" – " + note if note and not usable else ""),
                "found": ", ".join(usable) or None, "hint": hint, "bulk": False}

    def __init__(self, parent: QWidget) -> None:
        super().__init__(parent)
        self.setWindowTitle(T("Pomocné nástroje"))
        self.body = QVBoxLayout()
        buttons = QDialogButtonBox(QDialogButtonBox.StandardButton.Ok)
        again = buttons.addButton(T("Skontrolovať znova"), QDialogButtonBox.ButtonRole.ActionRole)
        again.setAutoDefault(False)
        again.clicked.connect(self.fill)
        # Chýbajúce balíky z apt sa dajú doinštalovať rovno odtiaľto (heslo si vypýta systém).
        self.install = buttons.addButton(T("Nainštalovať chýbajúce"), QDialogButtonBox.ButtonRole.ActionRole)
        self.install.setAutoDefault(False)
        self.install.clicked.connect(self.install_missing)
        buttons.accepted.connect(self.accept)
        layout = QVBoxLayout(self)
        layout.setContentsMargins(20, 18, 20, 18)
        layout.addLayout(self.body)
        layout.addWidget(buttons)
        self.resize(560, 10)
        self.fill()

    @staticmethod
    def check_at_first_launch(parent: QWidget) -> None:
        settings = Favorites.settings()
        if settings.value("dependenciesShown") is not None:
            return
        settings.setValue("dependenciesShown", True)
        if any(not t["found"] or t.get("warning") for t in DependenciesDialog.tools()):
            DependenciesDialog(parent).exec()

    @staticmethod
    def missing_packages(tools: list[dict]) -> list[str]:
        """Balíky z apt pre chýbajúce nástroje (len tie, čo sa inštalujú cez `sudo apt install`)."""
        packages: list[str] = []
        for tool in tools:
            if not tool["found"] and tool.get("bulk", True) and tool["hint"].startswith("sudo apt install "):
                packages += [p for p in tool["hint"].split()[3:] if p not in packages]
        return packages

    def install_missing(self) -> None:
        offer_packages(self, self.missing, T("všetky funkcie appky"), self.fill)

    def fill(self) -> None:
        while self.body.count():
            item = self.body.takeAt(0)
            if item.widget():
                item.widget().deleteLater()
        tools = self.tools()
        self.missing = self.missing_packages(tools)
        self.install.setVisible(bool(self.missing) and apt_installer() is not None)
        fine = all(t["found"] and not t.get("warning") for t in tools)
        intro = QLabel(T("Všetko, čo appka vie využiť, je nainštalované.") if fine else
                       T("Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova."))
        intro.setWordWrap(True)
        self.body.addWidget(intro)
        for tool in tools:
            ok = bool(tool["found"]) and not tool.get("warning")
            mark, color = ("✓", "#2e9e4f") if ok else (("✗", "#e5484d") if not tool["found"] else ("!", "#e0a030"))
            if tool["found"]:
                state = tool["found"] + (f"<br>{tool['warning']}<br><code>{tool['hint']}</code>" if tool.get("warning") else "")
            else:
                state = f"{T('chýba')} – <code>{tool['hint']}</code>"
            label = QLabel(f"<table><tr><td style='color:{color}; font-size:16pt; padding-right:10px'>{mark}</td>"
                           f"<td><b>{tool['name']}</b><br><span style='color:gray'>{tool['purpose']}</span><br>{state}</td></tr></table>")
            label.setTextFormat(Qt.TextFormat.RichText)
            label.setWordWrap(True)
            label.setTextInteractionFlags(Qt.TextInteractionFlag.TextSelectableByMouse)
            self.body.addWidget(label)


# Otvorené hlavné okno (po zmene jazyka sa stavia nanovo).
WINDOWS: list = []


# MARK: - Hlavné okno --------------------------------------------------------------------------------

class MainWindow(QMainWindow):
    updateChecked = Signal(object, bool)
    updateProgress = Signal(int, int)
    updateReady = Signal(object)
    remoteDone = Signal(object)  # dokončenie príkazu na serveri (funkcia, ktorá sa spustí v hlavnom vlákne)

    def __init__(self) -> None:
        super().__init__()
        self.preview_window: PreviewWindow | None = None
        self.rebuilding = False
        self.quitting = False
        self.tray: Tray | None = None
        self.updateChecked.connect(self._update_checked)
        self.updateProgress.connect(self._update_progress)
        self.updateReady.connect(self._update_ready)
        self.remoteDone.connect(lambda finish: finish())
        self.update_dialog: QProgressDialog | None = None
        self.update_cancelled = False
        self.setWindowTitle("Rsync Commander")
        self.setWindowIcon(app_icon())
        self.settings = QSettings("rsync-commander", "rsync-commander")
        # Kroky pred prenosom (kontrola cieľa, rozbalenie z archívu), ktoré ešte bežia.
        self.pending = 0

        self.left, self.right = Pane(self, "left"), Pane(self, "right")
        self.active = self.left
        for pane in (self.left, self.right):
            pane.activated.connect(lambda p=pane: self.set_active(p))
            pane.command.connect(lambda name, p=pane: self.run_command(name, p))
            pane.pathChanged.connect(self.save_state)
            pane.pathChanged.connect(lambda: self.schedule_preview())
            pane.table.selectionModel().selectionChanged.connect(lambda *_: self.schedule_preview())
            pane.pathChanged.connect(lambda p=pane: self._connecting(p))
            pane.table.selectionModel().currentChanged.connect(lambda *_: self.refresh_preview())
            pane.loadFinished.connect(lambda: self.refresh_preview())
            pane.loadFinished.connect(lambda p=pane: self._connecting(p, done=True))
            pane.transferRequested.connect(lambda sources, destination, move: self.transfer(
                "move" if move else "copy", sources=sources, destination=destination))
            pane.connectFailed.connect(lambda path, message, p=pane: self.server_problem(p, path, message))
            pane.sendRequested.connect(self.send_to_server)

        panes = QSplitter(Qt.Orientation.Horizontal)
        panes.addWidget(self.left)
        panes.addWidget(self.right)
        panes.setChildrenCollapsible(False)
        panes.setHandleWidth(10)

        # Tlačidlá príkazov s plným textom; do užšieho okna sa skrátia (fit_buttons).
        self.command_buttons: list[tuple[QPushButton, str]] = []

        def push(title: str, name: str, tip: str) -> QPushButton:
            button = QPushButton(T(title))
            self.command_buttons.append((button, T(title)))
            button.setToolTip(T(tip))
            button.setFocusPolicy(Qt.FocusPolicy.NoFocus)
            button.clicked.connect(lambda _=False, n=name: self.run_command(n))
            return button

        def small(icon: QIcon, text: str, tip: str, action) -> QToolButton:
            button = QToolButton()
            if icon.isNull():
                button.setText(text)
            else:
                button.setIcon(icon)
            button.setToolTip(T(tip))
            button.setFocusPolicy(Qt.FocusPolicy.NoFocus)
            button.clicked.connect(lambda _=False: action())
            return button

        # Lišta ako na macOS: prenosy, medzera, úpravy priečinka, vpravo zobrazenie a panely.
        # Dve skupiny vedľa seba; do úzkeho okna sa poukladajú pod seba (fit_buttons).
        bar = QBoxLayout(QBoxLayout.Direction.LeftToRight)
        bar.setContentsMargins(0, 0, 0, 0)
        bar.setSpacing(18)
        transfers_row = QHBoxLayout()
        transfers_row.setSpacing(8)
        folder_row = QHBoxLayout()
        folder_row.setSpacing(8)
        bar.addLayout(transfers_row)
        bar.addLayout(folder_row, 1)
        for title, name, tip in (
                ("Kopírovať → F5", "copy", "Skopíruje označené položky do priečinka v druhom paneli (F5)"),
                ("Presunúť → F6", "move", "Presunie označené položky do priečinka v druhom paneli (F6)"),
                ("Zrkadliť →", "mirror", "Cieľ bude presnou kópiou zdroja – čo v zdroji nie je, v cieli sa zmaže"),
                ("Overiť →", "verify", "Porovná zdroj a cieľ kontrolnými súčtami, nič nemení")):
            transfers_row.addWidget(push(title, name, tip))
        transfers_row.addWidget(push("Porovnať…", "compare", "Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (Ctrl+D)."))
        transfers_row.addStretch(1)
        for title, name, tip in (
                ("Nový priečinok F7", "mkdir", "Vytvorí priečinok v aktívnom paneli (F7)"),
                ("Upraviť F4", "edit", "Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť."),
                ("Premenovať F2", "rename", "Premenuje označenú položku v aktívnom paneli (F2 alebo Shift+F6)"),
                ("Zmazať F8", "delete", "Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo Delete)")):
            folder_row.addWidget(push(title, name, tip))
        self.trash_button = small(QIcon.fromTheme("user-trash"), "🗑", "Vysypať kôš…", self.empty_trash)
        folder_row.addWidget(self.trash_button)
        folder_row.addStretch(1)
        self.hidden_box = QCheckBox(T("Skryté súbory"))
        self.hidden_box.setToolTip(T("Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (Ctrl+H)"))
        self.hidden_box.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.hidden_box.toggled.connect(self.set_hidden)
        folder_row.addWidget(self.hidden_box)
        folder_row.addWidget(small(QIcon(), "=", "Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom", self.same_path))
        folder_row.addWidget(small(QIcon.fromTheme("exchange-positions", QIcon.fromTheme("view-refresh-symbolic")), "⇄",
                            "Vymeniť obsah panelov", self.swap_panes))
        folder_row.addWidget(small(QIcon.fromTheme("view-refresh"), "⟳", "Obnoviť oba panely (Ctrl+R)", self.refresh))
        folder_row.addWidget(small(QIcon.fromTheme("help-contents", QIcon.fromTheme("help-about")), "?",
                            "Návod (otvorí sa v prehliadači)", self.open_help))

        top = QWidget()
        top_layout = QVBoxLayout(top)
        top_layout.setContentsMargins(14, 14, 14, 5)
        top_layout.setSpacing(10)
        top_layout.addWidget(panes, 1)
        top_layout.addLayout(bar)
        self.button_bar, self.button_rows, self.button_area = bar, (transfers_row, folder_row), top

        self.options = Options(self.settings)
        self.options.changed.connect(self.schedule_preview)
        self.preview_timer = QTimer(self)
        self.preview_timer.setSingleShot(True)
        self.preview_timer.setInterval(150)
        self.preview_timer.timeout.connect(self.update_preview)
        self.preview_process: QProcess | None = None
        self.remote_editor = RemoteEditor(self)
        self.remote_editor.status.connect(self.status)
        self.remote_editor.failure.connect(self.warn)
        self.transfers = Transfers()
        self.transfers.finishedJob.connect(self.job_finished)
        global SCHEDULER
        if SCHEDULER is None:
            # Jeden plánovač pre celú appku (prvé okno); spustí sa, keď okno stojí.
            SCHEDULER = Scheduler(self)
            QTimer.singleShot(1500, SCHEDULER.begin)
        global NETWORK_MOUNTS
        if NETWORK_MOUNTS is None:
            # Sieťové disky pripojené appkou – jedna evidencia pre celú appku (odpojenie pri uspaní a zmene siete).
            NETWORK_MOUNTS = NetworkMounts(self)
        self.transfers.changed.connect(NETWORK_MOUNTS.transfers_changed)
        self.pane_paths: dict[str, str] = {}
        for pane in (self.left, self.right):
            pane.pathChanged.connect(lambda p=pane: self._pane_moved(p))
        self.transfers.window_button.clicked.connect(self.show_transfers)
        SCHEDULER.changed.connect(self.update_schedule_button)
        self.update_schedule_button()
        self.transfers_window: TransfersWindow | None = None
        self.transfers.log_toggle.setToolTip(T("Zobraziť alebo skryť výpis rsyncu"))
        bottom = QWidget()
        bottom_layout = QVBoxLayout(bottom)
        bottom_layout.setContentsMargins(14, 5, 14, 10)
        bottom_layout.setSpacing(10)
        bottom_layout.addWidget(self.options)
        bottom_layout.addWidget(self.transfers, 1)

        # Deliaca čiara medzi panelmi a spodkom sa dá ťahať (QSplitter), výška sa pamätá.
        self.splitter = QSplitter(Qt.Orientation.Vertical)
        self.splitter.addWidget(top)
        self.splitter.addWidget(bottom)
        self.splitter.setStretchFactor(0, 1)
        self.splitter.setChildrenCollapsible(False)
        self.setCentralWidget(self.splitter)
        self.bottom = bottom
        # Výška spodku s otvoreným výpisom; po zavretí výpisu sa spodok stiahne a panely sa natiahnu (ako na macOS).
        self.log_height = 240
        self.setMinimumSize(960, 520)

        shortcuts = {"F5": "copy", "F6": "move", "F7": "mkdir", "F8": "delete", "Delete": "delete", "F2": "rename",
                     "F4": "edit", "Shift+F6": "rename"}
        for key, name in shortcuts.items():
            QShortcut(QKeySequence(key), self, activated=lambda n=name: self.run_command(n))
        QShortcut(QKeySequence("Ctrl+L"), self, activated=lambda: (self.active.path_field.setFocus(), self.active.path_field.selectAll()))
        QShortcut(QKeySequence("Ctrl+U"), self, activated=self.swap_panes)
        QShortcut(QKeySequence("Ctrl+="), self, activated=self.same_path)
        QShortcut(QKeySequence("Ctrl+R"), self, activated=self.refresh)
        QShortcut(QKeySequence("Ctrl+Shift+."), self, activated=lambda: self.hidden_box.toggle())
        self.build_menu()
        self.update_trash_button()

        self.restore_state()
        if not ENGINE:
            QTimer.singleShot(0, lambda: QMessageBox.critical(self, T("Jadro rsynccommander sa nenašlo"),
                              T("Zostavte ho príkazom ./scripts/linux/build.sh alebo nastavte RSYNCCOMMANDER_ENGINE.")))

    # Hlavné menu (rovnaké ponuky ako na macOS)


    def fit_buttons(self) -> None:
        """Lišta príkazov podľa šírky okna: plné texty v jednom riadku, potom bez klávesov (F5…),
        a keď ani to nestačí, dve skupiny pod sebou.

        Písmo a okraje tlačidiel sa medzi systémami líšia (na Windowse sú širšie) a text, ktorý sa
        nezmestí, by Qt orezalo z oboch strán. Klávesy ostávajú v bublinovej nápovedi a v menu.
        """
        margins = self.button_area.layout().contentsMargins()
        # Šírka okna, nie lišty: tá sa pri zmene veľkosti okna prepočíta až po tejto funkcii.
        available = self.width() - margins.left() - margins.right()
        full = lambda text: text  # noqa: E731
        no_key = lambda text: re.sub(r"\s+F\d+$", "", text)  # noqa: E731
        bare = lambda text: re.sub(r"\s+→$", "", no_key(text))  # noqa: E731
        across, stacked = QBoxLayout.Direction.LeftToRight, QBoxLayout.Direction.TopToBottom
        for direction, shorten in ((across, full), (across, no_key), (stacked, full), (stacked, no_key), (stacked, bare)):
            if self.button_bar.direction() != direction:
                self.button_bar.setDirection(direction)
                self.button_bar.setSpacing(18 if direction == across else 8)
            for button, text in self.command_buttons:
                if button.text() != shorten(text):
                    button.setText(shorten(text))
            # Vnorené rozloženia si šírku pamätajú až do najbližšieho prekreslenia – tu ju treba hneď.
            for layout in (*self.button_rows, self.button_bar):
                layout.invalidate()
            if self.button_bar.sizeHint().width() <= available:
                break

    def resizeEvent(self, event) -> None:  # noqa: N802
        super().resizeEvent(event)
        self.fit_buttons()

    def build_menu(self) -> None:
        bar = self.menuBar()

        def add(menu: QMenu, title: str, action, shortcut: str = "", shown_only: bool = False) -> QAction:
            item = menu.addAction(T(title))
            item.triggered.connect(lambda _=False: action())
            if shortcut:
                item.setShortcut(QKeySequence(shortcut))
                if shown_only:
                    # Skratku obsluhuje zoznam súborov sám (v poli s cestou znamená Ctrl+C kopírovanie textu).
                    item.setShortcutContext(Qt.ShortcutContext.WidgetShortcut)
            return item

        file_menu = bar.addMenu(T("Súbor"))
        add(file_menu, "Pripojiť sa k serveru…", self.connect_dialog, "Ctrl+K")
        add(file_menu, "Zrušiť prístup medzi servermi…", self.forget_pair)
        add(file_menu, "Vysypať kôš…", self.empty_trash)
        file_menu.addSeparator()
        add(file_menu, "Nastavenia…", self.open_settings, "Ctrl+,")
        file_menu.addSeparator()
        add(file_menu, "Ukončiť Rsync Commander", self.quit_app, "Ctrl+Q")
        self.file_menu = file_menu

        edit = bar.addMenu(T("Úpravy"))
        add(edit, "Kopírovať", lambda: self.active.copy_selection(), "Ctrl+C", shown_only=True)
        add(edit, "Vložiť", lambda: self.active.paste(), "Ctrl+V", shown_only=True)
        add(edit, "Presunúť sem", lambda: self.active.paste(move=True), "Ctrl+Shift+V", shown_only=True)
        add(edit, "Vybrať všetko", lambda: self.active.table.selectAll(), "Ctrl+A", shown_only=True)

        pane = bar.addMenu(T("Panel"))
        add(pane, "Náhľad", self.toggle_preview, "Ctrl+Y")
        add(pane, "Filtrovať názvy", lambda: self.active.toggle_filter(True), "Ctrl+F")
        self.hidden_action = add(pane, "Zobraziť skryté súbory", lambda: self.hidden_box.toggle(), "Ctrl+H")
        self.hidden_action.setCheckable(True)
        pane.addSeparator()
        add(pane, "Predošlý priečinok", lambda: self.active.go_back(), "Alt+Left")
        add(pane, "Nasledujúci priečinok", lambda: self.active.go_forward(), "Alt+Right")
        pane.addSeparator()
        add(pane, "Nová karta", lambda: self.active.new_tab(), "Ctrl+T")
        add(pane, "Ďalšia karta", lambda: self.active.cycle_tab(1), "Ctrl+Tab")
        add(pane, "Predošlá karta", lambda: self.active.cycle_tab(-1), "Ctrl+Shift+Tab")
        add(pane, "Zavrieť kartu alebo okno", self.close_tab_or_window, "Ctrl+W")

        tools = bar.addMenu(T("Nástroje"))
        add(tools, "Porovnať priečinky…", self.compare_folders, "Ctrl+D")
        add(tools, "Porovnať súbory…", self.diff_files, "Ctrl+Alt+D")
        add(tools, "Hľadať súbory…", self.search_files, "Ctrl+Shift+F")
        add(tools, "Hľadať duplicity…", self.find_duplicates, "Ctrl+Alt+Shift+F")
        add(tools, "Hromadne premenovať…", self.multi_rename, "Ctrl+Shift+R")
        add(tools, "Zmeniť dátum a atribúty…", self.change_attributes, "Ctrl+Alt+A")
        add(tools, "Kontrolné súčty…", self.checksums, "Ctrl+Alt+K")
        add(tools, "Spočítať veľkosť priečinkov", lambda: self.active.compute_sizes(), "Ctrl+Alt+I")
        add(tools, "Čo zaberá miesto…", self.space_usage, "Ctrl+Alt+U")
        tools.addSeparator()
        add(tools, "Otvoriť Terminál v tomto priečinku", self.open_terminal, "Ctrl+Alt+T")
        add(tools, "TFTP – zariadenie v sieti…", self.tftp)
        add(tools, "Sériová konzola…", self.serial_console)
        add(tools, "Vymazať celý USB kľúč alebo kartu…", self.wipe_device)
        tools.addSeparator()
        add(tools, "Spýtať sa AI…", self.ask_ai, "Ctrl+Alt+J")
        add(tools, "Otvoriť AI agenta v tomto priečinku", self.open_ai_agent, "Ctrl+Alt+Shift+J")
        add(tools, "Roztriediť priečinok (AI)…", self.tidy_folder)
        add(tools, "Nastavenia AI…", lambda: self.open_settings("ai"))
        self.tools_menu = tools

        self.jobs_menu = bar.addMenu(T("Úlohy"))
        self.jobs_menu.setToolTipsVisible(True)
        self.jobs_menu.aboutToShow.connect(self.fill_jobs_menu)
        # Skratky platia aj vtedy, keď sa ponuka ešte neotvorila.
        for key, action in (("Ctrl+S", self.save_job_dialog), ("Ctrl+P", lambda: self.transfers.toggle_pause()),
                            ("Ctrl+.", lambda: self.transfers.cancel_clicked())):
            QShortcut(QKeySequence(key), self, activated=action)
        self.fill_jobs_menu()

        window_menu = bar.addMenu(T("Okno"))
        add(window_menu, "Okno s panelmi", lambda: (self.raise_(), self.activateWindow()), "Ctrl+1")
        add(window_menu, "Prenosy", self.show_transfers, "Ctrl+2")

        help_menu = bar.addMenu(T("Pomocník"))
        add(help_menu, "Návod…", self.open_help, "F1")
        help_menu.addSeparator()
        add(help_menu, "Skontrolovať aktualizácie…", lambda: self.check_updates(manual=True))
        add(help_menu, "Pomocné nástroje…", lambda: DependenciesDialog(self).exec())
        help_menu.addSeparator()
        add(help_menu, "O aplikácii Rsync Commander", self.show_about)
        self.help_menu = help_menu

    def show_about(self) -> None:
        """Verzia appky a rsyncu, licencia a odkaz na zdrojové kódy."""
        rsync = os.path.join(os.path.dirname(ssh_tool()), "rsync.exe") if ON_WINDOWS else shutil.which("rsync")
        line = T("rsync sa nenašiel")
        if rsync and os.path.isfile(rsync):
            try:
                first = subprocess.run([rsync, "--version"], capture_output=True, text=True, timeout=10,
                                       **NO_WINDOW).stdout.splitlines()[0]
                match = re.search(r"version\s+(\S+)", first)
                line = f"rsync {match.group(1) if match else '?'} – {rsync}"
            except (OSError, IndexError, subprocess.TimeoutExpired):
                pass
        url = "https://github.com/Lacike007/rsync-commander"
        box = QMessageBox(self)
        box.setWindowTitle(T("O aplikácii Rsync Commander"))
        box.setIconPixmap(app_icon().pixmap(64, 64))
        box.setTextFormat(Qt.TextFormat.RichText)
        box.setText(f"<b>Rsync Commander {VERSION}</b><br>{T('Dvojpanelový správca súborov nad rsyncom')}")
        box.setInformativeText(f"{html.escape(line)}<br>{T('Licencia MIT')}<br><a href=\"{url}\">github.com/Lacike007/rsync-commander</a>")
        box.setTextInteractionFlags(Qt.TextInteractionFlag.TextBrowserInteraction)
        box.exec()

    def fill_jobs_menu(self) -> None:
        menu = self.jobs_menu
        menu.clear()

        def add(title: str, action, hint: str = "", enabled: bool = True) -> None:
            # Skratka je len napísaná: obsluhuje ju QShortcut okna (ponuka sa stavia pri každom otvorení).
            item = menu.addAction(T(title) + (f"\t{hint}" if hint else ""))
            item.setEnabled(enabled)
            item.triggered.connect(lambda _=False: action())
        add("Uložiť ako úlohu…", self.save_job_dialog, "Ctrl+S")
        add("Spravovať úlohy…", self.manage_jobs)
        add("Naplánovať prenos…", self.schedule_dialog)
        add("Naplánované prenosy…", self.show_transfers)
        menu.addSeparator()
        add("Pozastaviť alebo pokračovať v prenose", self.transfers.toggle_pause, "Ctrl+P", self.transfers.busy)
        add("Zrušiť prenos", lambda: self.transfers.cancel_clicked(), "Ctrl+.", self.transfers.busy)
        saved = SavedJobs.load()
        if saved:
            menu.addSeparator()
        for job in saved:
            item = menu.addAction(job.get("name") or SavedJobs.summary(job))
            item.setToolTip(plain(SavedJobs.summary(job)))
            item.triggered.connect(lambda _=False, j=job: self.run_saved(j))

    def update_schedule_button(self) -> None:
        """Budík vedľa „Prenosy…“: len keď je niečo naplánované; ponuka s naplánovanými prenosmi."""
        button = self.transfers.schedule_button
        pending = SCHEDULER.pending if SCHEDULER is not None else []
        button.setVisible(bool(pending))
        if not pending:
            return
        button.setText("⏰" + (f" {len(pending)}" if len(pending) > 1 else ""))
        first = pending[0]
        when = describe_when(datetime.datetime.fromtimestamp(first["nextRun"]))
        button.setToolTip(plain(T("Naplánované: „%s“ %s") % (first.get("name", ""), when)
                                + (" · " + T("spolu %d") % len(pending) if len(pending) > 1 else "")))
        menu = QMenu(button)
        for item in pending:
            item_id = item["id"]
            sub = menu.addMenu("⏰ " + item.get("name", "") + " – "
                               + describe_when(datetime.datetime.fromtimestamp(item["nextRun"])))
            sub.setToolTip(plain(SavedJobs.summary(item["job"])))
            sub.addAction(T("Spustiť teraz"), lambda i=item_id: SCHEDULER.run(i))
            sub.addAction(T("Zrušiť naplánovanie"), lambda i=item_id: self.cancel_scheduled(i))
        menu.addSeparator()
        menu.addAction(T("Otvoriť okno Prenosy"), self.show_transfers)
        old = button.menu()
        button.setMenu(menu)
        if old is not None:
            old.deleteLater()

    def cancel_scheduled(self, item_id: str) -> None:
        item = next((i for i in SCHEDULER.items if i["id"] == item_id), None)
        if item is None:
            return
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Zrušiť naplánovaný prenos „%s“?") % item.get("name", ""), parent=self)
        box.setInformativeText(SavedJobs.summary(item["job"]))
        yes = box.addButton(T("Zrušiť naplánovanie"), QMessageBox.ButtonRole.DestructiveRole)
        box.addButton(T("Nechať"), QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() is yes:
            SCHEDULER.remove(item_id)

    def show_transfers(self) -> None:
        if self.transfers_window is None:
            self.transfers_window = TransfersWindow(self, self.transfers)
        self.transfers_window.show()
        self.transfers_window.raise_()
        self.transfers_window.activateWindow()

    # Uložené úlohy

    def save_job_dialog(self) -> None:
        """Uloží prenos z aktívneho panela do druhého ako pomenovanú úlohu."""
        source, target = self.active, self.passive
        if source.archive or target.archive:
            self.warn(T("Archív je len na čítanie"))
            return
        if not source.path or not target.path:
            return
        selection = [e.path for e in source.selected_entries()]
        # Server → server: spojenie sa skontroluje už teraz; voľba „cez tento počítač“ sa uloží s úlohou.
        self.with_pair(selection or [source.path], target.path, [],
                       lambda more: self.save_job_dialog_open(source, target, selection, more))

    def save_job_dialog_open(self, source: "Pane", target: "Pane", selection: list[str], more: list[str]) -> None:
        dialog = QDialog(self)
        dialog.setWindowTitle(T("Uložiť ako úlohu"))
        info = QLabel((T("Označené položky (%d) z %s") % (len(selection), source.path) if selection
                       else T("Obsah priečinka %s") % source.path)
                      + T("\n→ %s\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.") % target.path)
        info.setWordWrap(True)
        name = QLineEdit(f"{Pane.tab_title(source.path)} → {Pane.tab_title(target.path)}")
        mode = QComboBox()
        for key, title in MODE_TITLES.items():
            mode.addItem(T(title), key)
        form = QFormLayout()
        form.addRow(T("Názov:"), name)
        form.addRow(T("Režim:"), mode)
        buttons = QDialogButtonBox()
        buttons.addButton(T("Uložiť"), QDialogButtonBox.ButtonRole.AcceptRole).setDefault(True)
        buttons.addButton(T("Zrušiť"), QDialogButtonBox.ButtonRole.RejectRole).setAutoDefault(False)
        buttons.accepted.connect(dialog.accept)
        buttons.rejected.connect(dialog.reject)
        layout = QVBoxLayout(dialog)
        layout.addWidget(info)
        layout.addLayout(form)
        layout.addWidget(buttons)
        dialog.resize(520, dialog.sizeHint().height())
        name.setFocus()
        name.selectAll()
        if dialog.exec() != QDialog.DialogCode.Accepted:
            return
        self.save_job(name.text(), mode.currentData(), selection or [source.path], target.path, contents=not selection,
                      extra_flags=more)

    def save_job(self, name: str, mode: str, sources: list[str], destination: str, contents: bool,
                 extra_flags: list[str] | None = None) -> dict:
        job = {"id": uuid.uuid4().hex, "mode": mode, "sources": sources, "destination": destination, "contents": contents,
               # Skúška nanečisto sa do úlohy neukladá; „cez tento počítač“ (--via-mac) áno.
               "flags": [f for f in self.options.flags() if f != "--dry-run"] + list(extra_flags or [])}
        job["name"] = name.strip()[:200] or SavedJobs.summary(job)
        SavedJobs.save(SavedJobs.load() + [job])
        self.status(T("Úloha uložená – nájdete ju v menu Úlohy."))
        return job

    def manage_jobs(self) -> None:
        dialog = JobsDialog(self)
        if dialog.exec() != QDialog.DialogCode.Accepted:
            return
        if dialog.to_schedule:
            self.schedule(dialog.to_schedule, dialog.to_schedule.get("name") or SavedJobs.summary(dialog.to_schedule))
        elif dialog.chosen:
            self.run_saved(dialog.chosen)

    def schedule_dialog(self) -> None:
        """Úlohy → Naplánovať prenos…: označené položky (alebo obsah priečinka) do druhého panela v zvolený čas."""
        source, target = self.active, self.passive
        if source.archive or target.archive:
            self.warn(T("Archív je len na čítanie"))
            return
        if not source.path or not target.path:
            return
        selection = [e.path for e in source.selected_entries()]
        job = {"mode": "copy", "sources": selection or [source.path], "destination": target.path, "contents": not selection,
               "flags": [f for f in self.options.flags() if f != "--dry-run"]}
        name = f"{Pane.tab_title(source.path)} → {Pane.tab_title(target.path)}"
        # Server → server: spojenie sa skontroluje už teraz; voľba „cez tento počítač“ sa uloží s plánom.
        self.with_pair(job["sources"], target.path, job["flags"],
                       lambda more: self.schedule(dict(job, flags=job["flags"] + more), name))

    def schedule(self, job: dict, name: str, existing: dict | None = None) -> None:
        job = {k: job[k] for k in ("mode", "sources", "destination", "contents", "flags") if k in job}
        dialog = ScheduleDialog(self, job, name, existing)
        if dialog.exec() != QDialog.DialogCode.Accepted or dialog.result_item is None or SCHEDULER is None:
            return
        item = dialog.result_item
        if existing:
            SCHEDULER.replace(item)
        else:
            SCHEDULER.add(item)
        self.status(T("Naplánované: „%s“ %s – vidno ho v okne Prenosy.")
                    % (item["name"], describe_when(datetime.datetime.fromtimestamp(item["nextRun"]))))

    def run_saved(self, job: dict) -> None:
        """Spustí uloženú úlohu. Zrkadlenie a presun si potvrdenie pýtajú samy."""
        sources = [s for s in job["sources"] if isinstance(s, str)]
        missing = next((s for s in sources if not is_remote(s) and not os.path.lexists(s)), None)
        if not sources or missing:
            self.warn(T("Zdroj úlohy sa nenašiel"), missing or "")
            return
        if job["mode"] not in ("mirror", "move"):
            box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Spustiť úlohu „%s“?") % job.get("name", ""), parent=self)
            box.setInformativeText(SavedJobs.summary(job))
            go = box.addButton(T("Spustiť"), QMessageBox.ButtonRole.AcceptRole)
            box.addButton(QMessageBox.StandardButton.Cancel)
            box.exec()
            if box.clickedButton() is not go:
                return
        flags = [f for f in job.get("flags", []) if isinstance(f, str)]
        self.transfer(job["mode"], sources=sources, destination=job["destination"],
                      contents=bool(job.get("contents")), option_flags=flags)

    # Nástroje

    def multi_rename(self) -> None:
        pane = self.active
        if pane.is_virtual:
            self.warn(T("Hromadné premenovanie funguje v priečinku"), T("Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok."))
            return
        if pane.archive:
            self.warn(T("Archív je len na čítanie"))
            return
        names = [e.name for e in pane.selected_entries()]
        if not names:
            self.warn(T("Nie je nič označené"), T("Označte v aktívnom paneli položky, ktoré chcete premenovať."))
            return
        dialog = MultiRenameDialog(self, pane.path, names, [e.name for e in pane.model.all_entries])
        self.rename_dialog = dialog
        if dialog.exec() != QDialog.DialogCode.Accepted:
            if dialog.wants_api_settings:
                self.open_settings("aiapi")
            return
        pane.navigate(pane.path, set(dialog.results), remember=False)
        if self.passive.plain:
            self.passive.reload()
        pane.table.setFocus()
        if dialog.failure:
            self.warn(T("Premenovanie sa nedokončilo"), dialog.failure)

    def search_files(self) -> None:
        pane = self.active
        if pane.archive or not pane.path:
            self.warn(T("Archív je len na čítanie"))
            return
        dialog = SearchDialog(self, pane.path, pane.show_hidden)
        self.search_dialog = dialog
        accepted = dialog.exec() == QDialog.DialogCode.Accepted
        if accepted and dialog.virtual:
            pane.show_virtual(dialog.virtual[0], dialog.folder, dialog.virtual[1])
            pane.table.setFocus()
        elif accepted and dialog.target:
            folder, name = dialog.target
            pane.navigate(folder, {name})
            pane.table.setFocus()

    def checksums(self) -> None:
        """Kontrolné súčty označených súborov; jeden súbor so súčtami (SHA256SUMS …) sa rovno overí."""
        pane = self.active
        if pane.archive or not pane.path:
            self.warn(T("Archív je len na čítanie"))
            return
        chosen = pane.selected_entries()
        if not chosen:
            entry = pane.current_entry()
            chosen = [entry] if entry and not entry.is_parent else []
        if not chosen:
            self.warn(T("Nie sú označené žiadne súbory"),
                      T("Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS)."))
            return
        if pane.remote and (pane.path[:8].lower() == "rsync://" or "::" in pane.path.split("/")[0]):
            self.warn(T("Na tomto serveri sa súčty počítať nedajú"),
                      T("Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz."))
            return
        if pane.remote and all(e.is_dir for e in chosen):
            self.warn(T("Na serveri sa počítajú len súbory"), T("Označte súbory – priečinky na serveri sa neprechádzajú."))
            return
        names = [e.name for e in chosen if not (pane.remote and e.is_dir)]
        dialog = ChecksumDialog(self, pane.path, names, {e.name for e in chosen if e.is_dir})
        self.checksum_dialog = dialog
        dialog.exec()

    # Ikona v paneli úloh

    def apply_tray(self) -> None:
        """S ikonou v paneli úloh ostane appka po zatvorení okna bežať; bez nej sa zatvorením okna ukončí."""
        wanted = Prefs.flag("showMenuBarIcon") and QSystemTrayIcon.isSystemTrayAvailable()
        if wanted and self.tray is None:
            self.tray = Tray(self)
        elif not wanted and self.tray is not None:
            self.tray.icon.hide()
            self.tray.deleteLater()
            self.tray = None
        QApplication.setQuitOnLastWindowClosed(self.tray is None)

    def show_window(self) -> None:
        self.setWindowState(self.windowState() & ~Qt.WindowState.WindowMinimized)
        self.show()
        self.raise_()
        self.activateWindow()
        # Appka mohla dlho bežať v paneli úloh, kým apt nainštaloval novú verziu.
        QTimer.singleShot(400, lambda: InstalledVersion.offer(self))

    def ask_about_background_once(self) -> None:
        """Raz (pri prvom spustení, aj po aktualizácii): appka s ikonou v paneli úloh po zatvorení okna nekončí –
        ikona býva schovaná (Windows ju dá pod šípku pri hodinách, GNOME bez doplnku ju neukáže), tak to treba povedať."""
        settings = Favorites.settings()
        if settings.value("backgroundAsked") is not None:
            return
        settings.setValue("backgroundAsked", True)
        if not QSystemTrayIcon.isSystemTrayAvailable():
            return  # bez oznamovacej oblasti sa appka zatvorením okna aj tak ukončí
        box = QMessageBox(QMessageBox.Icon.Information, "Rsync Commander", T("Rsync Commander beží aj na pozadí"), parent=self)
        place = (T("Po zatvorení okna appka nekončí – ostane ikona v oznamovacej oblasti pri hodinách, kde vidno aj priebeh prenosov. Windows ju často schová pod šípku ^ vedľa hodín.")
                 if ON_WINDOWS else
                 T("Po zatvorení okna appka nekončí – ostane ikona v oznamovacej oblasti (paneli úloh), kde vidno aj priebeh prenosov. Niektoré plochy ikonu schovajú do ponuky alebo ju bez doplnku neukážu vôbec."))
        box.setInformativeText(place + "\n\n" + T("Naplánované prenosy sa spúšťajú, len kým appka beží. Okno znova otvoríte opätovným spustením appky. Zmeniť sa to dá kedykoľvek v Nastavenia → Všeobecné."))
        keep = box.addButton(T("Nechať bežať na pozadí"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Ukončiť pri zatvorení okna"), QMessageBox.ButtonRole.RejectRole)
        box.setDefaultButton(keep)
        box.exec()
        Prefs.set("showMenuBarIcon", box.clickedButton() is keep)
        self.apply_tray()

    def quit_app(self) -> None:
        self.quitting = True
        if self.close():
            QApplication.quit()
        else:
            self.quitting = False

    # Nastavenia, téma, náhľad

    def open_settings(self, tab: str = "general") -> None:
        SettingsDialog(self, tab).exec()
        self.options.refresh_ai()

    def change_attributes(self) -> None:
        """Dátum zmeny a atribúty označených položiek (lokálne)."""
        pane = self.active
        if pane.remote or pane.archive:
            self.warn(T("Atribúty sa menia na tomto počítači"), T("Otvorte v paneli priečinok na disku."))
            return
        paths = [e.path for e in pane.selected_entries() if not e.is_parent]
        if not paths:
            self.warn(T("Nie sú označené žiadne súbory"), T("Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty."))
            return
        dialog = AttributesDialog(self, paths)
        self.attributes_dialog = dialog
        dialog.exec()
        if dialog.changed_any:
            pane.reload()

    def tftp(self) -> None:
        """TFTP: označený súbor do zariadenia (switch, router …) alebo súbor zo zariadenia do priečinka panela."""
        pane = self.active
        if pane.remote or pane.archive or not pane.path:
            self.warn(T("TFTP pracuje s priečinkom na tomto počítači"), T("Otvorte v paneli priečinok na disku."))
            return
        file = next((e.path for e in pane.selected_entries() if not e.is_dir and not e.is_parent), None)
        dialog = TFTPDialog(self, pane.path, file)
        self.tftp_dialog = dialog
        dialog.exec()
        if dialog.downloaded:
            pane.navigate(pane.path, {os.path.basename(dialog.downloaded)}, remember=False)

    def wipe_device(self) -> None:
        """Vymazať celý USB kľúč alebo kartu (prepísať nulami a znova naformátovať); len Linux a Windows."""
        if self.transfers.busy or self.transfers.shredding:
            self.warn(T("Počkajte, kým skončí prebiehajúci prenos."))
            return
        WipeDeviceDialog.start(self)

    def serial_console(self) -> None:
        """Sériová konzola switcha a pod. cez USB kábel; záznam relácie ide do lokálneho priečinka aktívneho panela."""
        pane = self.active
        dialog = SerialConsoleDialog(self, None if pane.remote or pane.archive or not pane.path else pane.path)
        self.serial_dialog = dialog
        dialog.exec()

    def space_usage(self) -> None:
        """Čo zaberá miesto v priečinku aktívneho panela (aj na serveri)."""
        pane = self.active
        if pane.archive or not pane.path or (pane.remote and (pane.path[:8].lower() == "rsync://" or "::" in pane.path.split("/")[0])):
            self.warn(T("Veľkosti sa v archíve nepočítajú"), T("Otvorte v paneli priečinok na disku alebo na serveri."))
            return
        dialog = SpaceDialog(self, pane.path)
        self.space_dialog = dialog
        accepted = dialog.exec() == QDialog.DialogCode.Accepted
        if dialog.trashed:
            for each in (self.left, self.right):
                if each.plain:
                    each.reload()
        if accepted and dialog.target:
            pane.navigate(dialog.target[0], {dialog.target[1]})
            pane.table.setFocus()

    def find_duplicates(self) -> None:
        """Duplicity (rovnaký obsah) v priečinku aktívneho panela a jeho podpriečinkoch."""
        pane = self.active
        if pane.remote or pane.archive or not pane.path:
            self.warn(T("Duplicity sa hľadajú na tomto počítači"), T("Otvorte v paneli priečinok na disku."))
            return
        dialog = DuplicatesDialog(self, pane.path)
        self.duplicates_dialog = dialog
        accepted = dialog.exec() == QDialog.DialogCode.Accepted
        if dialog.trashed:
            for each in (self.left, self.right):
                if each.plain:
                    each.reload()
        if accepted and dialog.virtual:
            pane.show_virtual(dialog.virtual[0], dialog.folder, dialog.virtual[1])
            pane.table.setFocus()
        elif accepted and dialog.target:
            pane.navigate(dialog.target[0], {dialog.target[1]})
            pane.table.setFocus()

    def diff_files(self) -> None:
        """Dva súbory podľa obsahu: dva označené v aktívnom paneli, alebo súbor v aktívnom a v druhom paneli."""
        active, passive = self.active, self.passive
        if active.remote or active.archive or passive.archive:
            self.warn(T("Porovnať sa dajú súbory na tomto počítači"), T("Súbory zo servera alebo z archívu najprv skopírujte na disk."))
            return
        chosen = active.selected_entries()
        if not chosen:
            entry = active.current_entry()
            chosen = [entry] if entry and not entry.is_parent else []
        others = [] if passive.remote else (passive.selected_entries() or [e for e in [passive.current_entry()] if e])
        pair = FileDiff.pair(chosen, others, "" if passive.remote else passive.path)
        if pair is None:
            self.warn(T("Ktoré súbory porovnať?"),
                      T("Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli)."))
            return
        dialog = FileDiffDialog(self, *pair)
        self.diff_dialog = dialog
        dialog.exec()

    # AI

    def ask_ai(self) -> None:
        """Označené súbory do Claude, ChatGPT, Gemini či Copilot s otázkou (okno služby v prehliadači, súbory v schránke)."""
        pane = self.active
        if pane.remote or pane.archive:
            self.warn(T("AI funguje so súbormi na tomto počítači"), T("Súbory zo servera alebo z archívu najprv skopírujte na disk."))
            return
        files = [e.path for e in pane.selected_entries() if not e.is_dir]
        if not files:
            entry = pane.current_entry()
            files = [entry.path] if entry and not entry.is_parent and not entry.is_dir else []
        if not files:
            self.warn(T("Nie sú označené žiadne súbory"), T("Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (Nástroje → Otvoriť AI agenta v tomto priečinku)."))
            return
        dialog = AskAIDialog(self, files)
        self.ai_dialog = dialog
        dialog.exec()
        if dialog.wants_settings:
            self.open_settings("ai")
        elif dialog.wants_api_settings:
            self.open_settings("aiapi")

    def tidy_folder(self) -> None:
        """Roztriedenie súborov aktívneho priečinka do podpriečinkov podľa návrhu AI (len názvy, s náhľadom)."""
        pane = self.active
        if pane.remote or pane.archive or pane.is_virtual or not pane.path:
            self.warn(T("Roztriediť sa dá priečinok na tomto počítači"), T("Otvorte v paneli priečinok na disku."))
            return
        if not AIAPI.ready():
            self.warn(T("Najprv zapnite AI s kľúčom"), T("Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom."))
            self.open_settings("aiapi")
            return
        dialog = TidyDialog(self, pane.path, pane.show_hidden)
        dialog.changed.connect(lambda: [each.reload() for each in (self.left, self.right) if each.plain])
        self.tidy_dialog = dialog
        dialog.exec()

    def open_ai_agent(self) -> None:
        """Claude Code (alebo Gemini CLI, Codex, GitHub Copilot CLI) v termináli v priečinku aktívneho panela."""
        pane = self.active
        if pane.remote or pane.archive or not pane.path:
            self.warn(T("AI agent sa spúšťa v priečinku na tomto počítači"),
                      T("Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný."))
            return
        command = AI.agent_command(AI.agent(), pane.path)
        if ON_WINDOWS and Terminals.chosen() == "powershell":
            command = AI.agent_command_powershell(AI.agent())
        if ON_WINDOWS:
            os.environ.setdefault("NoDefaultCurrentDirectoryInExePath", "1")
        if Terminals.open(pane.path, command):
            return
        self.warn(T("Terminál sa nenašiel"))

    def apply_theme(self) -> None:
        for pane in (self.left, self.right):
            pane.apply_theme()

    def rebuild(self) -> None:
        """Po zmene jazyka: okno sa postaví nanovo. Kým beží prenos, zmena sa prejaví až pri ďalšom spustení."""
        if self.transfers.busy or self.transfers.queue or self.pending or self.transfers.shredding or ShredDialog.planning:
            self.warn(T("Jazyk sa zmení pri ďalšom spustení"), T("Práve beží prenos, okno sa preto teraz nepostaví nanovo."))
            return
        if self.remote_editor.sessions:
            # Nové okno by zahodilo súbory otvorené v editore a ich uloženie by sa už na server nenahralo.
            self.warn(T("Jazyk sa zmení pri ďalšom spustení"), T("V editore je otvorený súbor zo servera, okno sa preto teraz nepostaví nanovo."))
            return
        apply_language()
        self.rebuilding = True
        self.close()
        window = MainWindow()
        WINDOWS[:] = [window]
        window.apply_tray()
        window.show()
        window.active.table.setFocus()

    def toggle_preview(self) -> None:
        """Medzerník ako v správcovi súborov: ukáže alebo skryje náhľad označenej položky."""
        if self.preview_window and self.preview_window.isVisible():
            self.preview_window.close()
            return
        if self.active.current_entry() is None:
            return
        if self.preview_window is None:
            self.preview_window = PreviewWindow(self)
        chosen = [e for e in self.active.selected_entries() if not e.is_parent]
        if len(chosen) > 1:
            self.preview_window.show_selection(self.active, chosen)
        else:
            self.preview_window.entries = []
            self.preview_window.show_entry(self.active, self.active.current_entry())
        self.preview_window.show()
        self.preview_window.raise_()
        self.preview_window.activateWindow()

    def refresh_preview(self) -> None:
        # Pri listovaní medzi viacerými označenými položkami sa náhľad nemení podľa kurzora.
        if self.preview_window and self.preview_window.isVisible() and len(self.preview_window.entries) < 2:
            self.preview_window.show_entry(self.active, self.active.current_entry())

    # Aktualizácie

    def check_updates(self, manual: bool = True) -> None:
        """Z menu sa výsledok ukáže vždy; pri štarte najviac raz za deň a len pri novšej verzii."""
        if IN_FLATPAK:
            # Flathub môže byť za GitHubom o pár dní pozadu: ponuka novej verzie by viedla mimo balíka.
            if manual:
                box = QMessageBox(QMessageBox.Icon.Information, "Rsync Commander", T("Aktualizácie inštaluje Flathub"), parent=self)
                box.setInformativeText(T("Máte verziu %s. Rsync Commander z Flathubu aktualizuje Discover alebo Softvér, prípadne príkaz flatpak update.") % VERSION)
                box.exec()
            return
        if not manual:
            if not Prefs.flag("checkForUpdates"):
                return
            try:
                last = float(self.settings.value("lastUpdateCheck", 0) or 0)
            except (TypeError, ValueError):
                last = 0.0
            if time.time() - last < 24 * 3600:
                return
        threading.Thread(target=lambda: self.updateChecked.emit(UpdateCheck.fetch(), manual), daemon=True).start()

    def _update_checked(self, version, manual: bool) -> None:
        if version is None:
            if manual:
                box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander", T("Aktualizácie sa nepodarilo skontrolovať"), parent=self)
                box.setInformativeText(T("GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní."))
                box.addButton(QMessageBox.StandardButton.Ok)
                page = box.addButton(T("Otvoriť stránku vydaní"), QMessageBox.ButtonRole.ActionRole)
                box.exec()
                if box.clickedButton() is page:
                    open_external(UpdateCheck.PAGE)
            return
        self.settings.setValue("lastUpdateCheck", time.time())
        newer = UpdateCheck.is_newer(version, VERSION)
        if not newer:
            if manual:
                QMessageBox.information(self, T("Máte najnovšiu verziu"), T("Rsync Commander %s je aktuálny.") % VERSION)
            return
        if not manual and self.settings.value("skippedUpdateVersion") == version:
            return
        box = QMessageBox(QMessageBox.Icon.Information, "Rsync Commander", T("Je dostupná verzia %s") % version, parent=self)
        install = None
        if SelfUpdate.available():
            box.setInformativeText(T("Máte verziu %s. Aktualizovať teraz stiahne inštalátor z GitHubu, overí jeho podpis, "
                                     "nainštaluje ho a Rsync Commander znova spustí.") % VERSION)
            install = box.addButton(T("Aktualizovať teraz"), QMessageBox.ButtonRole.AcceptRole)
            page = box.addButton(T("Otvoriť stránku vydania"), QMessageBox.ButtonRole.ActionRole)
        elif AptUpdate.available():
            box.setInformativeText(T("Máte verziu %s. Aktualizovať teraz ju nainštaluje cez apt z repozitára Rsync Commandera "
                                     "(systém si vypýta heslo správcu) a appku znova spustí. Ostatné balíky sa nemenia.") % VERSION)
            install = box.addButton(T("Aktualizovať teraz"), QMessageBox.ButtonRole.AcceptRole)
            page = box.addButton(T("Otvoriť stránku vydania"), QMessageBox.ButtonRole.ActionRole)
        else:
            box.setInformativeText(T("Máte verziu %s. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači.") % VERSION)
            page = box.addButton(T("Otvoriť stránku vydania"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Neskôr"), QMessageBox.ButtonRole.RejectRole)
        skip = None if manual else box.addButton(T("Preskočiť túto verziu"), QMessageBox.ButtonRole.DestructiveRole)
        if install is not None:
            box.setDefaultButton(install)
        box.exec()
        if install is not None and box.clickedButton() is install:
            self.install_update(version)
        elif box.clickedButton() is page:
            open_external(UpdateCheck.PAGE)
        elif skip is not None and box.clickedButton() is skip:
            self.settings.setValue("skippedUpdateVersion", version)

    # Aktualizácia jedným klikom (Windows)

    def install_update(self, version: str) -> None:
        if self.transfers.busy or self.transfers.queue or self.pending:
            self.warn(T("Najprv nechajte dobehnúť prenosy"), T("Počas aktualizácie sa appka zavrie a prenosy by sa prerušili."))
            return
        if not ON_WINDOWS:
            self.apt_update(version)
            return
        self.update_cancelled = False
        dialog = QProgressDialog(T("Sťahujem Rsync Commander %s…") % version, T("Zrušiť"), 0, 100, self)
        dialog.setWindowTitle(T("Aktualizácia"))
        dialog.setWindowModality(Qt.WindowModality.WindowModal)
        dialog.setMinimumDuration(0)
        dialog.setAutoClose(False)
        dialog.setAutoReset(False)
        dialog.canceled.connect(lambda: setattr(self, "update_cancelled", True))
        dialog.setValue(0)
        self.update_dialog = dialog

        def work() -> None:
            try:
                result = SelfUpdate.prepare(lambda done, total: self.updateProgress.emit(done, total),
                                            lambda: self.update_cancelled)
            except UpdateFailed as error:
                result = str(error)
            except Exception as error:  # noqa: BLE001 – nečakaná chyba nesmie zhodiť okno
                result = T("Aktualizácia zlyhala: %s") % error
            self.updateReady.emit(result)
        threading.Thread(target=work, daemon=True, name="update").start()

    def _update_progress(self, done: int, total: int) -> None:
        if self.update_dialog is not None and total > 0:
            self.update_dialog.setValue(min(99, int(done * 100 / total)))

    def _update_ready(self, result) -> None:
        dialog, self.update_dialog = self.update_dialog, None
        cancelled = self.update_cancelled  # zatvorenie okna s priebehom by sa inak počítalo ako zrušenie
        if dialog is not None:
            dialog.close()
        if isinstance(result, str):
            if not cancelled:
                self.warn(T("Aktualizácia sa nepodarila"), result)
            return
        _version, setup = result
        try:
            SelfUpdate.launch(setup)
        except OSError as error:
            self.warn(T("Aktualizácia sa nepodarila"), str(error))
            return
        # Inštalátor appku aj tak zavrie; takto sa zavrie hneď a po inštalácii sa spustí nová verzia.
        # Cez quit_app: s ikonou v oznamovacej oblasti by sa okno inak len skrylo a appka by bežala ďalej.
        self.quit_app()

    # Aktualizácia cez apt (Linux z repozitára)

    def apt_update(self, version: str) -> None:
        dialog = QProgressDialog(T("Aktualizujem Rsync Commander na verziu %s cez apt…") % version, "", 0, 0, self)
        dialog.setWindowTitle(T("Aktualizácia"))
        dialog.setCancelButton(None)  # apt sa uprostred prerušiť nedá
        dialog.setWindowModality(Qt.WindowModality.WindowModal)
        dialog.setMinimumDuration(0)
        dialog.setAutoClose(False)
        dialog.setAutoReset(False)
        dialog.show()
        process = QProcess(self)
        process.setProcessChannelMode(QProcess.ProcessChannelMode.MergedChannels)
        self.apt_process = process

        def finished(code, _status) -> None:
            output = bytes(process.readAll()).decode("utf-8", "replace").strip()
            process.deleteLater()
            self.apt_process = None
            dialog.close()
            self.apt_finished(code, output)
        process.finished.connect(finished)
        process.errorOccurred.connect(lambda error: error == QProcess.ProcessError.FailedToStart and finished(127, ""))
        command = AptUpdate.command()
        process.start(command[0], command[1:])

    def apt_finished(self, code: int, output: str) -> None:
        if code in (126, 127):  # okno na heslo zavreté alebo pkexec chýba
            return
        if code != 0:
            self.warn(T("Aktualizácia sa nepodarila"),
                      T("Skúste to v Termináli:\n\n%s") % AptUpdate.MANUAL + ("\n\n" + output[-800:] if output else ""))
            return
        installed = AptUpdate.installed_version()
        if installed is None or not UpdateCheck.is_newer(installed, VERSION):
            QMessageBox.information(self, T("Nová verzia ešte nie je v repozitári"),
                                    T("apt zatiaľ nenašiel novšiu verziu než %s. Repozitár sa obnovuje spolu s vydaním, "
                                      "skúste to o chvíľu znova.") % VERSION)
            return
        box = QMessageBox(QMessageBox.Icon.Information, "Rsync Commander",
                          T("Rsync Commander %s je nainštalovaný") % installed, parent=self)
        box.setInformativeText(T("Nová verzia sa použije po opätovnom spustení."))
        again = box.addButton(T("Spustiť znova"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Neskôr"), QMessageBox.ButtonRole.RejectRole)
        box.setDefaultButton(again)
        box.exec()
        if box.clickedButton() is again:
            AptUpdate.relaunch(self)

    # Import z FileZilly

    def import_filezilla(self, path: Path | None = None) -> None:
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Importovať miesta z FileZilly?"), parent=self)
        box.setInformativeText(T("Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení."))
        passwords = QCheckBox(T("Importovať aj uložené heslá do peňaženky systému"))
        passwords.setChecked(Secrets.available())
        passwords.setEnabled(Secrets.available())
        box.setCheckBox(passwords)
        go = box.addButton(T("Importovať"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Zrušiť"), QMessageBox.ButtonRole.RejectRole)
        box.exec()
        if box.clickedButton() is not go:
            return
        outcome = FileZilla.run(passwords.isChecked(), path)
        lines = []
        if outcome["imported"]:
            lines.append(T("Pridané do obľúbených (%d): ") % len(outcome["imported"]) + ", ".join(outcome["imported"]))
        if outcome["updated"]:
            lines.append(T("Už v obľúbených, nastavenia aktualizované (%d): ") % len(outcome["updated"]) + ", ".join(outcome["updated"]))
        if outcome["passwords"]:
            lines.append(T("Heslá uložené do peňaženky: %d") % outcome["passwords"])
        if outcome["skipped"]:
            lines.append(T("Preskočené (%d): ") % len(outcome["skipped"]) + "; ".join(f"{a} – {b}" for a, b in outcome["skipped"]))
        lines += outcome["warnings"]
        self.filezilla_report = "\n\n".join(lines) or T("Vo FileZille sa nenašli žiadne miesta.")
        QMessageBox.information(self, T("Import z FileZilly dokončený"), self.filezilla_report)

    # Disky zo siete (SMB, AFP, NFS)

    @staticmethod
    def gvfs_folder() -> Path:
        if ON_WINDOWS:
            return Path(tempfile.gettempdir()) / "rsc-no-gvfs"   # Windows gvfs nemá; sieťové disky sú písmená alebo \\\\server
        return Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}") / "gvfs"

    def mount_share_windows(self, scheme: str, host: str, user: str, folder: str) -> None:
        """Windows: zdieľaný priečinok SMB sa otvára rovno ako \\\\server\\priečinok; prihlásenie rieši Windows
        vlastným oknom (heslo si môže zapamätať v Správcovi poverení). AFP a NFS Windows sám nepripája."""
        if not valid_mount_args((scheme, host, user, None, folder)):
            self.warn(T("Disk sa nepodarilo pripojiť"), T("Neplatná adresa servera."))
            return
        if scheme != "smb":
            self.warn(T("Windows tento typ disku nepripája"),
                      T("Na Windowse sa dajú pripojiť zdieľané priečinky SMB (Windows, NAS). Pre AFP alebo NFS použite SSH."))
            return
        parts = [p for p in folder.replace("\\", "/").split("/") if p]
        if not parts:
            self.warn(T("Chýba zdieľaný priečinok"), T("Zadajte názov zdieľaného priečinka na serveri, napr. data."))
            return
        share = "\\\\" + host + "\\" + parts[0]
        target = share + "".join("\\" + p for p in parts[1:])
        pane = self.active
        self.status(T("Pripájam disk %s…") % share)

        def connect() -> int:
            import ctypes
            from ctypes import wintypes

            class NETRESOURCE(ctypes.Structure):
                _fields_ = [("dwScope", wintypes.DWORD), ("dwType", wintypes.DWORD), ("dwDisplayType", wintypes.DWORD),
                            ("dwUsage", wintypes.DWORD), ("lpLocalName", wintypes.LPWSTR), ("lpRemoteName", wintypes.LPWSTR),
                            ("lpComment", wintypes.LPWSTR), ("lpProvider", wintypes.LPWSTR)]

            resource = NETRESOURCE()
            resource.dwType = 1          # RESOURCETYPE_DISK
            resource.lpRemoteName = share
            # CONNECT_INTERACTIVE: keď treba meno alebo heslo, Windows sa opýta vlastným oknom.
            return ctypes.WinDLL("mpr").WNetAddConnection2W(ctypes.byref(resource), None, user or None, 0x8)

        try:
            # Či už pripojenie je, sa zisťuje len podľa pripojení Windows (na server sa nesiaha).
            before = windows_connection(share)
            # Keď Windows pripojenia nevie vypísať (None), disk sa nezaberie: nevieme, či ho nepripojil niekto iný.
            made = before == ""
            code = connect() if before is None or made else 0
        except (OSError, AttributeError) as error:
            self.warn(T("Disk sa nepodarilo pripojiť"), str(error))
            return
        self.status("")
        if code != 0 and not windows_connection(share):
            if code != 1223:             # ERROR_CANCELLED: používateľ okno s heslom zavrel
                import ctypes
                self.warn(T("Disk sa nepodarilo pripojiť"), ctypes.FormatError(code))
            return
        if made and code == 0 and NETWORK_MOUNTS is not None:
            # Pripojenie urobila appka: pri uspaní a zmene siete ho zruší (iné pripojenia nechá tak).
            NETWORK_MOUNTS.remember(share, f"{host}/{parts[0]}", ("smb", host, user, None, folder))
        pane.navigate(target if os.path.isdir(target) else share)

    def mount_share(self, scheme: str, host: str, user: str, port: int | None, folder: str) -> None:
        """Pripojí disk zo siete cez gio (gvfs) a otvorí ho v aktívnom paneli; potom je aj v ponuke Disky."""
        if ON_WINDOWS:
            self.mount_share_windows(scheme, host, user, folder)
            return
        if not valid_mount_args((scheme, host, user, port, folder)):
            self.warn(T("Disk sa nepodarilo pripojiť"), T("Neplatná adresa servera."))
            return
        url = f"{scheme}://{(user + '@') if user else ''}{host}{f':{port}' if port else ''}/{folder.lstrip('/')}"
        if not shutil.which("gio"):
            open_external(url)
            self.status(T("Správca súborov pripája disk."))
            return
        pane = self.active
        before = set(os.listdir(self.gvfs_folder())) if self.gvfs_folder().is_dir() else set()
        process = QProcess(self)
        env = QProcessEnvironment.systemEnvironment()
        env.insert("LC_ALL", "C")
        process.setProcessEnvironment(env)
        process.setProcessChannelMode(QProcess.ProcessChannelMode.MergedChannels)
        state = {"output": "", "pending": "", "cancelled": False}
        self.status(T("Pripájam disk %s…") % url)
        self.pending += 1

        def read() -> None:
            text = bytes(process.readAllStandardOutput()).decode("utf-8", "replace")
            state["output"] += text
            state["pending"] += text
            # gio sa pýta po riadkoch: „User [meno]: “, „Domain [WORKGROUP]: “, „Password: “.
            question = state["pending"].rsplit("\n", 1)[-1].strip()
            if not question.endswith(":"):
                return
            state["pending"] = ""
            if question.startswith("User"):
                process.write((user + "\n").encode())
            elif question.startswith("Password"):
                password, ok = QInputDialog.getText(self, "Rsync Commander", T("Heslo pre %s") % f"{user + '@' if user else ''}{host}",
                                                    QLineEdit.EchoMode.Password)
                if not ok:
                    state["cancelled"] = True
                    process.kill()
                    return
                process.write((password + "\n").encode())
            else:
                # Doména a ostatné otázky: ponúknutá hodnota.
                process.write(b"\n")

        def finished(code: int, _status) -> None:
            self.pending -= 1
            read()
            process.deleteLater()
            mounted = code == 0 or "already mounted" in state["output"]
            if state["cancelled"]:
                self.status("")
                return
            if not mounted:
                self.status("")
                # Bez otázok, ktoré gio vypísalo (meno, doména, heslo).
                answer = re.sub(r"(User|Domain|Password)( \[[^\]]*\])?: ", "", state["output"])
                lines = [line for line in answer.splitlines() if line.strip()]
                self.warn(T("Disk sa nepodarilo pripojiť"), "\n".join(lines[-3:]) or f"gio {code}")
                return
            now = sorted(os.listdir(self.gvfs_folder())) if self.gvfs_folder().is_dir() else []
            new = [n for n in now if n not in before]
            fresh = new or [n for n in now if f"={host}" in n or host in n]
            claimed = claim_after_mount(state["output"], new, host, folder.strip("/").split("/")[0])
            if claimed and NETWORK_MOUNTS is not None:
                # Len disk, ktorý pripojila táto appka: nový, z toho istého servera (a zdieľania), práve jeden.
                NETWORK_MOUNTS.remember(str(self.gvfs_folder() / claimed), f"{host}/{folder.strip('/').split('/')[0]}",
                                        (scheme, host, user, port, folder))
            if fresh:
                pane.navigate(str(self.gvfs_folder() / fresh[0]))
                pane.table.setFocus()
                self.status(T("Disk je pripojený – nájdete ho aj v ponuke Disky."))
            else:
                open_external(url)
                self.status(T("Disk je pripojený. Správca súborov ho otvorí; v paneloch chýba gvfs-fuse."))
        process.readyReadStandardOutput.connect(read)
        process.finished.connect(finished)
        process.start("gio", ["mount", url])

    def close_tab_or_window(self) -> None:
        """Ctrl+W zavrie kartu panela; ak má panel len jednu kartu, zavrie okno."""
        if not self.active.close_tab():
            self.close()

    # Náhľad príkazu rsync pod voľbami

    def schedule_preview(self) -> None:
        if hasattr(self, "preview_timer"):
            self.preview_timer.start()

    def update_preview(self) -> None:
        if self.preview_process:
            process, self.preview_process = self.preview_process, None
            process.kill()
        source, target = self.active, self.passive
        sources = [e.path for e in source.selected_entries()]
        hint = T("Označte položky v aktívnom paneli – prenesú sa do priečinka v druhom paneli.")
        if not sources or not target.path or not ENGINE or source.archive or target.archive or (source.remote and target.remote):
            self.options.preview.setText(hint)
            return
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())

        def finished(*_args) -> None:
            if process is not self.preview_process:
                return
            self.preview_process = None
            text = bytes(process.readAllStandardOutput()).decode("utf-8", "replace").strip()
            self.options.preview.setText(text.split("\n")[-1] if text else hint)
            self.options.preview.setCursorPosition(0)
        process.finished.connect(finished)
        process.finished.connect(process.deleteLater)
        self.preview_process = process
        process.start(ENGINE, [*ENGINE_LANGUAGE, "--headless", "copy", target.path, *sources, "--print-command",
                               *[f for f in self.options.flags() if f != "--dry-run"]])

    # Stav okna

    def closed_bottom(self) -> int:
        """Výška spodku bez výpisu rsyncu (voľby a riadok so stavom)."""
        self.bottom.layout().activate()
        return self.bottom.minimumSizeHint().height()

    def fit_bottom(self, open_log: bool) -> None:
        total = sum(self.splitter.sizes())
        height = max(self.log_height, self.closed_bottom()) if open_log else self.closed_bottom()
        if total > height:
            self.splitter.setSizes([total - height, height])

    def log_toggled(self, on: bool) -> None:
        if not on:
            current = self.splitter.sizes()[1]
            if current > self.closed_bottom() + 80:  # malú výšku si nepamätať, výpis by sa potom otvoril nepoužiteľný
                self.log_height = current
        # Až po prepočítaní rozloženia: splitter dovtedy drží starú najmenšiu výšku spodku (aj s výpisom).
        QTimer.singleShot(0, lambda: self.fit_bottom(on))

    def splitter_moved(self) -> None:
        """Ako na macOS: ťahanie čiary nahor výpis otvorí, stiahnutie úplne nadol ho zavrie."""
        current, closed = self.splitter.sizes()[1], self.closed_bottom()
        toggle = self.transfers.log_toggle
        if not toggle.isChecked() and current > closed + 40:
            self.log_height = current
            toggle.setChecked(True)
        elif toggle.isChecked() and current <= self.bottom.minimumSizeHint().height() + 2:
            toggle.setChecked(False)

    def restore_state(self) -> None:
        geometry = self.settings.value("geometry")
        if geometry is not None:
            self.restoreGeometry(geometry)
        else:
            self.resize(1200, 760)
        splitter = self.settings.value("splitter")
        if splitter is not None:
            self.splitter.restoreState(splitter)
        else:
            self.splitter.setSizes([680, 40])
        show_log = self.settings.value("showLog", False, type=bool)
        self.log_height = self.settings.value("logHeight", 240, type=int)
        self.transfers.log_toggle.setChecked(show_log)
        self.transfers.log.setVisible(show_log)
        # Zapojí sa až po obnovení, inak by prvé nastavenie prepočítalo výšky ešte pred rozložením okna.
        self.transfers.log_toggle.toggled.connect(self.log_toggled)
        self.splitter.splitterMoved.connect(lambda *_: self.splitter_moved())
        if not show_log:
            QTimer.singleShot(0, lambda: self.fit_bottom(False))
        hidden = self.settings.value("hidden", False, type=bool)
        self.hidden_box.setChecked(hidden)
        # Obe cesty sa prečítajú vopred: navigácia prvého panela hneď ukladá stav oboch.
        def usable(path: str) -> bool:
            # Server pri štarte neotvárame – hneď by sa pýtal na heslo.
            return bool(path) and not is_remote(path) and os.path.exists(archive_root(path) or path)

        saved = {}
        for pane in (self.left, self.right):
            try:
                tabs = json.loads(self.settings.value(pane.name + "Tabs", "[]", type=str))
            except json.JSONDecodeError:
                tabs = []
            tabs = [t for t in tabs if isinstance(t, str) and usable(t)]
            saved[pane.name] = (self.settings.value(pane.name + "Path", "", type=str), tabs)
        for pane in (self.left, self.right):
            pane.show_hidden = hidden
            path, tabs = saved[pane.name]
            start = path if usable(path) else str(Path.home())
            if len(tabs) > 1:
                pane.restore_tabs(tabs, tabs.index(start) if start in tabs else 0)
            else:
                pane.navigate(start, remember=False)
        self.set_active(self.left)

    def save_state(self) -> None:
        for pane in (self.left, self.right):
            self.settings.setValue(pane.name + "Path", pane.path)
            self.settings.setValue(pane.name + "Tabs", json.dumps([t["path"] for t in pane.tabs]))

    def closeEvent(self, event) -> None:  # noqa: N802
        if self.tray is not None and not self.quitting and not self.rebuilding:
            # S ikonou v paneli úloh sa okno len skryje; prenosy bežia ďalej a appku ukončí „Ukončiť“.
            self.save_state()
            self.settings.setValue("geometry", self.saveGeometry())
            event.ignore()
            self.hide()
            return
        if self.transfers.shredding and not self.rebuilding:
            box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander", T("Prepisovanie ešte beží"), parent=self)
            box.setInformativeText(T("Ak appku ukončíte teraz, súbor, ktorý sa práve prepisuje, ostane poškodený a ostatné položky sa nezmažú."))
            wait = box.addButton(T("Počkať"), QMessageBox.ButtonRole.RejectRole)
            box.addButton(T("Zrušiť a ukončiť"), QMessageBox.ButtonRole.DestructiveRole)
            box.setDefaultButton(wait)
            box.setEscapeButton(wait)
            box.exec()
            if box.clickedButton() is wait:
                self.quitting = False
                event.ignore()
                return
            deadline = time.monotonic() + 2.0
            for task in self.transfers.shred_tasks:
                task.cancel()
            for task in self.transfers.shred_tasks:
                if task.thread is not None and task.thread.is_alive():
                    task.thread.join(max(0.0, deadline - time.monotonic()))
        pending = SCHEDULER.pending if SCHEDULER is not None and SCHEDULER.window_ is self else []
        if pending and not self.transfers.busy:
            first = pending[0]
            box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander",
                              T("Je naplánovaný prenos") if len(pending) == 1 else T("Naplánované prenosy (%d)") % len(pending), parent=self)
            box.setInformativeText(T("Kým je appka vypnutá, naplánované prenosy sa nespustia. Najbližší: „%s“ %s. Po ďalšom spustení sa appka na zmeškané opýta.")
                                   % (first.get("name", ""), describe_when(datetime.datetime.fromtimestamp(first["nextRun"]))))
            leave = box.addButton(T("Ukončiť"), QMessageBox.ButtonRole.AcceptRole)
            box.addButton(T("Nechať bežať"), QMessageBox.ButtonRole.RejectRole)
            box.exec()
            if box.clickedButton() is not leave:
                event.ignore()
                return
        if self.tray is not None:
            self.tray.icon.hide()
        if SCHEDULER is not None and SCHEDULER.window_ is self:
            SCHEDULER.guard.hold(False)
        if self.transfers.busy:
            answer = QMessageBox.question(self, T("Prenos beží"), T("Naozaj skončiť? Prenos sa zruší."))
            if answer != QMessageBox.StandardButton.Yes:
                event.ignore()
                return
            self.transfers.cancel_all()
        self.settings.setValue("geometry", self.saveGeometry())
        self.settings.setValue("splitter", self.splitter.saveState())
        self.settings.setValue("logHeight", int(self.log_height))
        self.settings.setValue("showLog", self.transfers.log_toggle.isChecked())
        self.save_state()
        if self.transfers_window:
            self.transfers_window.close()
        if self.preview_window:
            self.preview_window.close()
        # Rozbehnuté načítania a počítania už nemá kto prijať.
        self.preview_timer.stop()
        if self.preview_process:
            process, self.preview_process = self.preview_process, None
            process.kill()
        self.remote_editor.timer.stop()
        for pane in (self.left, self.right):
            pane.size_run += 1
            if pane.process:
                process, pane.process = pane.process, None
                process.kill()
        event.accept()

    # Panely

    @property
    def passive(self) -> Pane:
        return self.right if self.active is self.left else self.left

    def set_active(self, pane: Pane) -> None:
        if pane is not self.active:
            self.schedule_preview()
        self.active = pane
        self.left.set_active(pane is self.left)
        self.right.set_active(pane is self.right)

    def set_hidden(self, on: bool) -> None:
        self.settings.setValue("hidden", on)
        if hasattr(self, "hidden_action"):
            self.hidden_action.setChecked(on)
        for pane in (self.left, self.right):
            pane.show_hidden = on
            pane.reload()

    def refresh(self) -> None:
        self.left.reload()
        self.right.reload()

    def swap_panes(self) -> None:
        left, right = self.left.path, self.right.path
        self.left.navigate(right)
        self.right.navigate(left)

    def same_path(self) -> None:
        self.passive.navigate(self.active.path)

    def status(self, text: str) -> None:
        self.transfers.label.setText(text or self.transfers.idle_text)

    def nativeEvent(self, kind, message):
        # Windows: WM_POWERBROADCAST s PBT_APMSUSPEND – počítač zaspáva, sieťové disky appky sa odpoja.
        if ON_WINDOWS and NETWORK_MOUNTS is not None:
            try:
                if bytes(kind) == b"windows_generic_MSG":
                    import ctypes.wintypes
                    msg = ctypes.wintypes.MSG.from_address(int(message))
                    if msg.message == 0x218 and msg.wParam == 4:
                        NETWORK_MOUNTS.release("sleep")
            except (ValueError, TypeError, OSError):
                pass
        return super().nativeEvent(kind, message)

    def _pane_moved(self, pane: Pane) -> None:
        """Panel odišiel zo sieťového disku: pri zapnutej voľbe sa ponúkne jeho vysunutie, ak ho nič iné nepoužíva."""
        old, self.pane_paths[pane.name] = self.pane_paths.get(pane.name), pane.path
        if not old or old == pane.path or not Prefs.flag(OFFER_EJECT_KEY) or NETWORK_MOUNTS is None or NETWORK_MOUNTS.quiet:
            return
        root = network_root(old)
        if not root or path_under(pane.path, root) or NETWORK_MOUNTS.used_by_pane(root, skip=pane) \
                or NETWORK_MOUNTS.used_by_transfer(root):
            return
        # Až po dokončení navigácie: otázka uprostred navigate by ju prerušila.
        QTimer.singleShot(0, lambda: self.offer_eject(root))

    def offer_eject(self, root: str) -> None:
        if NETWORK_MOUNTS is None or NETWORK_MOUNTS.used_by_pane(root) or NETWORK_MOUNTS.used_by_transfer(root) \
                or not network_root_mounted(root):
            return
        title = network_title(root)
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Vysunúť sieťový disk „%s“?") % plain(title), parent=self)
        box.setTextFormat(Qt.TextFormat.PlainText)
        box.setInformativeText(T("Žiadny panel ani prenos ho už nepoužíva. Kým je pripojený, systém sa k serveru môže sám znova prihlásiť, aj na inej sieti."))
        eject = box.addButton(T("Vysunúť"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Nechať pripojený"), QMessageBox.ButtonRole.RejectRole)
        never = QCheckBox(T("Nepýtať sa"))
        box.setCheckBox(never)
        box.exec()
        if never.isChecked():
            Prefs.set(OFFER_EJECT_KEY, False)
        if box.clickedButton() is not eject:
            return
        # Kým otázka visela, mohol disk niekto použiť (panel, prenos) alebo zmiznúť.
        if NETWORK_MOUNTS.used_by_pane(root) or NETWORK_MOUNTS.used_by_transfer(root) or not network_root_mounted(root):
            return
        failure = NETWORK_MOUNTS.unmount(root)
        if failure:
            self.warn(T("Disk sa nepodarilo vysunúť"), failure)
        else:
            self.status(T("Vysunuté: %s") % plain(title))

    def _connecting(self, pane: Pane, done: bool = False) -> None:
        """Kým sa server ozve, je to vidieť v stavovom riadku (ssh môže čakať aj 15 sekúnd)."""
        if self.transfers.busy:
            return
        if pane.remote and not done:
            self.connecting_text = T("Pripájam sa k %s…") % split_remote(pane.path)[0]
            self.status(self.connecting_text)
        elif self.transfers.label.text() == getattr(self, "connecting_text", None):
            self.status("")

    def open_help(self) -> None:
        open_external("https://github.com/Lacike007/rsync-commander/blob/main/docs/HOWTO"
                                      + (".sk" if LANG_CODE in ("sk", "cs") else "") + ".md")

    def server_problem(self, pane: "Pane", path: str, message: str) -> None:
        """Server sa neozval alebo výpis zlyhal: okno s dôvodom po ľudsky a „Skúsiť znova“."""
        host = split_remote(path)[0]
        hint = connection_hint(message)
        box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander",
                          T("Nepodarilo sa pripojiť k serveru %s") % host if hint else T("Priečinok na serveri %s sa nedá načítať") % host,
                          parent=self)
        box.setInformativeText((hint + "\n\n" if hint else "") + message)
        retry = box.addButton(T("Skúsiť znova"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(T("Zavrieť"), QMessageBox.ButtonRole.RejectRole)
        explain = box.addButton(T("Vysvetliť cez AI"), QMessageBox.ButtonRole.HelpRole) if AIAPI.ready() else None
        box.setDefaultButton(retry)
        box.exec()
        if box.clickedButton() is retry:
            pane.navigate(path)
        elif explain is not None and box.clickedButton() is explain:
            AIAnswerDialog.explain(self, box.text(), message)

    def send_to_server(self, sources: list[str], server: str) -> None:
        """Odoslať na server z obľúbených: najprv overí spojenie a cieľ (prihlási sa ako pri otvorení v paneli),
        pri chybe okno s dôvodom a „Skúsiť znova“, inak kopírovanie do priečinka obľúbenej (bez cesty domov)."""
        host = split_remote(server)[0]
        self.status(T("Pripájam sa k %s…") % host)
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())

        def done(*_) -> None:
            self.status("")
            raw = bytes(process.readAllStandardOutput()).decode("utf-8", "replace").strip()
            try:
                answer = json.loads(raw.split("\n")[-1]) if raw else {"error": bytes(process.readAllStandardError()).decode() or "?"}
            except (json.JSONDecodeError, IndexError):
                answer = {"error": raw[:300] or "?"}
            process.deleteLater()
            if answer.get("noRsync"):
                HOSTS_WITHOUT_RSYNC.add(host)
            message = answer.get("error")
            if not message:
                self.transfer("copy", sources=sources, destination=server)
                return
            hint = connection_hint(message)
            box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander",
                              T("Nepodarilo sa pripojiť k serveru %s") % host if hint else T("Priečinok na serveri %s sa nedá načítať") % host,
                              parent=self)
            box.setInformativeText((hint + "\n\n" if hint else "") + message)
            retry = box.addButton(T("Skúsiť znova"), QMessageBox.ButtonRole.AcceptRole)
            box.addButton(T("Zavrieť"), QMessageBox.ButtonRole.RejectRole)
            box.setDefaultButton(retry)
            box.exec()
            if box.clickedButton() is retry:
                self.send_to_server(sources, server)
        process.finished.connect(done)
        process.start(ENGINE, ENGINE_LANGUAGE + ["--list-json", server])

    def warn(self, title: str, text: str = "") -> None:
        QMessageBox.warning(self, title, text)

    # Príkazy

    def run_command(self, name: str, pane: Pane | None = None) -> None:
        if pane is not None:
            self.set_active(pane)
        if name == "switch":
            self.passive.table.setFocus()
            return
        handlers = {"copy": lambda: self.transfer("copy"), "move": lambda: self.transfer("move"),
                    "mirror": lambda: self.transfer("mirror"), "verify": lambda: self.transfer("verify"),
                    "mkdir": self.new_folder, "delete": self.delete, "rename": self.rename, "edit": self.edit,
                    "connect": self.connect_dialog, "compare": self.compare_folders, "preview": self.toggle_preview,
                    "checksums": self.checksums, "diff_files": self.diff_files, "attributes": self.change_attributes, "ask_ai": self.ask_ai, "space_usage": self.space_usage, "ai_agent": self.open_ai_agent,
                    "ai_settings": lambda: self.open_settings("ai")}
        handlers[name]()

    def transfer(self, mode: str, sources: list[str] | None = None, destination: str | None = None,
                 contents: bool = False, option_flags: list[str] | None = None) -> None:
        """Prenos z aktívneho panela do druhého; pri ťahaní myšou a uložených úlohách prídu zdroje aj cieľ hotové.
        `contents`: prenáša sa obsah priečinka, nie priečinok sám; `option_flags`: voľby uložené s úlohou."""
        flags: list[str] = ["--contents"] if contents else []
        if sources is None:
            source_pane, target = self.active, self.passive
            if target.is_virtual:
                self.warn(T("Do zoznamu výsledkov sa kopírovať nedá"), T("V druhom paneli otvorte priečinok, kam sa má kopírovať."))
                return
            if source_pane.is_virtual and mode in ("mirror", "verify") and not source_pane.selected_entries():
                self.warn(T("Nie je nič označené"), T("Označte položky, ktoré chcete preniesť."))
                return
            destination = target.path
            selected = [e.path for e in source_pane.selected_entries()]
            if not selected:
                entry = source_pane.current_entry()
                if entry and not entry.is_parent and mode in ("copy", "move"):
                    selected = [entry.path]
            if mode in ("mirror", "verify") and not selected:
                sources, flags = [source_pane.path], ["--contents"]
            elif not selected:
                self.warn(T("Nie je nič označené"), T("Označte položky, ktoré chcete preniesť."))
                return
            else:
                sources = selected
        clash = same_names(sources)
        if clash:
            self.warn(T("Viac položiek má rovnaký názov"),
                      T("„%s“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.") % clash)
            return
        source_remote = is_remote(sources[0])
        source_archive = None if source_remote else archive_root(sources[0])
        target_remote = is_remote(destination)
        target_archive = None if target_remote else archive_root(destination)
        if target_archive or (source_archive and mode != "copy"):
            self.warn(T("Archív je len na čítanie"), T("Z archívu sa dá len kopírovať von."))
            return
        if source_remote and target_remote and not all(is_remote(s) for s in sources):
            self.warn(T("Medzi dvoma servermi sa prenášať nedá"), T("rsync vie prenášať len medzi týmto počítačom a serverom."))
            return
        if not source_remote and not target_remote:
            if "--contents" in flags and os.path.realpath(destination) == os.path.realpath(sources[0]):
                self.warn(T("Zdroj a cieľ sú rovnaké"))
                return
            # Porovnáva sa v tvare systému (na Windowse „\\“ a bez ohľadu na veľkosť písmen).
            def canon(path: str) -> str:
                return os.path.normcase(os.path.normpath(path))
            target_here = canon(destination)
            if any(canon(os.path.dirname(os.path.normpath(s))) == target_here for s in sources) and "--contents" not in flags:
                self.warn(T("Zdroj a cieľ sú rovnaké"))
                return
            if any(target_here == canon(s) or target_here.startswith(canon(s).rstrip(os.sep) + os.sep) for s in sources):
                self.warn(T("Cieľ je vnútri zdroja"))
                return
        flags += self.options.flags() if option_flags is None else option_flags
        # Pri zapnutej skúške nanečisto sa nič nemaže ani nepresúva, preto sa nepotvrdzuje (ako na macOS).
        dry = "--dry-run" in flags
        if mode == "move" and not dry:
            answer = QMessageBox.question(self, T("Presunúť → F6").split(" →")[0], T("Presunúť položky (%d) do\n%s?") % (len(sources), destination))
            if answer != QMessageBox.StandardButton.Yes:
                return
        if mode == "mirror" and not dry:
            box = QMessageBox(QMessageBox.Icon.Warning, T("Zrkadliť priečinok"),
                              T("Cieľ bude presnou kópiou zdroja:\n\n%s\n→ %s\n\nSúbory, ktoré v zdroji nie sú, sa v cieli ZMAŽÚ.")
                              % (", ".join(sources), destination), parent=self)
            first = box.addButton(T("Najprv skúška nanečisto"), QMessageBox.ButtonRole.AcceptRole)
            go = box.addButton(T("Zrkadliť"), QMessageBox.ButtonRole.DestructiveRole)
            box.addButton(QMessageBox.StandardButton.Cancel)
            box.exec()
            if box.clickedButton() is first:
                flags.append("--dry-run")
            elif box.clickedButton() is not go:
                return
        title = f"{T({'copy': 'Kopírovať → F5', 'move': 'Presunúť → F6', 'mirror': 'Zrkadliť →', 'verify': 'Overiť →'}[mode]).split(' ')[0]}: " \
                f"{', '.join(os.path.basename(s.rstrip('/')) or s for s in sources[:3])}{'…' if len(sources) > 3 else ''} → {destination}"

        between_servers = source_remote and target_remote

        def begin(real_sources: list[str], extra: list[str]) -> None:
            job = Job(mode, destination, real_sources, flags + extra, title)
            # Server, o ktorom už vieme, že nemá rsync: rovno ponúknuť prenos cez SSH (medzi servermi to nejde).
            host = None if between_servers else next((split_remote(p)[0] for p in [destination, *real_sources]
                                                       if is_remote(p) and split_remote(p)[0] in HOSTS_WITHOUT_RSYNC), None)
            if host:
                self.offer_ssh(job, host)
                return
            # Medzi servermi sa cieľ nekontroluje vopred (jadro by sa pýtalo na oboch koncoch); prepisovanie rieši rsync.
            if mode in ("copy", "move") and Prefs.flag("askBeforeOverwrite") and not between_servers:
                self.check_overwrite(job)
            else:
                self.transfers.add(job)

        def start(real_sources: list[str], extra: list[str]) -> None:
            if between_servers:
                # Najprv kontrola spojenia servera A so serverom B (na pozadí), podľa nej prenos alebo dialóg.
                self.with_pair(real_sources, destination, flags + extra, lambda more: begin(real_sources, extra + more))
            else:
                begin(real_sources, extra)

        if source_archive:
            self.extract(sources, lambda paths: start(paths, []))
        else:
            start(sources, [])

    # Porovnanie priečinkov

    def compare_folders(self) -> None:
        left, right = self.left, self.right
        if left.archive or right.archive:
            self.warn(T("Archív je len na čítanie"))
            return
        if left.remote and right.remote:
            self.warn(T("Medzi dvoma servermi sa porovnávať nedá"),
                      T("rsync vie pracovať len medzi týmto počítačom a serverom. V jednom z panelov otvorte lokálny priečinok."))
            return
        if not left.path or not right.path:
            return
        if left.path == right.path:
            self.warn(T("Oba panely ukazujú ten istý priečinok"), T("V druhom paneli otvorte priečinok, s ktorým chcete porovnávať."))
            return
        dialog = CompareDialog(self, left.path, right.path, self.options)
        self.compare_dialog = dialog
        dialog.exec()
        self.compare_dialog = None
        # Úlohy sa spúšťajú až po zatvorení okna s porovnaním: najviac jedna doprava a jedna doľava. Patria k sebe:
        # otázka „hneď alebo do fronty“ najviac raz, obe pôjdu rovnako.
        self.transfers.add_together(dialog.jobs)

    def check_overwrite(self, job: Job) -> None:
        """Ako na macOS: pred kopírovaním zistí, ktoré súbory v cieli už sú a líšia sa."""
        self.status(T("Kontrolujem cieľ…"))
        self.pending += 1
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())

        def finished(*_):
            self.pending -= 1
            output = bytes(process.readAllStandardOutput()).decode("utf-8", "replace").splitlines()
            process.deleteLater()
            self.status("")
            self.overwrite_answered(job, OverwriteCheck.parse(output))

        process.finished.connect(finished)
        process.errorOccurred.connect(lambda error: finished() if error == QProcess.ProcessError.FailedToStart else None)
        # Tie isté voľby ako pri prenose (obsah priečinka, vynechané súbory…): inak by kontrola porovnávala
        # iné cesty než prenos a ten by prepisoval bez opýtania.
        options, flags = [], list(job.flags)
        for index, flag in enumerate(flags):
            if flag in ("--excludes", "--extra-args", "--files-from") and index + 1 < len(flags):
                options += [flag, flags[index + 1]]
        options += [flag for flag in ("--contents", "--no-archive", "--checksum-compare", "--keep-ds-store") if flag in flags]
        process.start(ENGINE, [*ENGINE_LANGUAGE, "--overwrite-check", *options, job.destination, *job.sources])

    def overwrite_answered(self, job: Job, check: "dict | None") -> None:
        """Ako na macOS: všetko už v cieli je → povie to; súbory, čo sa líšia → otázka pri každom zvlášť."""
        if check is None:
            # Kontrola zlyhala: prenos to ohlási sám.
            self.transfers.add(job)
            return
        if job.mode == "copy" and check["new"] == 0 and check["other"] == 0 and not check["conflicts"]:
            self.status(T("V cieli už všetko je – nebolo čo kopírovať."))
            box = QMessageBox(QMessageBox.Icon.Information, "Rsync Commander", T("V cieli už všetko je"), parent=self)
            box.setInformativeText(T("Všetky súbory z výberu sú v cieli „%s“ s rovnakou veľkosťou aj časom zmeny, preto sa nič "
                                     "nekopíruje a nie je ani čo prepísať.\n\nAk chcete istotu, že sa zhoduje aj obsah, dajte "
                                     "ho overiť kontrolnými súčtami.") % job.destination)
            box.addButton(QMessageBox.StandardButton.Ok)
            verify = box.addButton(T("Overiť obsah"), QMessageBox.ButtonRole.ActionRole)
            box.exec()
            if box.clickedButton() is verify:
                flags = [f for f in job.flags if f not in ("--dry-run",)]
                self.transfers.add(Job("verify", job.destination, list(job.sources), flags,
                                       job.title.replace(job.title.split(":")[0], T("Overiť →").split(" ")[0], 1)))
            return
        if not check["conflicts"]:
            self.transfers.add(job)
            return
        skipped = OverwriteDialog.ask_each(self, check["conflicts"], job.destination)
        if skipped is None:
            self.status(T("Prenos zrušený – nič sa nezmenilo."))
            return
        if skipped:
            # Bez zoznamu by sa preskočené súbory prepísali – vtedy radšej prenos nespustiť.
            listing = OverwriteCheck.write_excludes(skipped) if OverwriteCheck.can_exclude(skipped) else None
            if listing is None:
                self.status(T("Preskočené súbory sa nedajú z prenosu vynechať – prenos sa nespustil."))
                QApplication.beep()
                return
            job.flags = ["--skip-list", listing] + job.flags
        self.transfers.add(job)

    def extract(self, paths: list[str], then) -> None:
        self.status(T("Rozbaľujem z archívu…"))
        self.pending += 1
        process = QProcess(self)
        process.setProcessEnvironment(engine_environment())

        def finished(code, _status):
            self.pending -= 1
            output = bytes(process.readAllStandardOutput()).decode("utf-8", "replace").splitlines()
            process.deleteLater()
            self.status("")
            if code != 0 or not output or output[0].startswith("chyba"):
                self.warn(T("Nepodarilo sa"), "\n".join(output)[:500])
                return
            then(output[:len(paths)])

        process.finished.connect(finished)
        process.start(ENGINE, [*ENGINE_LANGUAGE, "--archive-extract", *paths])

    def open_from_archive(self, paths: list[str]) -> None:
        def opened(extracted: list[str]) -> None:
            for path in extracted:
                if os.path.islink(path):
                    self.status(T("Nepodarilo sa"))
                    continue
                if risky_to_open(path):
                    # Program či skript z archívu sa nespúšťa dvojklikom: najprv ho treba vedome rozbaliť.
                    self.warn(T("„%s“ sa z archívu nespúšťa") % os.path.basename(path),
                              T("Je to program alebo skript. Ak mu dôverujete, najprv ho z archívu skopírujte do priečinka."))
                    continue
                open_external(path)
        self.extract(paths, opened)

    # Prenos server → server

    def with_pair(self, sources: list[str], destination: str, flags: list[str], proceed) -> None:
        """Server → server: skontroluje, či sa server A prihlási na B (jadro `--pair-check`, na pozadí), a podľa výsledku
        buď zavolá `proceed(ďalšie voľby)` ([] = priamo, ["--via-mac"] = cez tento počítač), alebo ukáže dialóg
        (nastavenie prístupu / prenos cez tento počítač / zrušiť). Pri prenose, ktorý nie je medzi servermi, volá
        `proceed([])` hneď."""
        try:
            pair = pair_endpoints(sources, destination)
        except ValueError as problem:
            self.warn(T("Medzi dvoma servermi sa prenášať nedá"), str(problem))
            return
        if pair is None or "--via-mac" in flags:
            proceed([])
            return
        bad = next((p for p in pair if p.startswith("-")), None)
        if bad is not None:
            self.warn(T("Cesta nesmie začínať pomlčkou: %s") % bad)
            return
        a, b = pair
        self.status(T("Kontrolujem spojenie servera %s so serverom %s…") % (split_remote(a)[0], split_remote(b)[0]))
        self.pending += 1

        def checked(result: dict | None) -> None:
            self.pending -= 1
            self.status("")
            self.pair_decided(pair, result, proceed)
        run_engine_json(self, ["--pair-check", a, b], checked, 300_000)

    def pair_decided(self, pair: tuple[str, str], result: "dict | None", proceed) -> None:
        a, b = pair
        host_a, host_b = split_remote(a)[0], split_remote(b)[0]
        kind = (result or {}).get("result")
        detail = str((result or {}).get("detail") or "")
        if kind == "ok":
            proceed([])
        elif kind == "sameHost":
            self.warn(T("Zdroj aj cieľ sú na tom istom serveri"), detail)
        elif result is None or kind is None:
            self.warn(T("Spojenie medzi servermi nejde"), T("Kontrola spojenia medzi servermi nevrátila výsledok."))
        elif kind == "auth":
            box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Server %s sa na server %s neprihlási") % (host_a, host_b), parent=self)
            box.setInformativeText(T("Na serveri %s sa vytvorí kľúč ~/.ssh/rsync-commander-… bez hesla a jeho verejná časť sa pridá na server %s do ~/.ssh/authorized_keys. Pozor: kto ovládne server %s alebo získa tento kľúč, dostane sa ním aj k vášmu účtu na serveri %s. Zrušiť sa to dá v menu Súbor → Zrušiť prístup medzi servermi…")
                                   % (host_a, host_b, host_a, host_b))
            setup = box.addButton(T("Nastaviť prístup"), QMessageBox.ButtonRole.AcceptRole)
            via = box.addButton(T("Preniesť cez tento počítač"), QMessageBox.ButtonRole.ActionRole)
            cancel = box.addButton(QMessageBox.StandardButton.Cancel)
            # Predvolené je Zrušiť: Enter z reflexu nesmie vytvoriť kľúč a zapísať na server B.
            box.setDefaultButton(cancel)
            box.exec()
            if box.clickedButton() is setup:
                self.pair_setup(pair, proceed)
            elif box.clickedButton() is via:
                proceed(["--via-mac"])
        else:
            # hostKey, unreachable, proxy, noRsync: jedine cez tento počítač (overenie kľúča servera sa nikdy neobchádza).
            self.pair_offer_via(T("Spojenie medzi servermi nejde"), detail, pair, proceed)

    def pair_offer_via(self, title: str, detail: str, pair: tuple[str, str], proceed) -> None:
        box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander", title, parent=self)
        box.setInformativeText(detail + "\n\n" + T("Súbory prejdú cez tento počítač: najprv zo servera %s sem a potom na server %s.")
                               % (split_remote(pair[0])[0], split_remote(pair[1])[0]))
        via = box.addButton(T("Preniesť cez tento počítač"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(QMessageBox.StandardButton.Cancel)
        box.exec()
        if box.clickedButton() is via:
            proceed(["--via-mac"])

    def pair_setup(self, pair: tuple[str, str], proceed) -> None:
        """Po potvrdení používateľa: kľúč na A a jeho verejná časť na B (jadro `--pair-setup`, môže trvať desiatky sekúnd)."""
        a, b = pair
        self.status(T("Nastavujem prístup…"))
        self.pending += 1

        def done(result: dict | None) -> None:
            self.pending -= 1
            self.status("")
            if result is not None and result.get("result") == "ok":
                proceed([])
            else:
                self.pair_offer_via(T("Nastavenie prístupu nevyšlo"),
                                    str((result or {}).get("detail") or T("Kontrola spojenia medzi servermi nevrátila výsledok.")),
                                    pair, proceed)
        run_engine_json(self, ["--pair-setup", a, b], done, 300_000)

    def forget_pair(self) -> None:
        """Súbor → Zrušiť prístup medzi servermi…: kľúč na A a jeho riadok na B (A = aktívny panel, B = druhý)."""
        a, b = self.active.path, self.passive.path
        if not (is_remote(a) and is_remote(b)) or split_remote(a)[0] == split_remote(b)[0]:
            self.warn(T("Zrušiť prístup medzi servermi"),
                      T("V jednom paneli otvorte server A a v druhom server B – prístup sa zruší pre prenosy z aktívneho panela (A) do druhého (B)."))
            return
        if a.startswith("-") or b.startswith("-"):
            self.warn(T("Cesta nesmie začínať pomlčkou: %s") % (a if a.startswith("-") else b))
            return
        host_a, host_b = split_remote(a)[0], split_remote(b)[0]
        box = QMessageBox(QMessageBox.Icon.Warning, "Rsync Commander", T("Zrušiť prístup servera %s k serveru %s?") % (host_a, host_b), parent=self)
        box.setInformativeText(T("Zmaže sa kľúč ~/.ssh/rsync-commander-… na serveri %s a jeho riadok v ~/.ssh/authorized_keys na serveri %s. Prenosy z %s na %s potom pôjdu len cez tento počítač, kým prístup znova nenastavíte.")
                               % (host_a, host_b, host_a, host_b))
        go = box.addButton(T("Zrušiť prístup"), QMessageBox.ButtonRole.DestructiveRole)
        box.addButton(QMessageBox.StandardButton.Cancel)
        box.exec()
        if box.clickedButton() is not go:
            return
        self.status(T("Pracujem…"))
        self.pending += 1

        def done(result: dict | None) -> None:
            self.pending -= 1
            self.status("")
            problems = [str(p) for p in (result or {}).get("problems") or []]
            if result is not None and result.get("ok") and not problems:
                self.status(T("Prístup sa zrušil (kľúč na serveri %s aj riadok na serveri %s).") % (host_a, host_b))
            else:
                self.warn(T("Zrušiť prístup medzi servermi"), "\n".join([T("Prístup sa zrušil len čiastočne:"), *problems]) if problems
                          else T("Kontrola spojenia medzi servermi nevrátila výsledok."))
        run_engine_json(self, ["--pair-forget", a, b], done, 300_000)

    def offer_ssh(self, job: Job, host: str) -> None:
        """Server bez rsyncu: kopírovanie a presun idú aj cez SSH (tar na oboch stranách), ako na macOS."""
        box = QMessageBox(QMessageBox.Icon.Question, "Rsync Commander", T("Na serveri „%s“ nie je rsync") % host, parent=self)
        if job.mode not in ("copy", "move"):
            box.setIcon(QMessageBox.Icon.Information)
            box.setInformativeText(T("Zrkadlenie a overenie potrebujú rsync aj na serveri. Nainštalujte ho tam (napr. sudo apt install rsync), alebo súbory len skopírujte – kopírovanie a presun idú aj cez SSH."))
            box.exec()
            return
        box.setInformativeText(T("Súbory sa dajú preniesť aj cez SSH (zbalia sa programom tar a na druhej strane rozbalia). Oproti rsyncu sa prenesie všetko, nielen zmeny, súbory s rovnakým menom v cieli sa prepíšu a prenos sa neoveruje kontrolnými súčtami.")
                               + (T("\n\nZdroj sa zmaže hneď po úspešnom prenose.") if job.mode == "move" else ""))
        go = box.addButton(T("Presunúť cez SSH") if job.mode == "move" else T("Kopírovať cez SSH"), QMessageBox.ButtonRole.AcceptRole)
        box.addButton(QMessageBox.StandardButton.Cancel)
        box.setDefaultButton(go)
        box.exec()
        if box.clickedButton() is not go:
            return
        # Prenos cez SSH prenesie všetko (tar), voľby pre súbory v cieli preň neplatia; zoznam preskočených jadro
        # po neúspešnom prenose už zmazalo.
        flags = [f for f in job.flags if f not in ("--skip-existing", "--update-only")]
        if "--skip-list" in flags[:-1]:
            del flags[flags.index("--skip-list"):flags.index("--skip-list") + 2]
        self.transfers.add(Job(job.mode, job.destination, list(job.sources), flags + ["--via-ssh", "--no-verify"],
                               job.title + " (SSH)"))

    def job_finished(self, job: Job | None, result: dict) -> None:
        # Naplánovaný prenos vybaví plánovač (oznámenie, opakovanie) – bez okien, na ktoré by nikto neodpovedal.
        if SCHEDULER is not None and SCHEDULER.job_finished(job, result):
            for pane in (self.left, self.right):
                if not pane.remote:
                    pane.reload()
            return
        if job is not None and result.get("missingRsync") and "--via-ssh" not in job.flags \
                and not (is_remote(job.destination) and all(is_remote(s) for s in job.sources)):
            host = next((split_remote(p)[0] for p in [job.destination, *job.sources] if is_remote(p)), None)
            if host:
                HOSTS_WITHOUT_RSYNC.add(host)
                self.offer_ssh(job, host)
                return
        for pane in (self.left, self.right):
            if not pane.remote or job is not None:
                pane.reload()
        differences = result.get("differences") or []
        if differences:
            box = QMessageBox(QMessageBox.Icon.Warning, T("Rozdiely"), result.get("text", ""), parent=self)
            box.setDetailedText("\n".join(differences))
            box.exec()
        elif not result.get("ok") and result.get("state") != "cancelled":
            message = result.get("error") or result.get("text", "")
            log_path = (job.log if job is not None else "") or result.get("log") or ""
            if log_path and not os.path.exists(log_path):
                log_path = ""
            explain = None
            if not log_path and not AIAPI.ready():
                self.warn(T("Prenos"), message)
                return
            box = QMessageBox(QMessageBox.Icon.Warning, T("Prenos zlyhal"), message, parent=self)
            box.addButton(QMessageBox.StandardButton.Ok)
            if log_path:
                open_log = box.addButton(T("Otvoriť log"), QMessageBox.ButtonRole.ActionRole)
            if AIAPI.ready():
                explain = box.addButton(T("Vysvetliť cez AI"), QMessageBox.ButtonRole.HelpRole)
            box.exec()
            if log_path and box.clickedButton() is open_log:
                open_external(log_path)
            elif explain is not None and box.clickedButton() is explain:
                AIAnswerDialog.explain(self, T("Prenos zlyhal"), message)

    # Úpravy priečinkov

    def _ssh_async(self, host: str, command: str, then) -> None:
        """Príkaz na serveri na pozadí (pomalý či nedostupný server tak okno nezamrazí); `then(kód, správa)` sa zavolá
        v hlavnom vlákne."""
        self.status(T("Pracujem…"))

        def work() -> None:
            code, message = self._ssh(host, command)
            try:
                self.remoteDone.emit(lambda: (self.status(""), then(code, message)))
            except RuntimeError:
                pass  # okno medzitým zaniklo
        threading.Thread(target=work, daemon=True).start()

    def _ssh(self, host: str, command: str, want_output: bool = False, timeout: int = 120, cancelled=None) -> tuple[int, str]:
        """Jeden príkaz na serveri; mimo Windowsu zdieľa spojenie, ktoré otvorilo jadro (ControlPath ~/.ssh/rsc-%C)."""
        if not valid_host(host):
            return 1, T("Neplatný názov servera")
        # ssh z MSYS2 na Windowse zdieľať spojenie nevie (viselo by) – tam ide každý príkaz vlastným spojením.
        shared = [] if ON_WINDOWS else ["-o", "ControlMaster=auto", "-o", "ControlPath=~/.ssh/rsc-%C", "-o", "ControlPersist=600"]
        arguments = [ssh_tool(), *shared,
                     "-o", "ConnectTimeout=15", *Servers.ssh_options(host), "--", host, command]
        env = environment_dict()
        arguments, folder = exact_command(arguments)
        try:
            process = subprocess.Popen(arguments, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env, stdin=subprocess.DEVNULL,
                                       encoding="utf-8", errors="replace", cwd=folder, **NO_WINDOW)
        except OSError as error:
            return 127, str(error)
        # Čaká sa po kúskoch: keď sa okno, ktoré na výsledok čaká, zavrie (cancelled), ssh sa ukončí.
        deadline = time.monotonic() + timeout
        while True:
            try:
                stdout, stderr = process.communicate(timeout=0.5)
                break
            except subprocess.TimeoutExpired:
                if (cancelled is not None and cancelled()) or time.monotonic() > deadline:
                    process.kill()
                    process.communicate()
                    return 124, "" if want_output else T("Server neodpovedal včas.")
        done = subprocess.CompletedProcess(arguments, process.returncode, stdout, stderr)
        if want_output:
            return done.returncode, done.stdout.strip() or done.stderr.strip()
        return done.returncode, (done.stderr or done.stdout).strip()

    @staticmethod
    def _remote_arg(path: str) -> str:
        # Relatívna cesta (v domovskom priečinku) dostane „./“, aby ju príkaz nevzal ako prepínač.
        return shlex.quote(path if path.startswith("/") else "./" + path)

    def new_folder(self) -> None:
        pane = self.active
        if pane.is_virtual:
            self.warn(T("V zozname výsledkov sa priečinok vytvoriť nedá"), T("Stlačte Backspace – vrátite sa do priečinka, z ktorého sa hľadalo."))
            return
        if pane.archive:
            self.warn(T("Archív je len na čítanie"))
            return
        name, ok = QInputDialog.getText(self, T("Nový priečinok"), T("Názov nového priečinka:"))
        name = name.strip()
        if not ok or not name:
            return
        parts = [p for p in name.split("/") if p]
        # Lomky vytvoria vnorené priečinky (ako na macOS); „.“, „..“ a absolútna cesta sa odmietnu.
        if not parts or name.startswith("/") or any(p in (".", "..") for p in parts):
            self.warn(T("Priečinok sa nepodarilo vytvoriť"), name)
            return
        name = "/".join(parts)
        target = child_of(pane.path, name)
        if pane.remote:
            host, path = split_remote(target)
            def created(code: int, message: str) -> None:
                if code != 0:
                    self.warn(T("Nepodarilo sa"), message)
                pane.navigate(pane.path, {parts[0]}, remember=False)
            self._ssh_async(host, ("mkdir -p -- " if len(parts) > 1 else "mkdir -- ") + self._remote_arg(path), created)
            return
        else:
            try:
                os.makedirs(target, exist_ok=True)
            except OSError as error:
                self.warn(T("Nepodarilo sa"), str(error))
        pane.navigate(pane.path, {parts[0]}, remember=False)

    def rename(self) -> None:
        pane = self.active
        entries = pane.selected_entries() or ([pane.current_entry()] if pane.current_entry() else [])
        entries = [e for e in entries if e and not e.is_parent]
        if pane.archive:
            self.warn(T("Archív je len na čítanie"))
            return
        if len(entries) != 1:
            return
        entry = entries[0]
        if pane.is_virtual:
            # Vo virtuálnom paneli je názov s cestou (pod/súbor.txt) – premenúva sa len súbor v jeho priečinku.
            old_name = os.path.basename(entry.path)
            name, ok = QInputDialog.getText(self, T("Premenovať"), T("Nový názov:"), text=old_name)
            name = name.strip()
            if not ok or not name or name == old_name or "/" in name or os.sep in name or name in (".", ".."):
                return
            target = os.path.join(os.path.dirname(entry.path), name)
            if os.path.lexists(target) and not (name.lower() == old_name.lower() and same_item(entry.path, target)):
                self.warn(T("Nepodarilo sa"), f"„{name}“ – " + T("už existuje"))
                return
            try:
                os.rename(entry.path, target)
            except OSError as error:
                self.warn(T("Nepodarilo sa"), str(error))
                return
            pane.virtual_renamed(entry.path, target)
            return
        name, ok = QInputDialog.getText(self, T("Premenovať"), T("Nový názov:"), text=entry.name)
        name = name.strip()
        if not ok or not name or name == entry.name or "/" in name or name in (".", ".."):
            return
        target = child_of(pane.path, name)
        if pane.remote:
            host, old = split_remote(entry.path)
            new = split_remote(target)[1]
            # Zmena len veľkosti písmen sa nekontroluje: na serveri, ktorý ju nerozlišuje, by názov „existoval“.
            check = "" if name.lower() == entry.name.lower() else f"if [ -e {self._remote_arg(new)} ] || [ -L {self._remote_arg(new)} ]; then exit 17; fi; "
            def renamed(code: int, message: str) -> None:
                if code != 0:
                    self.warn(T("Nepodarilo sa"), f"„{name}“ – " + T("už existuje") if code == 17 else (message or str(code)))
                pane.navigate(pane.path, {name}, remember=False)
            self._ssh_async(host, "sh -c " + shlex.quote(f"{check}mv -- {self._remote_arg(old)} {self._remote_arg(new)}"), renamed)
            return
        else:
            if os.path.lexists(target) and not (name.lower() == entry.name.lower() and same_item(entry.path, target)):
                self.warn(T("Nepodarilo sa"), f"„{name}“ – " + T("už existuje"))
                return
            try:
                os.rename(entry.path, target)
            except OSError as error:
                self.warn(T("Nepodarilo sa"), str(error))
        pane.navigate(pane.path, {name}, remember=False)

    def delete(self) -> None:
        pane = self.active
        if pane.archive:
            self.warn(T("Archív je len na čítanie"))
            return
        entries = pane.selected_entries() or ([pane.current_entry()] if pane.current_entry() else [])
        entries = [e for e in entries if e and not e.is_parent]
        if not entries:
            return
        names = "\n".join("• " + e.name for e in entries[:8]) + ("\n…" if len(entries) > 8 else "")
        box = QMessageBox(QMessageBox.Icon.Warning, T("Zmazať položky (%d)?") % len(entries),
                          (T("Na serveri sa zmažú natrvalo:") if pane.remote else T("Položky pôjdu do koša.")) + "\n\n" + names,
                          parent=self)
        go = box.addButton(T("Zmazať"), QMessageBox.ButtonRole.DestructiveRole)
        # „Prepísať a zmazať“ ako posledná voľba (USB kľúče, karty); v Nastaveniach sa dá vypnúť.
        shred = None
        if not pane.remote and shred_offered():
            shred = box.addButton(T("Prepísať a zmazať…"), QMessageBox.ButtonRole.DestructiveRole)
            box.setInformativeText(T("Ponuku „Prepísať a zmazať“ vypnete v Nastaveniach → Súbory a prenosy → Súbory."))
        cancel = box.addButton(QMessageBox.StandardButton.Cancel)
        box.setDefaultButton(cancel)
        box.setEscapeButton(cancel)
        box.exec()
        if shred is not None and box.clickedButton() is shred:
            ShredDialog.start(self, [e.path for e in entries], lambda: (self.left.reload(), self.right.reload(), self.update_trash_button()))
            return
        if box.clickedButton() is not go:
            return
        errors = []
        if pane.remote:
            host = split_remote(pane.path)[0]
            paths = [split_remote(e.path)[1] for e in entries]
            if any(p.strip("/") in ("", ".", "~") for p in paths):
                return
            def deleted(code: int, message: str) -> None:
                if code != 0:
                    self.warn(T("Nepodarilo sa"), message[:800])
                pane.reload()
            self._ssh_async(host, "rm -rf -- " + " ".join(self._remote_arg(p) for p in paths), deleted)
            return
        else:
            from PySide6.QtCore import QFile
            untrashable = [e for e in entries if not QFile.moveToTrash(e.path)]
            if untrashable:
                # Napr. na disku bez koša (USB kľúč, sieťový disk): natrvalo len po ďalšom potvrdení.
                names = "\n".join("• " + e.name for e in untrashable[:8]) + ("\n…" if len(untrashable) > 8 else "")
                box = QMessageBox(QMessageBox.Icon.Warning, T("Kôš nie je k dispozícii"),
                                  T("Tieto položky sa nedajú presunúť do koša. Zmazať ich natrvalo?") + "\n\n" + names,
                                  parent=self)
                go = box.addButton(T("Zmazať natrvalo"), QMessageBox.ButtonRole.DestructiveRole)
                box.addButton(QMessageBox.StandardButton.Cancel)
                box.exec()
                if box.clickedButton() is go:
                    for entry in untrashable:
                        try:
                            if os.path.isdir(entry.path) and not os.path.islink(entry.path):
                                shutil.rmtree(entry.path)
                            else:
                                os.unlink(entry.path)
                        except OSError as error:
                            errors.append(f"{entry.name}: {error}")
        if errors:
            self.warn(T("Nepodarilo sa"), "\n".join(errors)[:800])
        pane.reload()
        self.update_trash_button()

    # Kôš

    @staticmethod
    def trash_folder() -> Path:
        return Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share") / "Trash"

    def trash_count(self) -> int:
        if ON_WINDOWS:
            return windows_recycle_bin_count()
        try:
            return len(os.listdir(self.trash_folder() / "files"))
        except OSError:
            return 0

    def update_trash_button(self) -> None:
        icon = QIcon.fromTheme("user-trash-full" if self.trash_count() else "user-trash")
        if not icon.isNull():
            self.trash_button.setIcon(icon)

    def empty_trash(self) -> None:
        count = self.trash_count()
        if count == 0:
            self.update_trash_button()
            self.status(T("Kôš je prázdny."))
            return
        box = QMessageBox(QMessageBox.Icon.Warning, T("Vysypať kôš"),
                          T("Vysypať kôš? Položky v ňom (%d) sa zmažú natrvalo.") % count, parent=self)
        go = box.addButton(T("Vysypať"), QMessageBox.ButtonRole.DestructiveRole)
        box.addButton(QMessageBox.StandardButton.Cancel)
        box.exec()
        if box.clickedButton() is not go:
            return
        if ON_WINDOWS:
            # Kôš Windowsu: bez ďalšej otázky systému (už sme sa opýtali), bez okna s priebehom a bez zvuku.
            if windows_empty_recycle_bin() and self.trash_count() == 0:
                self.status(T("Kôš je vysypaný."))
            else:
                self.warn(T("Nepodarilo sa"))
            self.update_trash_button()
            return
        errors: list[str] = []
        # Nástroj systému vysype kôš tak, že o tom vie aj Dolphin a plocha; bez neho to spravíme sami.
        for tool in TRASH_TOOLS:
            if shutil.which(tool[0]):
                try:
                    subprocess.run(tool, capture_output=True, timeout=300, check=False)
                except (OSError, subprocess.TimeoutExpired) as error:
                    errors.append(str(error))
                break
        if self.trash_count():
            folder = self.trash_folder()
            for part in ("files", "info"):
                for name in os.listdir(folder / part) if (folder / part).is_dir() else []:
                    target = folder / part / name
                    try:
                        if target.is_dir() and not target.is_symlink():
                            shutil.rmtree(target)
                        else:
                            target.unlink()
                    except OSError as error:
                        errors.append(f"{name}: {error}")
            try:
                (folder / "directorysizes").unlink()
            except OSError:
                pass
        if self.trash_count():
            self.warn(T("Nepodarilo sa"), "\n".join(errors)[:800])
        else:
            self.status(T("Kôš je vysypaný."))
        self.update_trash_button()
        for pane in (self.left, self.right):
            if pane.plain:
                pane.reload()

    def edit(self) -> None:
        pane = self.active
        entries = [e for e in pane.selected_entries() if not e.is_dir]
        if not entries:
            entry = pane.current_entry()
            entries = [entry] if entry and not entry.is_dir and not entry.is_parent else []
        if not entries:
            return
        if pane.archive:
            self.open_from_archive([e.path for e in entries])
        elif pane.remote:
            # Súbor zo servera sa stiahne, otvorí a po každom uložení nahrá späť.
            for entry in entries:
                self.remote_editor.edit(entry.path)
        else:
            problem = open_in_editor([e.path for e in entries])
            if problem:
                self.status(problem)

    def open_terminal(self) -> None:
        """Terminál v priečinku aktívneho panela; na serveri ssh rovno do toho priečinka."""
        pane = self.active
        if pane.archive:
            return
        command: list[str] | None = None
        if pane.remote:
            host, path = split_remote(pane.path)
            if not valid_host(host):
                return
            inner = (f"cd {self._remote_arg(path)} 2>/dev/null; " if path else "") + "exec ${SHELL:-sh} -l"
            command = [ssh_tool(), *Servers.ssh_options(host), "-t", "--", host, inner]
        if ON_WINDOWS and command:
            # Žiadny text od používateľa nejde cez cmd ani cez wt (oba si argumenty rozoberajú po svojom):
            # ssh beží priamo vo vlastnej konzole.
            env = dict(os.environ, HOME=os.environ.get("HOME", str(Path.home())), MSYS="noglob")
            command, folder = exact_command(command)
            subprocess.Popen(command, env=env, cwd=folder, creationflags=0x00000010)  # noqa: S603 – CREATE_NEW_CONSOLE
            return
        if Terminals.open(None if pane.remote else pane.path, command):
            return
        self.warn(T("Terminál sa nenašiel"))

    def _nearby_search(self, menu: QMenu, finder: "NearbySearch") -> None:
        menu.clear()
        menu.addAction(T("Hľadám…")).setEnabled(False)

        def work() -> None:
            found = Discovery.search()
            try:
                finder.found.emit(found)
            except RuntimeError:  # okno sa medzitým zavrelo
                pass
        threading.Thread(target=work, daemon=True).start()

    def _nearby_found(self, button, menu: QMenu, found: list, kind: QComboBox, server: QLineEdit, port: QLineEdit) -> None:
        try:
            menu.clear()
        except RuntimeError:  # okno sa medzitým zavrelo
            return
        if not found:
            menu.addAction(T("V sieti sa nič nenašlo (SSH, SMB)")).setEnabled(False)
        for label, host, number, service in found:
            title = f"{label} – {host}{'' if number in (22, 445) else f':{number}'} ({'SMB' if service == 'smb' else 'SSH'})"

            def choose(_=False, host=host, number=number, service=service) -> None:
                server.setText(host)
                kind.setCurrentIndex(1 if service == "smb" else 0)
                port.setText(str(number) if service == "ssh" and number != 22 else "")
            menu.addAction(title).triggered.connect(choose)
        if menu.isVisible():
            menu.adjustSize()

    def connect_dialog(self) -> None:
        """Rovnaké polia ako na macOS: typ, server, používateľ, port, kľúč, priečinok, názov, obľúbené."""
        pane = self.active
        dialog = QDialog(self)
        dialog.setWindowTitle(T("Pripojiť sa k serveru"))
        kind = QComboBox()
        kind.addItems(["SSH / SFTP", T("SMB (Windows, NAS)"), "AFP", "NFS"])
        server, user, port, key, folder, name = (QLineEdit() for _ in range(6))
        server.setPlaceholderText("server.example.com")
        user.setPlaceholderText(T("nepovinné"))
        port.setPlaceholderText("22")
        port.setMaximumWidth(90)
        key.setPlaceholderText(T("nepovinné – napr. ~/.ssh/id_ed25519"))
        folder.setPlaceholderText(T("/var/www  (prázdne = domovský priečinok)"))
        name.setPlaceholderText(T("Názov v obľúbených (nepovinné)"))
        favorite = QCheckBox(T("Pridať do obľúbených (len SSH)"))
        favorite.setChecked(True)
        choose = QPushButton(T("Vybrať…"))
        choose.setAutoDefault(False)

        def choose_key() -> None:
            ssh_dir = Path.home() / ".ssh"
            chosen, _ = QFileDialog.getOpenFileName(dialog, T("Vyberte súbor so súkromným kľúčom (nie .pub)"),
                                                    str(ssh_dir if ssh_dir.is_dir() else Path.home()))
            if chosen:
                home = str(Path.home())
                key.setText("~" + chosen[len(home):] if chosen.startswith(home + "/") else chosen)
        choose.clicked.connect(choose_key)
        key_row = QHBoxLayout()
        key_row.addWidget(key, 1)
        key_row.addWidget(choose)

        def kind_changed(index: int) -> None:
            # Kľúč, názov a obľúbené patria len k SSH; port má každý typ svoj.
            for widget in (key, choose, name, favorite):
                widget.setEnabled(index == 0)
            port.setPlaceholderText(["22", "445", "548", "2049"][index])
            folder.setPlaceholderText(T("/var/www  (prázdne = domovský priečinok)") if index == 0 else T("názov zdieľaného priečinka"))
        kind.currentIndexChanged.connect(kind_changed)

        if pane.remote:
            current = split_remote(pane.path)[0]
            login, _, machine = current.rpartition("@")
            server.setText(machine)
            user.setText(login)
            folder.setText(split_remote(pane.path)[1])
            if Servers.port(current):
                port.setText(str(Servers.port(current)))
            key.setText(Servers.key(current) or "")
            name.setText(next((i.get("name", "") for i in Favorites.load() if i["path"] == pane.path), ""))

        layout = QVBoxLayout(dialog)
        note = QLabel(T("SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí systém ako disk a nájdete ho potom v ponuke Disky."))
        note.setWordWrap(True)
        layout.addWidget(note)
        form = QFormLayout()
        form.setLabelAlignment(Qt.AlignmentFlag.AlignRight | Qt.AlignmentFlag.AlignVCenter)
        form.addRow(T("Typ:"), kind)
        # Počítače v sieti ohlásené cez mDNS (SSH, SMB) – výber vyplní server, port a typ.
        nearby = QToolButton()
        nearby.setText(T("V sieti…"))
        nearby.setToolTip(T("Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)"))
        nearby.setPopupMode(QToolButton.ToolButtonPopupMode.InstantPopup)
        nearby_menu = QMenu(nearby)
        nearby.setMenu(nearby_menu)
        finder = NearbySearch(dialog)
        finder.found.connect(lambda found: self._nearby_found(nearby, nearby_menu, found, kind, server, port))
        nearby_menu.aboutToShow.connect(lambda: self._nearby_search(nearby_menu, finder))
        server_row = QHBoxLayout()
        server_row.setContentsMargins(0, 0, 0, 0)
        server_row.addWidget(server, 1)
        server_row.addWidget(nearby)
        form.addRow(T("Server:"), server_row)
        form.addRow(T("Používateľ:"), user)
        form.addRow(T("Port:"), port)
        form.addRow(T("Kľúčový súbor:"), key_row)
        form.addRow(T("Priečinok:"), folder)
        form.addRow(T("Názov:"), name)
        form.addRow("", favorite)
        form.setAlignment(kind, Qt.AlignmentFlag.AlignLeft)
        layout.addLayout(form)
        buttons = QDialogButtonBox()
        go = buttons.addButton(T("Pripojiť"), QDialogButtonBox.ButtonRole.AcceptRole)
        buttons.addButton(T("Zrušiť"), QDialogButtonBox.ButtonRole.RejectRole).setAutoDefault(False)
        from_filezilla = {"chosen": False}
        if FileZilla.site_manager().exists():
            importer = buttons.addButton(T("Importovať z FileZilly…"), QDialogButtonBox.ButtonRole.ResetRole)
            importer.setAutoDefault(False)
            importer.clicked.connect(lambda: (from_filezilla.update(chosen=True), dialog.reject()))
        go.setDefault(True)
        buttons.accepted.connect(dialog.accept)
        buttons.rejected.connect(dialog.reject)
        layout.addWidget(buttons)
        dialog.resize(540, dialog.sizeHint().height())
        server.setFocus()
        accepted = dialog.exec() == QDialog.DialogCode.Accepted
        if from_filezilla["chosen"]:
            self.import_filezilla()
            return
        if not accepted:
            return
        if kind.currentIndex() == 0:
            self.connect_to(server.text(), user.text(), port.text(), key.text(), folder.text(), name.text(), favorite.isChecked())
            return
        host, login = server.text().strip(), user.text().strip()
        if not login and "@" in host:
            login, _, host = host.partition("@")
        number = port.text().strip()
        if not host or not valid_host(host) or "@" in login or any(c.isspace() for c in login) or (number and not number.isdigit()):
            self.warn(T("Neplatný server alebo používateľ"),
                      T("Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier."))
            return
        self.mount_share(["ssh", "smb", "afp", "nfs"][kind.currentIndex()], host, login, int(number) if number else None,
                         folder.text().strip())

    def connect_to(self, server: str, user: str, port: str, key: str, folder: str, name: str, favorite: bool) -> bool:
        host, login = server.strip(), user.strip()
        # Server sa dá napísať aj ako user@server.
        if not login and "@" in host:
            login, _, host = host.partition("@")
        if not host:
            return False
        target = f"{login}@{host}" if login else host
        if not valid_host(target) or "@" in login:
            self.warn(T("Neplatný server alebo používateľ"),
                      T("Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier."))
            return False
        number = None
        if port.strip():
            if not port.strip().isdigit() or not 1 <= int(port.strip()) <= 65535:
                self.warn(T("Neplatný port"), T("Port je číslo od 1 do 65535."))
                return False
            number = int(port.strip())
        key = key.strip()
        if ON_WINDOWS:
            key = key.replace("\\", "/")   # C:\Users\ja\.ssh\kluc → C:/Users/ja/.ssh/kluc (ssh aj rsync to berú)
        if key:
            if not Servers.safe_key(key):
                self.warn(T("Nepodarilo sa"), T("Cesta ku kľúču nesmie obsahovať úvodzovky ani spätnú lomku."))
                return False
            try:
                with open(os.path.expanduser(key), "rb") as handle:
                    putty = handle.read(32).startswith(b"PuTTY-User-Key-File")
            except OSError:
                putty = False
            if not os.path.isfile(os.path.expanduser(key)):
                self.warn(T("Kľúčový súbor neexistuje"), key)
                return False
            if putty:
                self.warn(T("Kľúč je vo formáte PuTTY (.ppk)"),
                          T("ssh tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nsudo apt install putty-tools\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor."))
                return False
        Servers.remember(target, number, key or None)
        location = f"{target}:{folder.strip()}"
        if favorite:
            items = Favorites.load()
            existing = next((i for i in items if i["path"] == location), None)
            if existing is None:
                items.append({"path": location, "name": name.strip()[:200]})
            elif name.strip():
                existing["name"] = name.strip()[:200]
            Favorites.save(items)
        self.active.navigate(location)
        self.active.table.setFocus()
        return True


def release_clipboard() -> None:
    """Len pre beh bez obrazovky (testy): tam Qt obsah schránky pri ukončení uvoľní dvakrát a Python spadne.
    Na skutočnej ploche sa to nedeje a obsah schránky po zatvorení okna ostáva."""
    if QApplication.platformName() == "offscreen":
        QApplication.clipboard().clear()


def single_instance_windows():
    """Windows nemá unixové sokety v Pythone: bežiaca appka počúva na náhodnom porte len na tomto počítači
    (127.0.0.1) a jeho číslo má v súbore vo svojom priečinku s dátami. Spojenie znamená len „ukáž okno“."""
    marker = data_dir() / "instance.port"
    # Či appka beží, rozhoduje pomenovaný mutex Windowsu (zmizne s procesom, takže po páde nič neostane visieť);
    # port slúži len na odkaz „ukáž okno“.
    global _INSTANCE_MUTEX
    try:
        import ctypes
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.CreateMutexW.restype = ctypes.c_void_p
        _INSTANCE_MUTEX = kernel.CreateMutexW(None, False, f"Local\\RsyncCommander-{user_tag()}")
        running = ctypes.get_last_error() == 183  # ERROR_ALREADY_EXISTS
        # Pevné meno pre inštalátor: podľa neho spozná bežiacu appku a pred inštaláciou ju zavrie (installer.iss).
        global _SETUP_MUTEX
        _SETUP_MUTEX = kernel.CreateMutexW(None, False, "RsyncCommanderApp")
    except (OSError, AttributeError):
        return None
    if running:
        try:
            client = socket.create_connection(("127.0.0.1", int(marker.read_text(encoding="ascii").strip())), timeout=1)
            client.close()
        except (OSError, ValueError):
            pass
        return False
    try:
        server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        server.bind(("127.0.0.1", 0))
        server.listen(4)
        server.setblocking(False)
        marker.parent.mkdir(parents=True, exist_ok=True)
        marker.write_text(str(server.getsockname()[1]), encoding="ascii")
        return server
    except OSError:
        return None


_INSTANCE_MUTEX = None


def single_instance():
    """Jedna bežiaca appka na používateľa. Vráti počúvajúci socket; False, ak už beží (tej sa pošle „ukáž okno“);
    None, keď sa to zistiť nedá (potom sa spustí bežne)."""
    if ON_WINDOWS:
        return single_instance_windows()
    runtime = os.environ.get("XDG_RUNTIME_DIR")
    if not runtime or not os.path.isdir(runtime):
        return None
    path = os.path.join(runtime, "rsync-commander.sock")
    client = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        client.settimeout(2)
        client.connect(path)
        client.close()
        return False
    except OSError:
        client.close()
    try:
        if os.path.lexists(path):
            os.unlink(path)
        server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        server.bind(path)
        os.chmod(path, 0o600)
        server.listen(4)
        server.setblocking(False)
        return server
    except OSError:
        return None


# MARK: - Spustenie ----------------------------------------------------------------------------------

def scrub_agent_session(env) -> None:
    """Appka spustená z relácie Claude Code (napr. pri zostavovaní) by jej premenné odovzdala ďalej a AI agent
    v termináli by sa správal ako vnorená relácia (vypnuté ukladanie prepisu). Zahodia sa hneď pri štarte, len keď
    appku naozaj spustila relácia (CLAUDECODE); vlastné nastavenia z profilu si shell agenta načíta znova."""
    if "CLAUDECODE" not in env:
        return
    for key in [k for k in env if k in ("CLAUDECODE", "CLAUDE_PID", "CLAUDE_EFFORT") or k.startswith("CLAUDE_CODE_")]:
        env.pop(key, None)


def main() -> int:
    if "--version" in sys.argv:
        print(f"Rsync Commander {VERSION} (Qt)")
        return 0
    scrub_agent_session(os.environ)
    migrate_old_name()
    if "--update-now" in sys.argv and SelfUpdate._test():
        # Len na skúšky (RSC_UPDATE_TEST=1): celá aktualizácia bez okien – stiahnuť, overiť, spustiť inštalátor.
        try:
            version, setup = SelfUpdate.prepare()
        except UpdateFailed as error:
            print(f"update failed: {error}")
            return 1
        print(f"update {version}: {setup}")
        SelfUpdate.launch(setup)
        return 0
    if "--set-machine-passwords" in sys.argv and ON_WINDOWS:
        # Povýšený beh z Nastavení (UAC): len zapíše zákaz/povolenie hesiel pre celý počítač a skončí.
        position = sys.argv.index("--set-machine-passwords")
        return write_machine_policy(sys.argv[position + 1] if position + 1 < len(sys.argv) else "")
    if "--askpass" in sys.argv:
        # ssh sa cez toto okno pýta na heslo (pozri askpass_script).
        position = sys.argv.index("--askpass")
        return askpass_main(sys.argv[position + 1] if position + 1 < len(sys.argv) else "")
    instance = None if "--screenshot" in sys.argv else single_instance()
    if instance is False:
        return 0
    app = QApplication(sys.argv)
    app.setApplicationName("Rsync Commander")
    app.setOrganizationName("rsync-commander")
    app.setDesktopFileName("rsync-commander")
    if ON_WINDOWS:
        # Vlastná položka na paneli úloh s ikonou appky (inak by sa pri behu zo zdrojákov radila pod Python).
        try:
            import ctypes
            ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("RsyncCommander.App")
        except (OSError, AttributeError):
            pass
    app.setWindowIcon(app_icon())
    if ON_WINDOWS:
        # Rozbaľovacie zoznamy bez „vyrolovania“: efekt Qt na Windowse pri otvorení preblikne
        # (zoznam sa najprv ukáže celý a až potom sa odvíja).
        app.setEffectEnabled(Qt.UIEffect.UI_AnimateCombo, False)
    app.aboutToQuit.connect(release_clipboard)
    app.message_box_fit = MessageBoxFit(app)
    app.installEventFilter(app.message_box_fit)
    if ON_WINDOWS:
        clean_stale_scripts()
    apply_language()
    apply_appearance()
    window = MainWindow()
    WINDOWS[:] = [window]
    window.show()
    window.active.table.setFocus()
    if instance is not None:
        # Druhé spustenie (napr. z menu aplikácií) len ukáže okno tejto bežiacej appky.
        notifier = QSocketNotifier(instance.fileno(), QSocketNotifier.Type.Read, app)

        def raised() -> None:
            try:
                connection, _ = instance.accept()
                connection.close()
            except OSError:
                return
            if WINDOWS:
                WINDOWS[0].show_window()
        notifier.activated.connect(lambda *_: raised())
    if "--screenshot" not in sys.argv:
        window.apply_tray()
        # Najviac raz denne, potichu; ozve sa len pri novšej verzii (dá sa vypnúť v Nastaveniach).
        QTimer.singleShot(3000, lambda: WINDOWS and WINDOWS[0].check_updates(manual=False))
        # Ručná kópia vedľa novšieho balíka z apt: ponúkne jej odstránenie.
        QTimer.singleShot(1500, lambda: WINDOWS and DuplicateInstall.offer(WINDOWS[0]))
        # Aktualizácia cez apt počas behu: raz za 15 minút pozrie verziu na disku (len pri viditeľnom okne).
        installed_check = QTimer(window)
        installed_check.timeout.connect(lambda: window.isVisible() and InstalledVersion.offer(window))
        installed_check.start(15 * 60 * 1000)
        # Pri prvom spustení (raz) ukáže Pomocné nástroje, ak niečo odporúčané chýba – ako na macOS.
        # Pred ním raz otázka o behu na pozadí (dialógy idú po sebe, nie cez seba).
        def first_launch() -> None:
            if WINDOWS:
                WINDOWS[0].ask_about_background_once()
                DependenciesDialog.check_at_first_launch(WINDOWS[0])
        QTimer.singleShot(1500, first_launch)
    # Len na kontrolu vzhľadu bez obrazovky: --screenshot <súbor.png> (napr. s QT_QPA_PLATFORM=offscreen).
    if "--screenshot" in sys.argv:
        target = sys.argv[sys.argv.index("--screenshot") + 1]

        def shoot() -> None:
            if window.left.loading or window.right.loading:
                QTimer.singleShot(200, shoot)
                return
            window.grab().save(target)
            app.quit()
        QTimer.singleShot(800, shoot)
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
