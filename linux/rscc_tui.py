"""rscc – dvojpanelové rozhranie v termináli (Textual). Spúšťa ho `rscc ui [ĽAVÝ [PRAVÝ]]` (rscc.py → run()).

Prenosy robí to isté jadro ako okno appky a príkazy rscc (`--headless … --json --control`), priečinky na serveri
vypisuje jadro (`--list-json`), nový priečinok, premenovanie a mazanie na serveri idú cez ssh tak ako v okne.
Obľúbené, porty a kľúče k serverom sa berú z appky (moduly rscc).

Bezpečnosť: názvy súborov a texty zo servera alebo z jadra sa zobrazujú ako čistý text (rich.text.Text, nikdy
ako markup Textualu/Rich) a s riadiacimi znakmi ako \\xNN – názov „[bold]…“ či „[link=…]“ nič nespraví.
Heslo pre ssh (SSH_ASKPASS = rscc --askpass) sa pýta tu v okne: askpass sa pripojí na 127.0.0.1 k tomuto
procesu s náhodným tokenom z prostredia; heslo nejde na disk ani priamo do terminálu.
"""
from __future__ import annotations

import fnmatch
import json
import os
import posixpath
import secrets as tokens
import shlex
import shutil
import socket
import stat
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from rich.text import Text
from textual import events, work
from textual.app import App, ComposeResult
from textual.binding import Binding
from textual.containers import Horizontal, Vertical, VerticalScroll
from textual.screen import ModalScreen
from textual.theme import Theme
from textual.widgets import Button, Checkbox, DataTable, Input, OptionList, ProgressBar, RadioButton, RadioSet, Static, TextArea
from textual.widgets.option_list import Option

core = None  # modul rscc (nastaví run)
import rsc_paths  # noqa: E402  prenosná verzia (leží vedľa; rscc ho importuje skôr, sys.path ho už má)

EN = {
    "Poslať do TV…": "Send to TV…",
    "Poslať do TV alebo projektora": "Send to TV or Projector",
    "Hľadám televízory a projektory v sieti…": "Looking for TVs and projectors on the network…",
    "Nájdené: %d": "Found: %d",
    "Nenašiel sa žiadny televízor ani projektor. Počítač aj zariadenie musia byť v tej istej sieti a firewall nesmie blokovať prichádzajúce spojenia. Podporované sú zariadenia s DLNA a Chromecast.":
        "No TV or projector was found. The computer and the device must be on the same network and the firewall must not block incoming connections. Devices with DLNA and Chromecast are supported.",
    "Previesť pre TV (ak súbor nejde prehrať)": "Convert for TV (if the file does not play)",
    "Hľadať znova (R)": "Search again (R)", "Poslať": "Send",
    "Na TV: %s": "On TV: %s", "Pripájam sa k zariadeniu…": "Connecting to the device…",
    "Skok na čas (mm:ss alebo h:mm:ss, Enter): ": "Jump to time (mm:ss or h:mm:ss, Enter): ",
    "Medzerník pauza · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- hlasitosť · m stlmiť · n/p ďalšie/predošlé · g skok na čas · s alebo q koniec":
        "Space pause · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- volume · m mute · n/p next/previous · g jump to time · s or q stop",
    "Do TV alebo projektora sa dajú poslať len súbory z tohto počítača – skopírujte ich najprv do lokálneho priečinka.":
        "Only files from this computer can be sent to a TV or projector – copy them to a local folder first.",
    "Nie je čo poslať – označte video, hudbu, obrázky alebo prezentáciu (PDF, PPTX, ODP).":
        "Nothing to send – select a video, music, pictures or a presentation (PDF, PPTX, ODP).",
    "Spustiť hneď popri ňom": "Start now alongside it",
    "Prenos zrušený – nič sa nezmenilo.": "Transfer cancelled – nothing changed.",
    "P pozastaviť / pokračovať · N spustiť hneď · - + posunúť vo fronte · Delete zrušiť · X vymazať dokončené · Esc": "P pause / resume · N start now · - + move in the queue · Delete cancel · X clear finished · Esc",
    "Už beží iný prenos – „%s“": "Another transfer is already running – “%s”",
    "Iný prenos práve zapisuje na to isté miesto": "Another transfer is writing to the same place",
    "„%s“ čaká vo fronte: iný prenos práve zapisuje na to isté miesto.": "“%s” is waiting in the queue: another transfer is writing to the same place.",
    "Do fronty – počká, kým skončí to, čo beží teraz": "Queue – waits until what is running now has finished",
    "Prenos je vo fronte – spustí sa, keď skončí to, čo beží teraz (Ctrl+T).": "The transfer is queued – it starts when what is running now has finished (Ctrl+T).",
    "beží: %d": "running: %d",
    "Názov": "Name",
    "Veľkosť": "Size",
    "Zmenené": "Modified",
    "Pomoc": "Help",
    "Obľúb.": "Favs",
    "Zobraz": "View",
    "Uprav": "Edit",
    "Kopír.": "Copy",
    "Presuň": "Move",
    "NovýPr": "MkDir",
    "Zmaž": "Delete",
    "Ponuka": "Menu",
    "Koniec": "Quit",
    "Načítava sa…": "Loading…",
    "%d položiek": "%d items",
    "vybraté: %d · %s": "selected: %d · %s",
    "vybraté: %d": "selected: %d",
    "voľné: %s": "free: %s",
    "Kopírovať %s do:": "Copy %s to:",
    "Presunúť %s do:": "Move %s to:",
    "%d položiek": "%d items",
    "Kopírovať": "Copy",
    "Presunúť": "Move",
    "Zrušiť": "Cancel",
    "Áno": "Yes",
    "Nie": "No",
    "OK": "OK",
    "Nový priečinok": "New folder",
    "Názov nového priečinka:": "Name of the new folder:",
    "Vytvoriť": "Create",
    "Premenovať": "Rename",
    "Nový názov:": "New name:",
    "Zmazať": "Delete",
    "Zmazať %s? Nedá sa to vrátiť.": "Delete %s? This cannot be undone.",
    "Obľúbené": "Favorites",
    "Žiadne obľúbené – pridáte ich v okne appky.": "No favorites – add them in the app window.",
    "Ponuka": "Menu",
    "Zrkadliť do druhého panela…": "Mirror to the other pane…",
    "Overiť voči druhému panelu": "Verify against the other pane",
    "Porovnať panely": "Compare panes",
    "Vymeniť panely": "Swap panes",
    "Rovnaký priečinok v druhom paneli": "Same folder in the other pane",
    "Skryté súbory: zobraziť / skryť": "Hidden files: show / hide",
    "Téma…": "Theme…",
    "Téma": "Theme",
    "Moderná tmavá": "Modern dark",
    "Klasická modrá (Norton / Volkov Commander)": "Classic blue (Norton / Volkov Commander)",
    "Zelený terminál": "Green terminal",
    "Jantárový terminál": "Amber terminal",
    "Obnoviť": "Refresh",
    "Spúšťať panely samotným rscc": "Open the panes with plain rscc",
    "Samotné rscc odteraz otvorí panely. Vypnúť: F9 → Spúšťať panely samotným rscc, alebo rscc ui --no-default.":
        "Plain rscc opens the panes from now on. To turn it off: F9 → Open the panes with plain rscc, or rscc ui --no-default.",
    "Samotné rscc teraz otvorí dva panely.": "Plain rscc now opens the two panes.",
    "Samotné rscc teraz vypíše prehľad príkazov (dva panely: rscc ui).":
        "Plain rscc now prints the overview of commands (two panes: rscc ui).",
    "Zrušiť prenos": "Cancel the transfer",
    "Ísť na cestu…": "Go to path…",
    "Cesta (aj server:/cesta alebo +obľúbená):": "Path (also server:/path or +favorite):",
    "Zrkadliť „%s“ do „%s“?": "Mirror “%s” to “%s”?",
    "Cieľ bude presnou kópiou zdroja: čo v cieli je a v zdroji nie, sa ZMAŽE.":
        "The destination becomes an exact copy: what is there and not in the source is DELETED.",
    "Zrkadliť": "Mirror",
    "Prenos už beží – počkajte, kým skončí, alebo ho zrušte (F9).":
        "A transfer is already running – wait for it or cancel it (F9).",
    "Nič nie je vybraté.": "Nothing is selected.",
    "Prenos": "Transfer",
    "Prenos sa ruší…": "Cancelling the transfer…",
    "Zrušené.": "Cancelled.",
    "Rozdiely (%d):": "Differences (%d):",
    "Žiadne rozdiely.": "No differences.",
    "Porovnanie": "Comparison",
    "Porovnáva sa…": "Comparing…",
    "Súbor je binárny – ukážka prvých bajtov:": "Binary file – the first bytes:",
    "Zobrazených je len prvých %s.": "Only the first %s are shown.",
    "Upraviť sa dá len súbor na tomto počítači.": "Only files on this computer can be edited.",
    "Chýba editor – nastavte premennú EDITOR (napr. nano).": "No editor found – set EDITOR (e.g. nano).",
    "Heslo": "Password",
    "Uložiť heslo do peňaženky systému": "Save the password in the system wallet",
    "Uložené heslo server neprijal.": "The server rejected the saved password.",
    "Neznámy server": "Unknown server",
    "Dôverovať": "Trust",
    "Nedôverovať": "Do not trust",
    "Neplatný názov servera": "Invalid server name",
    "Server neodpovedal včas.": "The server did not answer in time.",
    "Priečinok sa nedá otvoriť: %s": "Cannot open the folder: %s",
    "Názov nesmie obsahovať lomku.": "The name must not contain a slash.",
    "Pomocník": "Help",
    "Zavrieť": "Close",
    "Hotovo": "Done",
    "prípona": "extension",
    "filter: %s": "filter: %s",
    "Podľa mena": "By name",
    "Podľa prípony": "By extension",
    "Podľa dátumu zmeny": "By date modified",
    "Podľa veľkosti": "By size",
    "Triediť (opakovaním obrátiť poradie)": "Sort (choose again to reverse)",
    "Triediť…": "Sort…",
    "Filter": "Filter",
    "Filter…": "Filter…",
    "Zobraziť len súbory podľa masky (napr. *.jpg *.png; prázdne = všetko):":
        "Show only files matching a mask (e.g. *.jpg *.png; empty = everything):",
    "Len vyskúšať nanečisto (nič sa neprenesie)": "Dry run only (nothing is transferred)",
    "Neoverovať obsah kontrolnými súčtami (rýchlejšie)": "Do not verify with checksums (faster)",
    "Prepísať len staršie súbory v cieli": "Overwrite only older files in the destination",
    "Preskočiť súbory, ktoré v cieli už sú": "Skip files that already exist in the destination",
    "Kompresia pri prenose (pomalé siete)": "Compress during transfer (slow networks)",
    "Obmedziť rýchlosť (MB/s):": "Limit speed (MB/s):",
    "bez obmedzenia": "no limit",
    "Vynechať (napr. *.tmp .DS_Store):": "Exclude (e.g. *.tmp .DS_Store):",
    "Rýchlosť musí byť číslo v MB/s.": "The speed must be a number in MB/s.",
    "nanečisto": "dry run",
    "Prenosy": "Transfers",
    "Prenosy…": "Transfers…",
    "Stav": "State",
    "Priebeh": "Progress",
    "⏳ čaká": "⏳ waiting",
    "▶ beží": "▶ running",
    "✓ hotovo": "✓ done",
    "✗ chyba": "✗ failed",
    "■ zrušené": "■ cancelled",
    "⏸ pozastavené": "⏸ paused",
    "P pozastaviť / pokračovať · Delete zrušiť · X vymazať dokončené · Esc zavrieť":
        "P pause / resume · Delete cancel · X clear finished · Esc close",
    "Prenos je vo fronte – spustí sa po tom, ktorý práve beží (Ctrl+T).":
        "The transfer is queued – it starts after the one that is running (Ctrl+T).",
    "vo fronte: %d": "queued: %d",
    "Overiť": "Verify",
    "Veľkosť priečinkov": "Folder sizes",
    "Počíta sa veľkosť…": "Calculating the size…",
    "Kontrolné súčty…": "Checksums…",
    "Kontrolné súčty": "Checksums",
    "Vyberte súbory (priečinky sa nepočítajú).": "Select files (folders are not included).",
    "Počítajú sa kontrolné súčty…": "Calculating checksums…",
    "Chyba: %s": "Error: %s",
    "Ukončiť": "Quit",
    "Archív je len na čítanie – položky z neho skopírujete von cez F5.": "Archives are read-only – copy items out with F5.",
    "Rozbaľuje sa…": "Extracting…",
    "Kontrolujem spojenie servera %s so serverom %s…": "Checking the connection of server %s to server %s…",
    "Server %s sa na server %s neprihlási": "Server %s cannot log in to server %s",
    "Nastaviť prístup": "Set up access",
    "Preniesť cez tento počítač": "Transfer through this computer",
    "Nastavujem prístup…": "Setting up access…",
    "Súbory prejdú cez tento počítač: najprv zo servera %s sem a potom na server %s.": "The files will pass through this computer: first from server %s to here, then to server %s.",
    "Nastavenie prístupu nevyšlo": "Setting up access failed",
    "Spojenie medzi servermi nejde": "The connection between the servers does not work",
    "Kontrola spojenia medzi servermi nevrátila výsledok.": "The check of the connection between the servers returned no result.",
    "Medzi dvoma servermi sa porovnávať nedá.": "Two servers cannot be compared with each other.",
    "Porovnanie zlyhalo.": "The comparison failed.",
    "Rozdielov: %d vľavo, %d vpravo · Ctrl+D označí rozdiely v aktívnom paneli, F5 ich prenesie.":
        "Differences: %d on the left, %d on the right · Ctrl+D selects them in the active pane, F5 transfers them.",
    "Najprv porovnajte panely (F9 → Porovnať panely).": "Compare the panes first (F9 → Compare panes).",
    "Označiť rozdiely (Ctrl+D)": "Select differences (Ctrl+D)",
    "Uložené úlohy…": "Saved jobs…",
    "Uložené úlohy": "Saved jobs",
    "Rozbaliť do druhého panela": "Extract to the other pane",
    "Zbaliť do ZIP…": "Compress to ZIP…",
    "Zbaliť do ZIP": "Compress to ZIP",
    "Príkazový riadok tu (Ctrl+O)": "Command line here (Ctrl+O)",
    "Príkazový riadok v %s – späť do panelov: exit": "Command line in %s – back to the panes: exit",
    "Zdroj úlohy sa nenašiel: %s": "The job's source was not found: %s",
    "Spustiť úlohu „%s“?": "Run the job “%s”?",
    "Spustiť": "Run",
    "Žiadne uložené úlohy – uložíte ich v okne appky (Úlohy → Uložiť ako úlohu).":
        "No saved jobs – save them in the app window (Jobs → Save as Job).",
    "Postavte kurzor na archív (zip, tar, 7z …) alebo otvorte archív a označte v ňom položky.":
        "Put the cursor on an archive (zip, tar, 7z …) or open an archive and select items in it.",
    "Rozbaliť": "Extract",
    "Zbaliť sa dajú súbory na tomto počítači do priečinka na tomto počítači.":
        "Only files on this computer can be compressed, into a folder on this computer.",
    "Názov archívu v druhom paneli:": "Name of the archive in the other pane:",
    "Zbaliť": "Compress",
    "Balí sa…": "Compressing…",
    "Archív %s už existuje.": "The archive %s already exists.",
    "Zbalené: %s": "Compressed: %s",
    "Hromadné premenovanie… (Ctrl+N)": "Rename several… (Ctrl+N)",
    "Hromadné premenovanie (%d)": "Rename several (%d)",
    "Hľadať duplikáty…": "Find duplicates…",
    "Informácie (Alt+Enter)": "Information (Alt+Enter)", "Označené položky": "Selected items", "Priečinok": "Folder",
    "%s bajtov": "%s bytes", "počítam…": "counting…", "%s súborov, %s priečinkov": "%s files, %s folders",
    "%s neprečítaných": "%s unreadable", "mono": "mono", "stereo": "stereo", "Odkaz → %s": "Link → %s", "Odkaz": "Link",
    "Cesta": "Path", "Typ": "Kind", "Vytvorené": "Created", "Naposledy otvorené": "Last opened", "Práva": "Permissions",
    "Vlastník": "Owner", "Atribúty": "Attributes", "Odkaz na": "Link to", "Disk": "Disk", "Dĺžka": "Duration",
    "Video": "Video", "Zvuk": "Audio", "Titulky": "Subtitles", "Video a zvuk": "Video and audio", "Rozmery": "Dimensions",
    "Odfotené": "Taken", "Počet položiek": "Number of items", "Len na čítanie": "Read-only", "Skrytý": "Hidden",
    "Systémový": "System", "voľných %s z %s": "%s free of %s",
    "podrobnosti ukáže ffprobe (súčasť ffmpeg)": "ffprobe (part of ffmpeg) will show the details",
    "Maska:": "Mask:",
    "Nahradiť:": "Replace:",
    "[N] = pôvodný názov, [C] = počítadlo": "[N] = original name, [C] = counter",
    "text, ktorý sa má v názve nahradiť": "text to replace in the name",
    "čím (prázdne = odstrániť)": "with (empty = remove)",
    "Regulárny výraz": "Regular expression",
    "Počítadlo od:": "Counter from:",
    "Číslic:": "Digits:",
    "malé písmená": "lower case",
    "VEĽKÉ PÍSMENÁ": "UPPER CASE",
    "Teraz": "Now",
    "Nový názov": "New name",
    "Premenovať": "Rename",
    "Neplatný regulárny výraz.": "Invalid regular expression.",
    "Niektorý nový názov je prázdny alebo obsahuje lomku.": "A new name is empty or contains a slash.",
    "Dve položky by dostali rovnaký názov.": "Two items would get the same name.",
    "Položka s názvom %s už v priečinku je.": "An item named %s is already in the folder.",
    "Premenovanie sa nedokončilo: %s": "Renaming did not finish: %s",
    "Duplikáty sa hľadajú v priečinku na tomto počítači.": "Duplicates are searched in a folder on this computer.",
    "Hľadajú sa duplikáty…": "Searching for duplicates…",
    "Žiadne duplikáty.": "No duplicates.",
    "Duplikáty v %s: %d skupín, zbytočne %s": "Duplicates in %s: %d groups, %s wasted",
    "Skupina": "Group",
    "Obľúbené · Delete odoberie · F9 → Pridať do obľúbených": "Favorites · Delete removes · F9 → Add to favorites",
    "Žiadne obľúbené – pridáte ich cez F9 → Pridať do obľúbených, alebo rscc fav add.":
        "No favorites – add them with F9 → Add to favorites, or rscc fav add.",
    "Odobrať z obľúbených": "Remove from favorites",
    "Odobrať": "Remove",
    "Pridané do obľúbených: +%s": "Added to favorites: +%s",
    "Už je medzi obľúbenými: +%s": "Already a favorite: +%s",
    "Pridať do obľúbených": "Add to favorites",
    "Meno pre %s (v príkazoch +meno):": "Name for %s (+name in commands):",
    "Pridať": "Add",
    "Pridať tento priečinok do obľúbených…": "Add this folder to favorites…",
    "medzitým sa zmenil, nezmazaný": "changed in the meantime, not deleted",
    "Súbor": "File",
    "Medzera označiť · A v každej skupine všetky okrem prvého · Delete zmazať označené · Esc zavrieť":
        "Space mark · A all but the first in each group · Delete delete marked · Esc close",
    "V niektorej skupine sú označené všetky kópie – jedna musí ostať.": "All copies in a group are marked – one has to stay.",
    "Zmazať označené duplikáty (%d)? Nedá sa to vrátiť.": "Delete the marked duplicates (%d)? This cannot be undone.",
    "Očíslovať podľa poradia": "Number in order",
    "Pridať text pred názov": "Add text before the name",
    "Pridať text za názov": "Add text after the name",
    "Odstrániť alebo nahradiť časť názvu": "Remove or replace part of the name",
    "Podčiarkovníky a bodky na medzery": "Underscores and dots to spaces",
    "Nechať z názvu len číslo": "Keep only the number",
    "Doplniť nulu pred jednociferné číslo": "Pad single digits with a zero",
    "Všetko malými písmenami": "All lower case",
    "Prenosy ešte bežia alebo čakajú (%d). Ukončiť a zrušiť ich?": "Transfers are still running or waiting (%d). Quit and cancel them?",
    "Stiahnuť": "Get",
    "Odoslať": "Send",
    "Zisťujem rýchlosť linky…": "Detecting the line speed…",
    "Zadajte adresu zariadenia, napr. 192.168.1.1.": "Enter the device's address, e.g. 192.168.1.1.",
    "Zadajte názov súboru v zariadení.": "Enter the file name on the device.",
    "Sťahujem…": "Downloading…",
    "Odosielam…": "Sending…",
    "TFTP – zariadenie v sieti…": "TFTP – Network Device…",
    "Sériová konzola…": "Serial Console…",
    "TFTP a sériová konzola pracujú s priečinkom na tomto počítači – otvorte ho v paneli.": "TFTP and the serial console work with a folder on this computer – open one in the pane.",
    "Nenašiel sa žiadny USB sériový kábel. Pripojte konzolový kábel (USB) a skúste znova.": "No USB serial cable was found. Connect the console cable (USB) and try again.",
    "Stiahnuť súbor zo zariadenia (inak odoslať označený súbor)": "Download a file from the device (otherwise send the selected file)",
    "Uloží sa do: %s": "Will save to: %s",
    "Odošle sa: %s": "Will send: %s",
    "Port je číslo od 1 do 65535.": "The port is a number from 1 to 65535.",
    "Označte v paneli súbor, ktorý sa má odoslať.": "Select the file to send in the pane.",
    "✓ Odoslané.": "✓ Sent.",
    "Zaznamenať reláciu do súboru v priečinku panela": "Log the session to a file in the pane’s folder",
    "Chýba program na sériovú konzolu. Nainštalujte PuTTY (winget install PuTTY.PuTTY).": "A serial console program is missing. Install PuTTY (winget install PuTTY.PuTTY).",
    "Chýba program na sériovú konzolu. Nainštalujte napr. tio: sudo apt install tio (alebo picocom, minicom, screen).": "A serial console program is missing. Install e.g. tio: sudo apt install tio (or picocom, minicom, screen).",
    "Sériová konzola %s, %d b/s – späť do panelov: ukončite konzolu.": "Serial console %s, %d bps – to return to the panes, quit the console.",
    "TFTP – zariadenie v sieti": "TFTP – Network Device",
    "Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.": "For uploading firmware or a configuration to a switch, router, phone etc. and downloading a file from it. TFTP has no password and no encryption – use it only on your local network.",
    "V priečinku je podpriečinok s menom „%s“ – zvoľte iný názov.": "There is a subfolder named “%s” in the folder – choose another name.",
    "Prepísať ho súborom zo zariadenia?": "Replace it with the file from the device?",
    "Prepísať": "Overwrite",
    "✓ Stiahnuté do „%s“.": "✓ Saved to “%s”.",
    "Sériová konzola": "Serial Console",
    "Kábel:": "Cable:",
    "Rýchlosť:": "Speed:",
    "Otvoriť konzolu": "Open Console",
    "Záznam: %s": "Log: %s",
    "Zariadenie:": "Device:",
    "Port:": "Port:",
    "Názov v zariadení:": "Name on the device:",
    "napr. firmware.bin": "e.g. firmware.bin",
    "„%s“ už v priečinku je": "“%s” Is Already in the Folder",
    "Zistiť automaticky": "Detect automatically",
    "súbor sa nenašiel": "file not found",
    "prístup odmietnutý": "access denied",
    "zariadeniu došlo miesto": "the device is out of space",
    "súbor už existuje": "the file already exists",
    "Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall.": "The device does not answer. Check the address, that a TFTP server runs on it (UDP port 69) and that no firewall blocks it.",
    "USB sériový port": "USB serial port",
    "K portu nemáte prístup. Pridajte sa do skupiny %s a znova sa prihláste:\n\nsudo usermod -aG %s $USER": "You have no access to the port. Add yourself to the %s group and log in again:\n\nsudo usermod -aG %s $USER",
    "Súbor je pre TFTP priveľký.": "The file is too large for TFTP.",
    "konzola": "console",
    "Prenos bol zrušený.": "The transfer was cancelled.",
    "Súbor sa nedá prečítať.": "The file cannot be read.",
    "Port používa iný program (napr. už otvorená konzola).": "Another program is using the port (for example a console that is already open).",
    "Koniec: Ctrl-T, potom Q. Break (napr. obnova hesla): Ctrl-T, potom B.": "Quit: Ctrl-T, then Q. Break (e.g. password recovery): Ctrl-T, then B.",
    "Koniec: Ctrl-A, potom Ctrl-X. Break (napr. obnova hesla): Ctrl-A, potom Ctrl-\\.": "Quit: Ctrl-A, then Ctrl-X. Break (e.g. password recovery): Ctrl-A, then Ctrl-\\.",
    "Koniec: Ctrl-A, potom X. Break (napr. obnova hesla): Ctrl-A, potom F.": "Quit: Ctrl-A, then X. Break (e.g. password recovery): Ctrl-A, then F.",
    "Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.": "Quit: Ctrl-A, then K and Y. Break (e.g. password recovery): Ctrl-A, then B.",
    "Break (napr. obnova hesla): pravý klik na titulok okna PuTTY → Special Command → Break.": "Break (e.g. password recovery): right-click the PuTTY title bar → Special Command → Break.",
    "Súbor sa nedá zapísať.": "The file cannot be written.",
    "Adresa „%s“ sa nenašla.": "The address “%s” was not found.",
    "Zariadenie odmietlo prenos: %s": "The device refused the transfer: %s",
    "Sériový port": "Serial port",
    "V zozname výsledkov to nejde – ⌫ vráti panel do priečinka.": "Not possible in a list of results – ⌫ takes the pane back to the folder.",
    "Hľadať súbory": "Find Files",
    "Hľadať súbory… (Alt+F7)": "Find Files… (Alt+F7)",
    "Názov (masky, napr. *.jpg *.png):": "Name (masks, e.g. *.jpg *.png):",
    "Obsahuje text (nepovinné):": "Contains text (optional):",
    "Aj v podpriečinkoch": "Also in subfolders",
    "Hľadať": "Find",
    "P všetky do panela": "P all to the pane",
    "Duplikáty": "Duplicates",
    "Hľadá sa…": "Searching…",
    "Hľadanie zlyhalo: %s": "Search failed: %s",
    "Nič sa nenašlo.": "Nothing found.",
    "Hľadanie: %s": "Search: %s",
    "Zobrazilo sa prvých %d nájdených.": "Showing the first %d found.",
    "Do zoznamu výsledkov sa kopírovať nedá": "You cannot copy into a list of results",
    "V druhom paneli otvorte priečinok, kam sa má kopírovať.": "Open the destination folder in the other pane.",
    "V zozname výsledkov sa priečinok vytvoriť nedá": "You cannot create a folder in a list of results",
    "Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo.": "Press ⌫ to go back to the folder that was searched.",
    "Viac položiek má rovnaký názov": "Several items have the same name",
    "„%s“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.": "“%s” is selected more than once (from different folders). They cannot go into one folder at once – one would overwrite the other. Select only one of them.",
    "Hromadné premenovanie funguje v priečinku": "Batch rename works in a folder",
    "výsledky – ⌫ späť do priečinka": "results – ⌫ back to the folder",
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
    "do Koša sa nedá presunúť": "cannot be moved to the Trash",
    "F8 ponúkne aj „Prepísať a zmazať“.": "F8 will also offer “Overwrite and Delete”.",
    "F8 už neponúkne „Prepísať a zmazať“.": "F8 will no longer offer “Overwrite and Delete”.",
    "Pri mazaní ponúkať aj „Prepísať a zmazať“": "When deleting, also offer “Overwrite and Delete”",
    "priečinok sa medzitým zmenil – vynechané": "the folder changed in the meantime – skipped",
    "%s: súbor v cloude alebo zvláštny súbor Windows – vynechaný": "%s: cloud-only or special Windows file – skipped",
    "%s: celý disk, domovský priečinok ani systémový priečinok sa takto nemaže": "%s: a whole disk, the home folder or a system folder is not deleted this way",
    "Prepísať a zmazať: „%s“": "Overwrite and Delete: “%s”",
    "Prepísať a zmazať: položky (%d)": "Overwrite and Delete: Items (%d)",
    "Prepisovanie beží – priebeh v Prenosoch (Ctrl+T).": "Overwriting is running – progress is in Transfers (Ctrl+T).",
    "▶ prepisujem": "▶ overwriting",
    "Prepisovanie ešte beží": "Overwriting Is Still Running",
    "Ak appku ukončíte teraz, súbor, ktorý sa práve prepisuje, ostane poškodený a ostatné položky sa nezmažú.": "If you quit the app now, the file being overwritten will stay damaged and the other items will not be deleted.",
    "Zrušiť a ukončiť": "Cancel and Quit",
    "Počkať": "Wait",
    "nie je to obyčajný súbor": "not a regular file",
    "Všetky dáta na zariadení zmiznú nenávratne – aj skryté a už zmazané súbory. Celé zariadenie sa prepíše nulami a potom sa znova naformátuje.": "All data on the device will be gone for good – hidden and already deleted files too. The whole device is overwritten with zeros and then formatted again.",
    "Kľúče a karty majú vlastný radič, ktorý časť pamäte skrýva (rezerva, opotrebované bunky). Prepísanie celého zariadenia spoľahlivo zabráni obnove bežnými nástrojmi (PhotoRec, Recuva…), ale nie laboratórnemu čítaniu čipov. Pre citlivé dáta používajte šifrovaný kľúč, alebo kľúč fyzicky zničte.": "Sticks and cards have their own controller that hides part of the memory (spare area, worn cells). Overwriting the whole device reliably stops recovery with ordinary tools (PhotoRec, Recuva…), but not reading the chips in a laboratory. For sensitive data use an encrypted stick, or destroy the stick physically.",
    "Kľúče, karty a SSD disky majú vlastný radič, ktorý časť pamäte skrýva (rezerva, opotrebované bunky). Prepísanie celého zariadenia spoľahlivo zabráni obnove bežnými nástrojmi (PhotoRec, Recuva…), ale nie laboratórnemu čítaniu čipov. Pre citlivé dáta používajte šifrovaný kľúč, alebo kľúč fyzicky zničte.": "Sticks, cards and SSD drives have their own controller that hides part of the memory (spare area, worn cells). Overwriting the whole device reliably stops recovery with ordinary tools (PhotoRec, Recuva…), but not reading the chips in a laboratory. For sensitive data use an encrypted stick, or destroy the stick physically.",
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
    "Čakám na povolenie Windowsu – v jeho okne kliknite Áno („Windows PowerShell“ je krok Rsync Commandera).": "Waiting for Windows permission – click Yes in its window (“Windows PowerShell” is a step of Rsync Commander).",
    "Povolenie správcu sa neudelilo. Nič sa nezmazalo.": "Administrator permission was not granted. Nothing was erased.",
    "Na tomto Macu to treba spustiť z okna aplikácie (Nástroje → Vymazať celý USB kľúč alebo kartu…), kde sa dá zadať heslo správcu.": "On this Mac run it from the app window (Tools → Erase a Whole USB Stick or Card…), where the administrator password can be entered.",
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
    "Počkajte, kým skončí prebiehajúci prenos.": "Wait until the running transfer finishes.",
    "Pokračovať": "Continue",
    "Prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.": "The device is still being overwritten – no partition was created. Do not unplug it; wait, then format it again.",
    "Nepodarilo sa zistiť, či prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.": "Could not tell whether the device is still being overwritten – no partition was created. Do not unplug it; wait, then format it again.",
    "Zariadenie sa nepodarilo pripraviť na vymazanie (povýšený skript zlyhal). Nič sa nezmazalo.": "The device could not be prepared for erasing (the elevated script failed). Nothing was erased.",
    "Po prepísaní sa nepodarilo overiť, že je zariadenie vynulované – nepovažujte ho za vymazané ani za použiteľné. Naformátujte ho znova.": "After overwriting, it could not be verified that the device is zeroed – do not treat it as erased or usable. Format it again.",
    "Zariadenie sa prepísalo, ale oddiel sa nepodarilo vytvoriť alebo naformátovať – naformátujte ho znova.": "The device was overwritten, but the partition could not be created or formatted – format it again.",
    "Pomocný povýšený príkaz sa nepodarilo spustiť. Nič sa nezmazalo.": "The elevated helper command could not be started. Nothing was erased.",
    "Vymazanie sa zrušilo. Zariadenie je teraz nepoužiteľné, kým ho znova nenaformátujete.": "The erase was cancelled. The device is unusable now until you format it again.",
    "Zariadenie je naformátované.": "The device is formatted.",
    "Pozor: zariadenie nemá sériové číslo, takže sa pred zápisom nedá jednoznačne overiť – skontrolujte, že je pripojené len toto jedno zariadenie.": "Warning: the device has no serial number, so it cannot be verified unambiguously before writing – make sure only this one device is connected.",
    "Zrušenie sa nepodarilo potvrdiť – formátovanie zariadenia ešte môže bežať. Zariadenie nevyťahujte; kým ho znova nenaformátujete, je nepoužiteľné.": "The cancellation could not be confirmed – formatting the device may still be running. Do not unplug the device; it is unusable until you format it again.",
    "Ak vymazanie uprostred zrušíte, zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete.": "If you cancel in the middle of the erase, the device stays unusable until you format it again.",
    "Hotovo. Zariadenie je prázdne a naformátované ako %s.": "Done. The device is empty and formatted as %s.",
    "Zariadenie sa medzitým zmenilo (iné zariadenie, sériové číslo alebo veľkosť). Nič sa nezmazalo.": "The device has changed in the meantime (another device, serial number or size). Nothing was erased.",
    "Zariadenie už nie je vhodné na vymazanie (systémový disk, disk s touto aplikáciou, chránený proti zápisu alebo nie je USB/SD). Nič sa nezmazalo.": "The device is no longer suitable for erasing (system disk, disk holding this application, write-protected, or not USB/SD). Nothing was erased.",
    "Vymazanie tabuľky oddielov zlyhalo (diskpart). Zariadenie môže byť v nedokončenom stave – nepovažujte ho za použiteľné. Naformátujte ho znova.": "Erasing the partition table failed (diskpart). The device may be in an unfinished state – do not consider it usable. Format it again.",
    "Po vymazaní tabuľky oddielov sa nepodarilo overiť, že je zariadenie bez oddielov – nepovažujte ho za vymazané. Naformátujte ho znova.": "After erasing the partition table, it could not be verified that the device has no partitions – do not consider it erased. Format it again.",
    "Tabuľka oddielov sa vymazala, ale oddiel sa nepodarilo vytvoriť alebo naformátovať – naformátujte zariadenie znova.": "The partition table was erased, but the partition could not be created or formatted – format the device again.",
    "Len naformátovať (rýchle)": "Format only (quick)",
    "Prepísať celé zariadenie a naformátovať (pomalé)": "Overwrite the whole device and format (slow)",
    "Všetky oddiely a súbory na zariadení zmiznú – vytvorí sa nová tabuľka oddielov s jedným prázdnym oddielom.": "All partitions and files on the device will disappear – a new partition table with one empty partition will be created.",
    "Vytvorí sa nový prázdny súborový systém. Pôvodné dáta sa obnovovacími nástrojmi dajú získať späť.": "A new empty file system will be created. The original data can be recovered with recovery tools.",
    "Ak formátovanie uprostred zrušíte, zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete.": "If you cancel the formatting in the middle, the device stays unusable until you format it again.",
    "Hotovo. Zariadenie je prázdne a naformátované ako %s „%s“.": "Done. The device is empty and formatted as %s “%s”.",
    "Na tomto Macu to treba spustiť z okna aplikácie (Nástroje → Vymazať USB kľúč, kartu alebo externý disk…), kde sa dá zadať heslo správcu.": "On this Mac run it from the app window (Tools → Erase a USB Stick, Card or External Disk…), where the administrator password can be entered.",
    "Zariadenie sa medzitým zmenilo alebo zmizlo (iné zariadenie, sériové číslo alebo veľkosť). Nič sa nezmazalo.": "The device has changed or disappeared in the meantime (another device, serial number or size). Nothing was erased.",
    "Celé zariadenie sa na macOS maže v okne aplikácie (Nástroje → Vymazať USB kľúč, kartu alebo externý disk…).": "On macOS the whole device is erased in the app window (Tools → Erase a USB Stick, Card or External Disk…).",
    "Neznámy spôsob vymazania „%s“ (overwrite alebo format).": "Unknown erase method “%s” (overwrite or format).",
    "Nepodarilo sa zistiť, kde je stránkovací súbor Windowsu.": "Could not find out where the Windows page file is.",
    "Formátovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.": "The device is still being formatted – no partition was created. Do not unplug it; wait, then format it again.",
    "Toto je veľké zariadenie (%s) – skontrolujte, že je to naozaj to, čo chcete vymazať.": "This is a large device (%s) – check that it is really what you want to erase.",
    "Formátovanie zlyhalo: %s": "Formatting failed: %s",
    "Nepodarilo sa zistiť, či formátovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.": "Could not tell whether the device is still being formatted – no partition was created. Do not unplug it; wait, then format it again.",
    "Vymazať USB kľúč, kartu alebo externý disk": "Erase a USB Stick, Card or External Disk",
    "Spôsob:": "Method:",
    "Zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete.": "The device stays unusable until you format it again.",
    "Nenašiel sa žiadny USB kľúč, karta ani externý disk, ktoré by sa dali vymazať.": "No USB stick, card or external disk that could be erased was found.",
    "formát exFAT po vymazaní zariadenia": "exFAT format after erasing the device",
    "formát FAT32 po vymazaní zariadenia": "FAT32 format after erasing the device",
    "Použitie: rscc wipe-device [ZARIADENIE] [--fs exfat|fat32] [--name MENO] [--method format|overwrite] [-y]": "Usage: rscc wipe-device [DEVICE] [--fs exfat|fat32] [--name NAME] [--method format|overwrite] [-y]",
    "--method: treba format alebo overwrite.": "--method: needs format or overwrite.",
    "Vymazať: rscc wipe-device ZARIADENIE [--fs exfat|fat32] [--name MENO] [--method format|overwrite]": "Erase: rscc wipe-device DEVICE [--fs exfat|fat32] [--name NAME] [--method format|overwrite]",
    "Vymazať USB kľúč, kartu alebo externý disk…": "Erase a USB Stick, Card or External Disk…",
    "Zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete: Nástroje → %s → %s.": "The device stays unusable until you format it again: Tools → %s → %s.",
    "Zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete: Ponuka (F9) → %s → %s.": "The device stays unusable until you format it again: Menu (F9) → %s → %s.",
    "Zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete: rscc wipe-device ZARIADENIE --method format.": "The device stays unusable until you format it again: rscc wipe-device DEVICE --method format.",
    "Zrušenie sa nepodarilo potvrdiť – formátovanie zariadenia ešte môže bežať. Zariadenie nevyťahujte.": "The cancellation could not be confirmed – formatting the device may still be running. Do not unplug the device.",
    "Zrušenie sa nepodarilo potvrdiť – prepisovanie zariadenia ešte môže bežať. Zariadenie nevyťahujte.": "The cancellation could not be confirmed – the device may still be being overwritten. Do not unplug it.",
    "Vymazanie sa zrušilo.": "The erase was cancelled.",
    "Ak formátovanie uprostred zrušíte, zariadenie ostane bez použiteľného oddielu.": "If you cancel the formatting in the middle, the device is left without a usable partition.",
    "Ak vymazanie uprostred zrušíte, zariadenie ostane čiastočne prepísané a bez použiteľného oddielu.": "If you cancel the erase in the middle, the device is left partly overwritten and without a usable partition.",
    "Nepodarilo sa zistiť, či formátovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte.": "Could not tell whether the device is still being formatted – no partition was created. Do not unplug it; wait.",
    "Nepodarilo sa zistiť, či prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte.": "Could not tell whether the device is still being overwritten – no partition was created. Do not unplug it; wait.",
    "Formátovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte.": "The device is still being formatted – no partition was created. Do not unplug it; wait.",
    "Prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte.": "The device is still being overwritten – no partition was created. Do not unplug it; wait.",
    "Vymazanie tabuľky oddielov zlyhalo (diskpart). Zariadenie môže byť v nedokončenom stave.": "Erasing the partition table failed (diskpart). The device may be in an unfinished state.",
    "Prepísanie celého zariadenia zlyhalo (diskpart). Zariadenie môže byť čiastočne vymazané.": "Overwriting the whole device failed (diskpart). The device may be partly erased.",
    "Po vymazaní tabuľky oddielov sa nepodarilo overiť, že je zariadenie bez oddielov – nepovažujte ho za vymazané.": "After erasing the partition table, it could not be verified that the device has no partitions – do not consider it erased.",
    "Po prepísaní sa nepodarilo overiť, že je zariadenie prázdne (bez oddielov) – nepovažujte ho za vymazané.": "After overwriting, it could not be verified that the device is empty (no partitions) – do not consider it erased.",
    "Po prepísaní sa nepodarilo overiť, že je zariadenie vynulované – nepovažujte ho za vymazané.": "After overwriting, it could not be verified that the device is zeroed – do not consider it erased.",
    "Tabuľka oddielov sa vymazala, ale oddiel sa nepodarilo vytvoriť alebo naformátovať.": "The partition table was erased, but the partition could not be created or formatted.",
    "Zariadenie sa prepísalo, ale oddiel sa nepodarilo vytvoriť alebo naformátovať.": "The device was overwritten, but the partition could not be created or formatted.",
    "Nepodarilo sa zistiť, či vymazávanie ešte beží – môže stále bežať. Zariadenie nevyťahujte; počkajte.": "Could not tell whether the erasing is still running – it may still be running. Do not unplug the device; wait.",
    "Čaká sa na macOS; ďalšie Ctrl+C čakanie ukončí – zariadenie potom ostane nenaformátované.": "Waiting for macOS; another Ctrl+C ends the wait – the device then stays unformatted.",
    "Prestať čakať – zariadenie ostane nenaformátované a bude treba ho znova naformátovať": "Stop waiting – the device will stay unformatted and you will have to format it again",
    "Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nezmenilo. Vyberte ho znova.": "The device has changed or was disconnected in the meantime – nothing was changed. Select it again.",
    "Meno nesmie byť prázdne.": "The name must not be empty.",
    "Meno nesmie začínať pomlčkou.": "The name must not start with a hyphen.",
    "Meno: najviac %d znakov – písmená bez diakritiky, číslice, medzera, _ a -.": "Name: at most %d characters – letters without diacritics, digits, space, _ and -.",
    "Meno: najviac 11 bajtov (písmeno s diakritikou má 2), bez lomítok, dvojbodky, úvodzoviek a znakov * ? < > |.": "Name: at most 11 bytes (a letter with a diacritic takes 2), no slashes, colons, quotation marks or the characters * ? < > |.",
    "Meno: najviac %d znakov, bez lomítok, dvojbodky, úvodzoviek a znakov * ? < > |.": "Name: at most %d characters, no slashes, colons, quotation marks or the characters * ? < > |.",
    "Meno: najviac %d bajtov (písmeno s diakritikou má 2), bez lomítka.": "Name: at most %d bytes (a letter with a diacritic takes 2), no slash.",
    "Meno: najviac 12 bajtov, bez medzier a lomítok.": "Name: at most 12 bytes, no spaces or slashes.",
    "Meno: najviac 255 bajtov, bez „/“ a „:“, nesmie začínať bodkou.": "Name: at most 255 bytes, no “/” or “:”, must not start with a dot.",
    "Súborový systém sa tu premenovať nedá.": "This file system cannot be renamed here.",
    "Zväzok je zamknutý (šifrovaný) – najprv ho odomknite.": "The volume is locked (encrypted) – unlock it first.",
    "Súborový systém „%s“ sa tu premenovať nedá.": "A “%s” file system cannot be renamed here.",
    "Zariadenie je len na čítanie (prepínač zámku na karte?).": "The device is read-only (lock switch on the card?).",
    "Zväzok nie je pripojený – pripojte ho a skúste znova.": "The volume is not mounted – mount it and try again.",
    "Jadro Rsync Commandera sa nenašlo.": "The Rsync Commander engine was not found.",
    "Na premenovanie súborového systému %s chýba nástroj. Nainštalujte balík %s a skúste znova.": "A tool for renaming the %s file system is missing. Install the package %s and try again.",
    "Systém nepovolil premenovanie tohto zväzku (chýba oprávnenie).": "The system did not allow renaming this volume (permission missing).",
    "Premenovanie sa nepodarilo.": "Renaming failed.",
    "Na premenovanie treba UDisks2 (služba udisks2 a príkaz gdbus). Nainštalujte balík udisks2 a skúste znova.": "Renaming needs UDisks2 (the udisks2 service and the gdbus command). Install the udisks2 package and try again.",
    "Zväzok sa nepodarilo odpojiť (%s) – zatvorte súbory a programy, ktoré ho používajú, a skúste znova. Nič sa nezmenilo.": "The volume could not be unmounted (%s) – close the files and programs that are using it and try again. Nothing was changed.",
    "Premenovanie sa nepodarilo: %s": "Renaming failed: %s",
    "Zväzok je znova pripojený.": "The volume is mounted again.",
    "Zväzok sa nepodarilo znova pripojiť (%s) – pripojte ho ručne.": "The volume could not be mounted again (%s) – mount it manually.",
    "Premenované na „%s“, ale zväzok sa znova nepripojil (%s). Pripojte ho ručne.": "Renamed to “%s”, but the volume was not mounted again (%s). Mount it manually.",
    "Windows nepovolil premenovanie tohto zväzku (chýbajú práva správcu). Spustite Rsync Commander ako správca a skúste znova.": "Windows did not allow renaming this volume (administrator rights are missing). Run Rsync Commander as administrator and try again.",
    "kód chyby Windowsu %d": "Windows error code %d",
    "Premenované na „%s“.": "Renamed to “%s”.",
    "Použitie: rscc label-device [ZVÄZOK] [MENO]": "Usage: rscc label-device [VOLUME] [NAME]",
    "Na zariadení sa nenašiel žiadny zväzok": "No volume found on the device",
    "Zariadenie môže byť prázdne, zašifrované alebo v tvare, ktorý tento systém nevie prečítať. Ak je prázdne, naformátujte ho príkazom Vymazať USB kľúč, kartu alebo externý disk… a zvoľte príkaz znova.": "The device may be empty, encrypted or in a format this system cannot read. If it is empty, format it with Erase a USB Stick, Card or External Disk… and choose the command again.",
    "Žiadny zväzok (prázdne, zašifrované alebo nečitateľné).": "No volume (empty, encrypted or unreadable).",
    "Nenašiel sa žiadny zväzok na premenovanie": "No volume to rename was found",
    "Pripojte USB kľúč, kartu alebo externý disk a zvoľte príkaz znova.": "Connect a USB stick, card or external disk and choose the command again.",
    "Pripojené, ale nedá sa premenovať:": "Connected, but cannot be renamed:",
    "Premenovať: rscc label-device ZVÄZOK MENO": "Rename: rscc label-device VOLUME NAME",
    "%s: taký zväzok sa nenašiel (zoznam: rscc label-device)": "%s: no such volume (list: rscc label-device)",
    "Prípojný bod: %s": "Mount point: %s",
    "Systémový oddiel (EFI/obnova) – nepremenúva sa.": "System partition (EFI/recovery) – not renamed.",
    "časový limit": "time limit",
    "Meno zväzku ostalo „%s“.": "The volume name stayed “%s”.",
    "Stav zariadenia sa po odpojení nepodarilo overiť – meno sa nezmenilo.": "The state of the device could not be verified after unmounting – the name was not changed.",
    "Meno zväzku sa nepodarilo overiť.": "The volume name could not be verified.",
    "Premenovať USB kľúč, kartu alebo externý disk": "Rename USB Stick, Card or External Disk",
    "Mení sa len meno. Súbory ostanú nedotknuté.": "Only the name changes. Your files stay untouched.",
    "Zväzok:": "Volume:",
    "Meno:": "Name:",
    "Hľadám USB kľúče, karty a externé disky…": "Looking for USB sticks, cards and external disks…",
    "Premenovávam…": "Renaming…",
    "Premenovať USB kľúč, kartu alebo externý disk…": "Rename USB Stick, Card or External Disk…",
    "Ponechajte aspoň jednu stopu.": "Keep at least one track.",
    "Zaškrtnite aspoň jedny titulky.": "Tick at least one subtitle track.",
    "Uložiť titulky zvlášť": "Save Subtitles Separately",
    "Uložiť upravený súbor": "Save Edited File",
    "Zvukové stopy a titulky…": "Audio Tracks and Subtitles…",
    "Predvolená": "Default",
    "vynútená": "forced",
    "Pracujem…": "Working…",
    "Rozdeliť na strany": "Split into Pages",
    "Vybrať strany…": "Extract Pages…",
    "Otočiť strany…": "Rotate Pages…",
    "Zamknúť heslom…": "Lock with Password…",
    "Odomknúť…": "Unlock…",
    "Hotovo: %s": "Done: %s",
    "Vybrať strany z PDF": "Extract Pages from PDF",
    "Napíšte strany, napríklad 1-3,7. Nové PDF vznikne vedľa originálu, originál ostane.": "Type the pages, for example 1-3,7. The new PDF is created next to the original, which stays.",
    "Vybrať strany": "Extract Pages",
    "Pokračovať?": "Continue?",
    "o 90 ° doprava": "by 90 ° clockwise",
    "o 180 °": "by 180 °",
    "o 90 ° doľava": "by 90 ° counterclockwise",
    "Otočiť:": "Rotate:",
    "zlyhalo": "failed",
    "Otočiť strany PDF": "Rotate PDF Pages",
    "Otočiť": "Rotate",
    "Malé (najmenší súbor)": "Small (smallest file)",
    "Stredné (do e-mailu)": "Medium (for e-mail)",
    "Na tlač": "For printing",
    "Strany:": "Pages:",
    "Zamknúť PDF heslom": "Lock PDF with a Password",
    "Zamknúť": "Lock",
    "Nové PDF vznikne vedľa originálu, originál ostane. Prázdne pole znamená všetky strany.": "The new PDF is created next to the original, which stays. An empty field means all pages.",
    "Heslo nesmie byť prázdne.": "The password must not be empty.",
    "Znova:": "Again:",
    "Heslo:": "Password:",
    "Odomknúť PDF": "Unlock PDF",
    "Odomknúť": "Unlock",
    "Heslá sa nezhodujú alebo sú prázdne.": "The passwords do not match or are empty.",
    "Heslo sa bude pýtať pri otvorení. Keď ho zabudnete, PDF sa nedá otvoriť. Nové PDF vznikne vedľa originálu.": "The password will be asked when opening. If you forget it, the PDF cannot be opened. The new PDF is created next to the original.",
    "Zadajte aktuálne heslo. Nové PDF bez hesla vznikne vedľa originálu.": "Enter the current password. A new PDF without a password is created next to the original.",
    "Označte súbory PDF.": "Select PDF files.",
    "Označte jeden súbor MKV.": "Select one MKV file.",
    "PDF…": "PDF…",
    "PDF a videá MKV sa dajú upraviť len na tomto počítači.": "PDFs and MKV videos can only be edited on this computer.",
    "Zrušiť úpravu MKV": "Cancel the MKV edit",
    "Zmenšiť…": "Reduce…",
    "Rozdeliť": "Split",
    "Úprava MKV ešte beží": "An MKV edit is still running",
    "Úprava PDF ešte beží": "A PDF edit is still running",
    "Ak appku ukončíte teraz, úprava sa zruší a nedokončené súbory sa zmažú.": "If you quit the app now, the edit is cancelled and unfinished files are deleted.",
    "Ak appku ukončíte teraz, úprava sa zruší a čiastočný súbor sa zmaže.": "If you quit the app now, the edit is cancelled and the partial file is deleted.",
    "Zaškrtnuté stopy sa ponechajú v novom súbore vedľa originálu; originál ostane.": "The ticked tracks are kept in a new file next to the original; the original stays.",
}

HELP_SK = """Rsync Commander v termináli – dva panely

  Tab            prepnúť panel              Enter          otvoriť priečinok
  Backspace      o úroveň vyššie            Insert, Medzera  vybrať / zrušiť výber
  Shift+↑ ↓      označovať ďalej hore/dole   Shift+klik     označiť rozsah
  +  -  *        vybrať všetko, nič, obrátiť výber
  F2             obľúbené                   Shift+F6       premenovať
  F3             zobraziť súbor             F4             upraviť ($EDITOR)
  F5             kopírovať                  F6             presunúť
  F7             nový priečinok             F8 / Delete    zmazať
  F9             ponuka (zrkadlenie, overenie, porovnanie, téma…)
  F10, Ctrl+Q    koniec                     Ctrl+R         obnoviť
  Ctrl+U         vymeniť panely             Ctrl+H         skryté súbory
  Ctrl+G         ísť na cestu (aj server:/cesta, +obľúbená)
  písmená        rýchle hľadanie – kurzor skočí na meno (Esc zruší)
  Ctrl+F3 F4 F5 F6  triediť podľa mena, prípony, dátumu, veľkosti (znova = obrátene)
  Ctrl+F         filter (napr. *.jpg)       Ctrl+Medzera   veľkosť priečinkov
  Ctrl+T         prenosy: pozastaviť (P), spustiť hneď (N), poradie vo fronte (− +), zrušiť (Delete)
  Enter na archíve  otvorí zip/tar/7z ako priečinok (len na čítanie; F5 skopíruje von)
  Ctrl+D         po porovnaní (F9) označí rozdiely – potom F5
  Ctrl+O         príkazový riadok v priečinku (na serveri cez ssh), exit sa vráti
  Ctrl+N         hromadné premenovanie s príkladmi a ukážkou
  Alt+F7         hľadať súbory (aj na serveri) – výsledky v paneli ako zoznam: F3 F5 F6 F8, ⌫ späť;
                 v duplikátoch P = všetky do panela
  Alt+Enter      informácie o súbore alebo priečinku (aj F9 → Informácie)
  F9 → Poslať do TV…  video, fotky alebo prezentácia na TV či projektor (DLNA, Chromecast); medzerník pauza, ←→ ∓10 s, ↑↓ ∓1 min
  F9 → PDF…       označené PDF: rozdeliť na strany, vybrať strany, otočiť, zmenšiť, zamknúť či odomknúť heslom (nové súbory vedľa originálu)
  F9 → Zvukové stopy a titulky…  video MKV: ponechať vybrané stopy alebo uložiť titulky zvlášť
  Esc a číslica  namiesto F1–F10 (Esc 5 = F5), keď terminál F-klávesy neposiela

Kopíruje a presúva sa do priečinka v druhom paneli; obsah sa po prenose overí kontrolnými súčtami.
Myšou: klik vyberie riadok, dvojklik otvorí, klik na lištu dole spustí funkciu."""

HELP_EN = """Rsync Commander in the terminal – two panes

  Tab            switch pane                Enter          open folder
  Backspace      one level up               Insert, Space  select / unselect
  Shift+↑ ↓      keep selecting up/down     Shift+click    select a range
  +  -  *        select all, none, invert
  F2             favorites                  Shift+F6       rename
  F3             view file                  F4             edit ($EDITOR)
  F5             copy                       F6             move
  F7             new folder                 F8 / Delete    delete
  F9             menu (mirror, verify, compare, theme…)
  F10, Ctrl+Q    quit                       Ctrl+R         refresh
  Ctrl+U         swap panes                 Ctrl+H         hidden files
  Ctrl+G         go to path (also server:/path, +favorite)
  letters        quick search – the cursor jumps to the name (Esc cancels)
  Ctrl+F3 F4 F5 F6  sort by name, extension, date, size (again = reversed)
  Ctrl+F         filter (e.g. *.jpg)        Ctrl+Space     folder sizes
  Ctrl+T         transfers: pause (P), start now (N), queue order (− +), cancel (Delete)
  Enter on archive  opens zip/tar/7z as a folder (read-only; F5 copies out)
  Ctrl+D         after comparing (F9) selects the differences – then F5
  Ctrl+O         command line in the folder (over ssh on a server), exit returns
  Ctrl+N         rename several items with examples and a preview
  Alt+F7         find files (also on a server) – results as a list in the pane: F3 F5 F6 F8, ⌫ back;
                 in duplicates P = all to the pane
  Alt+Enter      information about a file or folder (also F9 → Information)
  F9 → Send to TV…  a video, photos or a presentation to a TV or projector (DLNA, Chromecast); space pauses, ←→ ∓10 s, ↑↓ ∓1 min
  F9 → PDF…       selected PDFs: split into pages, extract pages, rotate, shrink, lock or unlock with a password (new files next to the original)
  F9 → Audio tracks and subtitles…  an MKV video: keep the chosen tracks or save the subtitles separately
  Esc and a digit  instead of F1–F10 (Esc 5 = F5) when the terminal does not send F keys

Copy and move go to the folder in the other pane; the contents are verified with checksums afterwards.
Mouse: click selects a row, double click opens, click on the bar at the bottom runs the function."""


HELP_FR = """Rsync Commander dans le terminal – deux panneaux

  Tab                changer de panneau        Enter             ouvrir le dossier
  Backspace          dossier parent            Insert, Espace    sélectionner / désélectionner
  Shift+↑ ↓          continuer à sélectionner  Shift+clic        sélectionner une plage
  +  -  *            tout sélectionner, rien, inverser la sélection
  F2                 favoris                   Shift+F6          renommer
  F3                 afficher le fichier       F4                modifier ($EDITOR)
  F5                 copier                    F6                déplacer
  F7                 nouveau dossier           F8 / Delete       supprimer
  F9                 menu (miroir, vérification, comparaison, thème…)
  F10, Ctrl+Q        quitter                   Ctrl+R            actualiser
  Ctrl+U             permuter les panneaux     Ctrl+H            fichiers masqués
  Ctrl+G             aller au chemin (aussi server:/chemin, +favori)
  lettres            recherche rapide – le curseur saute au nom (Esc annule)
  Ctrl+F3 F4 F5 F6   trier par nom, extension, date, taille (encore = inverse)
  Ctrl+F             filtre (p. ex. *.jpg)     Ctrl+Espace       taille des dossiers
  Ctrl+T             transferts : pause (P), démarrer (N), ordre de la file (− +), annuler (Delete)
  Enter sur archive  ouvre zip/tar/7z comme un dossier (lecture seule ; F5 copie vers l’extérieur)
  Ctrl+D             après la comparaison (F9) sélectionne les différences – puis F5
  Ctrl+O             ligne de commande dans le dossier (via ssh sur un serveur), exit revient
  Ctrl+N             renommer par lot avec exemples et aperçu
  Alt+F7             rechercher des fichiers (aussi sur un serveur) – résultats en liste dans le panneau :
                     F3 F5 F6 F8, ⌫ retour ; dans les doublons P = tout dans le panneau
  Alt+Enter          informations sur un fichier ou un dossier (aussi F9 → Informations)
  F9 → Envoyer vers une TV…  une vidéo, des photos ou une présentation vers une TV ou un projecteur (DLNA, Chromecast) ; espace pause, ←→ ∓10 s, ↑↓ ∓1 min
  F9 → PDF…       PDF sélectionnés : diviser, extraire des pages, pivoter, réduire, verrouiller ou déverrouiller (nouveaux fichiers à côté de l’original)
  F9 → Pistes audio et sous-titres…  une vidéo MKV : garder les pistes choisies ou enregistrer les sous-titres à part
  Esc et un chiffre  au lieu de F1–F10 (Esc 5 = F5) si le terminal n’envoie pas les touches F

La copie et le déplacement vont vers le dossier de l’autre panneau ; le contenu est ensuite vérifié par sommes de contrôle.
Souris : un clic sélectionne une ligne, un double clic ouvre, un clic sur la barre du bas lance la fonction."""

HELP_ES = """Rsync Commander en el terminal – dos paneles

  Tab                cambiar de panel       Enter             abrir carpeta
  Backspace          subir un nivel         Insert, Espacio   seleccionar / deseleccionar
  Shift+↑ ↓          seguir seleccionando   Shift+clic        seleccionar un rango
  +  -  *            seleccionar todo, nada, invertir la selección
  F2                 favoritos              Shift+F6          renombrar
  F3                 ver archivo            F4                editar ($EDITOR)
  F5                 copiar                 F6                mover
  F7                 nueva carpeta          F8 / Delete       eliminar
  F9                 menú (reflejar, verificar, comparar, tema…)
  F10, Ctrl+Q        salir                  Ctrl+R            actualizar
  Ctrl+U             intercambiar paneles   Ctrl+H            archivos ocultos
  Ctrl+G             ir a una ruta (también server:/ruta, +favorito)
  letras             búsqueda rápida: el cursor salta al nombre (Esc cancela)
  Ctrl+F3 F4 F5 F6   ordenar por nombre, extensión, fecha, tamaño (otra vez = al revés)
  Ctrl+F             filtro (p. ej. *.jpg)  Ctrl+Espacio      tamaño de carpetas
  Ctrl+T             transferencias: pausar (P), iniciar ya (N), orden de la cola (− +), cancelar (Delete)
  Enter en archivo   abre zip/tar/7z como carpeta (solo lectura; F5 copia al exterior)
  Ctrl+D             tras comparar (F9) selecciona las diferencias; después F5
  Ctrl+O             línea de comandos en la carpeta (por ssh en un servidor), exit vuelve
  Ctrl+N             renombrado por lotes con ejemplos y vista previa
  Alt+F7             buscar archivos (también en un servidor) – resultados como lista en el panel:
                     F3 F5 F6 F8, ⌫ volver; en duplicados P = todo al panel
  Alt+Enter          información sobre un archivo o una carpeta (también F9 → Información)
  F9 → Enviar a TV…  un vídeo, fotos o una presentación a una TV o un proyector (DLNA, Chromecast); espacio pausa, ←→ ∓10 s, ↑↓ ∓1 min
  F9 → PDF…       PDF seleccionados: dividir, extraer páginas, girar, reducir, proteger o desbloquear (archivos nuevos junto al original)
  F9 → Pistas de audio y subtítulos…  un vídeo MKV: conservar las pistas elegidas o guardar los subtítulos aparte
  Esc y un dígito    en lugar de F1–F10 (Esc 5 = F5) si el terminal no envía las teclas F

Copiar y mover van a la carpeta del otro panel; después se verifica el contenido con sumas de comprobación.
Ratón: un clic selecciona una fila, doble clic abre, un clic en la barra inferior ejecuta la función."""

HELP_CS = """Rsync Commander v terminálu – dva panely

  Tab                přepnout panel             Enter             otevřít složku
  Backspace          o úroveň výš               Insert, Mezerník  vybrat / zrušit výběr
  Shift+↑ ↓          označovat dál nahoru/dolů  Shift+klik        označit rozsah
  +  -  *            vybrat vše, nic, obrátit výběr
  F2                 oblíbené                   Shift+F6          přejmenovat
  F3                 zobrazit soubor            F4                upravit ($EDITOR)
  F5                 kopírovat                  F6                přesunout
  F7                 nová složka                F8 / Delete       smazat
  F9                 nabídka (zrcadlení, ověření, porovnání, motiv…)
  F10, Ctrl+Q        konec                      Ctrl+R            obnovit
  Ctrl+U             vyměnit panely             Ctrl+H            skryté soubory
  Ctrl+G             přejít na cestu (i server:/cesta, +oblíbená)
  písmena            rychlé hledání – kurzor skočí na jméno (Esc zruší)
  Ctrl+F3 F4 F5 F6   řadit podle jména, přípony, data, velikosti (znovu = obráceně)
  Ctrl+F             filtr (např. *.jpg)        Ctrl+Mezerník     velikost složek
  Ctrl+T             přenosy: pozastavit (P), spustit hned (N), pořadí ve frontě (− +), zrušit (Delete)
  Enter na archivu   otevře zip/tar/7z jako složku (jen pro čtení; F5 zkopíruje ven)
  Ctrl+D             po porovnání (F9) označí rozdíly – potom F5
  Ctrl+O             příkazový řádek ve složce (na serveru přes ssh), exit se vrátí
  Ctrl+N             hromadné přejmenování s příklady a náhledem
  Alt+F7             hledat soubory (i na serveru) – výsledky v panelu jako seznam: F3 F5 F6 F8, ⌫ zpět;
                     v duplikátech P = vše do panelu
  Alt+Enter          informace o souboru nebo složce (také F9 → Informace)
  F9 → Poslat do TV…  video, fotky nebo prezentace na TV či projektor (DLNA, Chromecast); mezerník pauza, ←→ ∓10 s, ↑↓ ∓1 min
  F9 → PDF…       vybraná PDF: rozdělit, vybrat strany, otočit, zmenšit, zamknout či odemknout heslem (nové soubory vedle originálu)
  F9 → Zvukové stopy a titulky…  video MKV: ponechat vybrané stopy nebo uložit titulky zvlášť
  Esc a číslice      místo F1–F10 (Esc 5 = F5), když terminál F-klávesy neposílá

Kopíruje a přesouvá se do složky v druhém panelu; obsah se po přenosu ověří kontrolními součty.
Myší: klik vybere řádek, dvojklik otevře, klik na lištu dole spustí funkci."""

HELP_PL = """Rsync Commander w terminalu – dwa panele

  Tab                przełącz panel              Enter             otwórz folder
  Backspace          poziom wyżej                Insert, Spacja    zaznacz / odznacz
  Shift+↑ ↓          zaznaczaj dalej w górę/dół  Shift+klik        zaznacz zakres
  +  -  *            zaznacz wszystko, nic, odwróć zaznaczenie
  F2                 ulubione                    Shift+F6          zmień nazwę
  F3                 pokaż plik                  F4                edytuj ($EDITOR)
  F5                 kopiuj                      F6                przenieś
  F7                 nowy folder                 F8 / Delete       usuń
  F9                 menu (lustro, weryfikacja, porównanie, motyw…)
  F10, Ctrl+Q        koniec                      Ctrl+R            odśwież
  Ctrl+U             zamień panele               Ctrl+H            ukryte pliki
  Ctrl+G             przejdź do ścieżki (także server:/ścieżka, +ulubiona)
  litery             szybkie szukanie – kursor skacze do nazwy (Esc anuluje)
  Ctrl+F3 F4 F5 F6   sortuj według nazwy, rozszerzenia, daty, rozmiaru (ponownie = odwrotnie)
  Ctrl+F             filtr (np. *.jpg)           Ctrl+Spacja       rozmiar folderów
  Ctrl+T             transfery: wstrzymaj (P), uruchom teraz (N), kolejność (− +), anuluj (Delete)
  Enter na archiwum  otwiera zip/tar/7z jak folder (tylko do odczytu; F5 kopiuje na zewnątrz)
  Ctrl+D             po porównaniu (F9) zaznacza różnice – potem F5
  Ctrl+O             wiersz poleceń w folderze (na serwerze przez ssh), exit wraca
  Ctrl+N             zmiana nazw grupowo z przykładami i podglądem
  Alt+F7             szukaj plików (także na serwerze) – wyniki jako lista w panelu: F3 F5 F6 F8, ⌫ wstecz;
                     w duplikatach P = wszystko do panelu
  Alt+Enter          informacje o pliku lub folderze (także F9 → Informacje)
  F9 → Wyślij na telewizor…  wideo, zdjęcia lub prezentacja na telewizor lub projektor (DLNA, Chromecast); spacja pauza, ←→ ∓10 s, ↑↓ ∓1 min
  F9 → PDF…       zaznaczone PDF-y: podział, wybór stron, obrót, zmniejszanie, blokada lub odblokowanie hasłem (nowe pliki obok oryginału)
  F9 → Ścieżki dźwiękowe i napisy…  plik wideo MKV: zachować wybrane ścieżki lub zapisać napisy osobno
  Esc i cyfra        zamiast F1–F10 (Esc 5 = F5), gdy terminal nie wysyła klawiszy F

Kopiowanie i przenoszenie idzie do folderu w drugim panelu; zawartość jest potem weryfikowana sumami kontrolnymi.
Mysz: klik zaznacza wiersz, dwuklik otwiera, klik na pasek na dole uruchamia funkcję."""


def T(text: str) -> str:
    if core.LANG_CODE == "sk":
        return text
    if core.LANG_CODE != "en":
        # Preklady fr/es/cs/pl zdieľa l10n.json s oknom appky: kľúče majú %@ namiesto %s/%d (ako T() v okne).
        template = core._OTHER.get(core.re.sub(r"%[sd]", "%@", text))
        if template:
            specifiers = core.re.findall(r"%[sd]", text)
            if core.re.search(r"%\d+\$@", template):
                fixed = core._positional_template(template, specifiers)
                if fixed is not None:
                    return fixed
            elif not specifiers:
                return template
            else:
                # Text sa ďalej formátuje cez %: iné % v preklade sa zdvoja, zástupné znaky sa vrátia v pôvodnom poradí.
                chosen = iter(specifiers)
                return core.re.sub(r"%@", lambda _m: next(chosen, "%s"), template.replace("%", "%%").replace("%%@", "%@"))
    return EN.get(text, text)


def shown(text) -> Text:
    """Text zo súborového systému, servera alebo jadra: čistý text bez markupu, riadiace znaky ako \\xNN."""
    return Text(core.safe(text))


def human(size) -> str:
    return core.human_size(size) if size is not None else ""


# MARK: - Cesty ------------------------------------------------------------------------------------

def is_remote(path: str) -> bool:
    return core.is_remote(path)


def split_remote(path: str) -> tuple[str, str]:
    colon = path.find(":")
    return path[:colon], path[colon + 1:]


def join(base: str, name: str) -> str:
    if is_remote(base):
        host, inner = split_remote(base)
        if not inner:
            return f"{host}:{name}"
        return f"{host}:{posixpath.join(inner, name)}"
    return os.path.join(base, name)


def parent(path: str) -> str:
    if is_remote(path):
        host, inner = split_remote(path)
        stripped = inner.rstrip("/")
        if inner.startswith("/"):
            return f"{host}:{posixpath.dirname(stripped) or '/'}"
        head = posixpath.dirname(stripped)
        return f"{host}:{head}"
    return os.path.dirname(os.path.abspath(path).rstrip("\\/")) or os.path.abspath(path)


def display_path(path: str) -> str:
    if not is_remote(path):
        home = str(Path.home())
        if path == home or path.startswith(home + os.sep):
            return "~" + path[len(home):]
    elif path.endswith(":"):
        return path + "~"
    return path


# MARK: - Výpis priečinka --------------------------------------------------------------------------

def list_local(path: str, hidden: bool) -> list[dict]:
    entries = []
    with os.scandir(path) as items:
        for item in items:
            if not hidden and item.name.startswith("."):
                continue
            try:
                info = item.stat()
                folder = stat.S_ISDIR(info.st_mode)
                size, mtime = (None if folder else info.st_size), info.st_mtime
            except OSError:
                folder, size, mtime = False, None, None
            if not hidden and core.ON_WINDOWS:
                try:
                    if item.stat(follow_symlinks=False).st_file_attributes & 2:  # FILE_ATTRIBUTE_HIDDEN
                        continue
                except (OSError, AttributeError):
                    pass
            entries.append({"name": item.name, "dir": folder, "size": size, "mtime": mtime})
    return entries


def valid_entry_name(name) -> bool:
    """Položka výpisu je jedno meno, nie cesta (žiadne „/“ ani NUL), a nie je „“, „.“ ani „..“."""
    return isinstance(name, str) and name not in ("", ".", "..") and "/" not in name and "\x00" not in name


def list_remote(path: str, hidden: bool, env: dict) -> list[dict]:
    command = [core.engine_or_exit(), "-language", core.LANG_CODE, "--list-json", path]
    if hidden:
        command.append("--hidden")
    done = subprocess.run(command, capture_output=True, text=True, env=env, stdin=subprocess.DEVNULL,
                          encoding="utf-8", errors="replace", **NO_WINDOW)
    try:
        data = json.loads(done.stdout.strip().split("\n")[-1]) if done.stdout.strip() else {}
    except ValueError:
        data = {}
    if "entries" not in data:
        raise OSError(data.get("error") or done.stderr.strip() or f"exit {done.returncode}")
    return [{"name": e.get("name", ""), "dir": bool(e.get("dir")), "size": e.get("size"), "mtime": e.get("mtime")}
            for e in data["entries"] if valid_entry_name(e.get("name"))]


# MARK: - Archívy (čítanie a rozbaľovanie robí jadro: --archive-list, --archive-extract) -------------

ARCHIVE_SUFFIXES = (".zip", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz2", ".tar.xz", ".txz", ".tar.zst", ".7z",
                    ".rar", ".jar", ".iso", ".cpio", ".xar")


def is_archive_name(name: str) -> bool:
    return name.lower().endswith(ARCHIVE_SUFFIXES)


def list_archive(archive: str, inner: str, env: dict) -> list[dict]:
    """Priečinok vnútri archívu. Riadky jadra: „d|- veľkosť dátum meno“ (meno môže obsahovať medzery)."""
    command = [core.engine_or_exit(), "-language", core.LANG_CODE, "--archive-list",
               archive + ("/" + inner if inner else "")]
    done = subprocess.run(command, capture_output=True, text=True, env=env, stdin=subprocess.DEVNULL,
                          encoding="utf-8", errors="replace", **NO_WINDOW)
    lines = done.stdout.split("\n")   # nie splitlines(): U+2028 v názve súboru
    if done.returncode != 0 or (lines and lines[0].startswith("chyba")):
        raise OSError((lines[0].partition(": ")[2] if lines else "") or done.stderr.strip() or f"exit {done.returncode}")
    entries = []
    for line in lines:
        parts = line.split(" ", 3)
        if len(parts) != 4 or not valid_entry_name(parts[3]):
            continue
        kind, size, _date, name = parts
        entries.append({"name": name, "dir": kind == "d",
                        "size": None if kind == "d" or not size.lstrip("-").isdigit() or int(size) < 0 else int(size),
                        "mtime": None})
    return entries


def extract_archive(paths: list[str], env: dict) -> tuple[list[str], str | None]:
    """Rozbalí položky („archív/vnútri/meno“) do dočasného priečinka jadra. Vráti (cesty, priečinok na zmazanie)."""
    command = [core.engine_or_exit(), "-language", core.LANG_CODE, "--archive-extract", *paths]
    done = subprocess.run(command, capture_output=True, text=True, env=env, stdin=subprocess.DEVNULL,
                          encoding="utf-8", errors="replace", **NO_WINDOW)
    lines = [line for line in done.stdout.split("\n") if line.strip()]
    if done.returncode != 0 or not lines or lines[0].startswith("chyba"):
        raise OSError((lines[0].partition(": ")[2] if lines else "") or done.stderr.strip() or f"exit {done.returncode}")
    # Jadro rozbaľuje do <temp>/rsc-archive-XXXXXX/<uuid>/…; zmaže sa celý jeho priečinok rsc-archive-*.
    # Priečinok jadra leží priamo v dočasnom priečinku systému – priečinok s takým menom vnútri archívu sa neráta.
    cleanup = None
    temp = Path(tempfile.gettempdir()).resolve()
    for folder in Path(lines[0]).resolve().parents:
        if folder.name.startswith("rsc-archive-") and folder.parent == temp:
            cleanup = str(folder)
            break
    return lines, cleanup


# MARK: - Príkazy na serveri (ssh) -----------------------------------------------------------------

NO_WINDOW: dict = {"creationflags": 0x08000000} if sys.platform == "win32" else {}


def ssh_tool() -> str:
    if core.ON_WINDOWS:
        engine = core.find_engine()
        folder = os.environ.get("RSC_TOOLS_DIR") or (str(Path(engine).parent / "tools" / "usr" / "bin") if engine else "")
        bundled = os.path.join(folder, "ssh.exe")
        if folder and os.path.isfile(bundled):
            return bundled
    return "ssh"


def ssh_options(host: str) -> list[str]:
    ports = core.Settings.json_value("sshPorts", {}) if not core.ON_MAC else (core.Settings.value("sshPorts") or {})
    keys = core.Settings.json_value("sshKeys", {}) if not core.ON_MAC else (core.Settings.value("sshKeys") or {})
    options = []
    port = ports.get(host) if isinstance(ports, dict) else None
    if isinstance(port, int) and 1 <= port <= 65535 and port != 22:
        options += ["-p", str(port)]
    key = keys.get(host) if isinstance(keys, dict) else None
    # Rovnaké pravidlo ako appka: cesta ku kľúču bez úvodzoviek, spätných lomiek a riadiacich znakov.
    if isinstance(key, str) and key and not key.startswith("-") and len(key) <= 1024 \
            and not any(c in key for c in "\"'\\") and all(ord(c) >= 0x20 and ord(c) != 0x7f for c in key):
        options += ["-i", os.path.expanduser(key)]
    return options


def exact_command(arguments: list[str]) -> tuple[list[str], str | None]:
    """Windows: program z MSYS2 by úvodzovky v príkazovom riadku prečítal inak – príkaz ide cez skript pre
    pribalený sh, ktorý sa sám zmaže (ako v okne appky)."""
    if not core.ON_WINDOWS or not os.path.isabs(arguments[0]):
        return arguments, None
    shell = os.path.join(os.path.dirname(arguments[0]), "sh.exe")
    if not os.path.isfile(shell):
        return arguments, None
    drive, rest = os.path.splitdrive(os.path.abspath(arguments[0]))
    tool = ("/" + drive[0].lower() if len(drive) == 2 else drive.replace("\\", "/")) + rest.replace("\\", "/")
    line = " ".join("'" + text.replace("'", "'\\''") + "'" for text in [tool, *arguments[1:]])
    folder = tempfile.gettempdir()
    name = f"rsc-run-{tokens.token_hex(8)}.sh"
    try:
        with open(os.path.join(folder, name), "w", encoding="utf-8", errors="surrogateescape", newline="\n") as script:
            script.write('/usr/bin/rm -f -- "$0"\nexec ' + line + "\n")
    except OSError:
        return arguments, None
    return [shell, name], folder


def remote_arg(path: str) -> str:
    # Relatívna cesta (v domovskom priečinku) dostane „./“, aby ju príkaz nevzal ako prepínač.
    import rsc_shred
    path = rsc_shred.remote_path(path)
    return shlex.quote(path if path.startswith("/") else "./" + path)


def run_ssh(host: str, command: str, env: dict, timeout: int = 120, want_output: bool = False) -> tuple[int, str]:
    if not core.re.fullmatch(r"(?!-)(?!@)[A-Za-z0-9._@-]+", host) or "@-" in host:
        return 1, T("Neplatný názov servera")
    shared = [] if core.ON_WINDOWS else ["-o", "ControlMaster=auto", "-o", "ControlPath=~/.ssh/rsc-%C",
                                         "-o", "ControlPersist=600"]
    arguments = [ssh_tool(), *shared, "-o", "ConnectTimeout=15", *ssh_options(host), "--", host, rsc_paths.login_shell(command)]
    arguments, folder = exact_command(arguments)
    try:
        done = subprocess.run(arguments, capture_output=True, text=True, env={**env, "RSC_HOST": host},
                              stdin=subprocess.DEVNULL, encoding="utf-8", errors="replace", cwd=folder,
                              timeout=timeout, **NO_WINDOW)
    except subprocess.TimeoutExpired:
        return 124, T("Server neodpovedal včas.")
    except OSError as error:
        return 127, str(error)
    if want_output and done.returncode == 0:
        return 0, done.stdout
    return done.returncode, (done.stderr or done.stdout).strip()


# MARK: - Heslá: askpass sa pýta tohto okna ---------------------------------------------------------

class AskpassServer:
    """Malý server na 127.0.0.1: `rscc --askpass` (SSH_ASKPASS) pošle výzvu, okno ukáže dialóg a vráti odpoveď.
    Bez správneho tokenu (len v prostredí procesov spustených z tohto okna) server nič nevydá."""

    def __init__(self, app: "Commander"):
        self.app = app
        self.token = tokens.token_hex(32)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.sock.bind(("127.0.0.1", 0))
        self.sock.listen(4)
        self.port = self.sock.getsockname()[1]
        self.slots = threading.BoundedSemaphore(8)   # najviac 8 spojení naraz (iný používateľ by ich mohol otvárať donekonečna)
        threading.Thread(target=self._serve, daemon=True).start()

    @property
    def variable(self) -> str:
        return f"{self.port}:{self.token}"

    def _serve(self) -> None:
        while True:
            try:
                connection, _ = self.sock.accept()
            except OSError:
                return
            if not self.slots.acquire(blocking=False):
                connection.close()
                continue
            threading.Thread(target=self._handle_slot, args=(connection,), daemon=True).start()

    def _handle_slot(self, connection: socket.socket) -> None:
        """Miesto (najviac 8 naraz) drží len spojenie, ktoré ešte nepreukázalo token – po overení sa hneď uvoľní,
        takže pomalé alebo cudzie spojenia nezablokujú dialóg na heslo."""
        released = False
        try:
            with connection:
                request = self._read_request(connection)
                self.slots.release()
                released = True
                if request is not None:
                    self._answer(connection, request)
        finally:
            if not released:
                self.slots.release()

    def _read_request(self, connection: socket.socket) -> dict | None:
        """Požiadavka s platným tokenom, inak None. Celkovo najviac 5 s a 4 KB (aj pri posielaní po bajtoch)."""
        deadline = time.monotonic() + 5
        raw = b""
        try:
            while not raw.endswith(b"\n"):
                remaining = deadline - time.monotonic()
                if remaining <= 0 or len(raw) > 4096:
                    return None
                connection.settimeout(remaining)
                chunk = connection.recv(1024)
                if not chunk:
                    return None
                raw += chunk
            request = json.loads(raw.decode("utf-8"))
        except (OSError, ValueError):
            return None
        try:
            token_ok = isinstance(request, dict) and tokens.compare_digest(
                str(request.get("token", "")).encode("utf-8"), self.token.encode("utf-8"))
        except (TypeError, UnicodeError):
            token_ok = False
        return request if token_ok else None

    def _answer(self, connection: socket.socket, request: dict) -> None:
        connection.settimeout(600)
        answer: dict = {"answer": None, "save": False}
        done = threading.Event()

        def reply(result) -> None:
            if result is not None:
                answer.update(result)
            done.set()

        self.app.call_from_thread(self.app.ask_password, request, reply)
        done.wait(600)
        try:
            connection.sendall((json.dumps(answer) + "\n").encode("utf-8"))
        except OSError:
            pass

    def close(self) -> None:
        try:
            self.sock.close()
        except OSError:
            pass


# MARK: - Dialógy ----------------------------------------------------------------------------------

class Dialog(ModalScreen):
    DEFAULT_CSS = """
    Dialog { align: center middle; }
    Dialog > Vertical { width: 72; max-width: 95%; height: auto; max-height: 90%;
                        border: thick $primary; background: $surface; padding: 1 2; }
    Dialog .title { text-style: bold; margin-bottom: 1; }
    Dialog .buttons { height: auto; align-horizontal: right; margin-top: 1; }
    Dialog Button { margin-left: 1; min-width: 10; }
    Dialog .danger { color: $error; }
    """
    BINDINGS = [Binding("escape", "cancel", show=False)]

    def action_cancel(self) -> None:
        self.dismiss(None)


class Secret:
    """Heslo v pracovnom vlákne: v zobrazení (repr, ladiaci výpis Textualu, traceback) sa nikdy neukáže."""
    __slots__ = ("value",)

    def __init__(self, value: str = ""):
        self.value = value

    def __repr__(self) -> str:
        return "Secret(***)"

    __str__ = __repr__


class Confirm(Dialog):
    """Áno / nie; s `extra` aj tretie tlačidlo – výsledok je potom "extra" (inak True / False)."""

    def __init__(self, title: str, message, yes: str, no: str | None = None, danger: bool = False, extra: str | None = None):
        super().__init__()
        self.title_text, self.message, self.yes, self.no, self.danger = title, message, yes, no or T("Zrušiť"), danger
        self.extra = extra

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(self.title_text), classes="title")
            yield Static(self.message if isinstance(self.message, Text) else Text(self.message),
                         classes="danger" if self.danger else "")
            with Horizontal(classes="buttons"):
                yield Button(self.no, id="no")
                yield Button(self.yes, id="yes", variant="error" if self.danger else "primary")
                if self.extra:
                    yield Button(self.extra, id="extra", variant="error" if self.danger else "warning")

    def on_mount(self) -> None:
        self.query_one("#no" if self.danger else "#yes", Button).focus()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        self.dismiss("extra" if event.button.id == "extra" else event.button.id == "yes")


class Ask(Dialog):
    """Jeden riadok textu (cieľ prenosu, názov priečinka…); Enter potvrdí."""

    def __init__(self, title: str, label, value: str, ok: str, password: bool = False, save_label: str | None = None):
        super().__init__()
        self.title_text, self.label, self.value, self.ok = title, label, value, ok
        self.password, self.save_label = password, save_label

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(self.title_text), classes="title")
            yield Static(self.label if isinstance(self.label, Text) else Text(self.label))
            yield Input(value=self.value, password=self.password, id="value")
            if self.save_label:
                yield Checkbox(self.save_label, id="save")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                yield Button(self.ok, id="yes", variant="primary")

    def on_mount(self) -> None:
        # Dialóg môže byť zavretý skôr, než sa stihne ukázať (napr. rýchly Enter) – potom už pole nie je.
        fields = self.query(Input)
        if fields:
            fields.first().focus()

    def _finish(self) -> None:
        value = self.query_one(Input).value
        if self.save_label:
            self.dismiss({"answer": value, "save": self.query_one(Checkbox).value})
        else:
            self.dismiss(value)

    def on_input_submitted(self, _event: Input.Submitted) -> None:
        self._finish()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "yes":
            self._finish()
        else:
            self.dismiss(None)


class Choose(Dialog):
    """Zoznam možností (obľúbené, ponuka F9)."""

    def __init__(self, title: str, options: list[tuple[str, Text | str]], empty: str = ""):
        super().__init__()
        self.title_text, self.options, self.empty = title, options, empty

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(self.title_text), classes="title")
            if self.options:
                yield OptionList(*[Option(label if isinstance(label, Text) else Text(label), id=key)
                                   for key, label in self.options])
            else:
                yield Static(Text(self.empty))

    def on_mount(self) -> None:
        if self.options:
            self.query_one(OptionList).focus()

    def on_option_list_option_selected(self, event: OptionList.OptionSelected) -> None:
        self.dismiss(event.option.id)


class FavoritesScreen(Choose):
    """F2: obľúbené (ten istý zoznam ako v okne appky). Enter otvorí, Delete odoberie (po potvrdení)."""
    BINDINGS = [Binding("delete", "remove", show=False)]

    def __init__(self):
        self.items = core.Favorites.load()
        super().__init__(T("Obľúbené · Delete odoberie · F9 → Pridať do obľúbených"), self.options_for(self.items),
                         T("Žiadne obľúbené – pridáte ich cez F9 → Pridať do obľúbených, alebo rscc fav add."))

    @staticmethod
    def options_for(items: list[dict]) -> list[tuple[str, Text]]:
        return [(str(i), Text.assemble(core.safe(core.Favorites.title(item)), ("  " + core.safe(item["path"]), "dim")))
                for i, item in enumerate(items)]

    def action_remove(self) -> None:
        lists = self.query(OptionList)
        if not lists or lists.first().highlighted is None:
            return
        item = self.items[lists.first().highlighted]

        def confirmed(yes) -> None:
            if not yes:
                return
            try:
                core.Favorites.remove(item["path"])
            except (OSError, subprocess.SubprocessError) as problem:
                self.app.notify(core.safe(str(problem)), severity="error", markup=False)
                return
            self.items = core.Favorites.load()
            option_list = self.query_one(OptionList)
            option_list.clear_options()
            option_list.add_options([Option(label, id=key) for key, label in self.options_for(self.items)])
        self.app.push_screen(Confirm(T("Odobrať z obľúbených"),
                                     Text(core.safe(core.Favorites.title(item)) + "\n" + core.safe(item["path"])),
                                     T("Odobrať")), confirmed)


def shredder():
    """Spoločný modul „Prepísať a zmazať“ (ten istý ako v okne appky a v rscc rm), s prekladom rozhrania."""
    import rsc_shred
    rsc_shred.T = T
    return rsc_shred


class ShredScreen(Dialog):
    """„Prepísať a zmazať“: druh disku úprimne, súhrn, Kôš na kľúči, súčet na potvrdenie.
    Výsledok: ("shred", s_košom) / ("plain", False) / None."""

    def __init__(self, paths: list[str], plan, info, trash: tuple[list[str], int, int]):
        super().__init__()
        self.paths, self.plan, self.info, self.trash = paths, plan, info, trash
        question, self.answer = shredder().captcha()
        self.question = question

    def compose(self) -> ComposeResult:
        shred = shredder()
        name = core.safe(os.path.basename(self.paths[0]))
        warnings, good = shred.advice(self.info)
        unreliable = shred.unreliable(self.info)
        with Vertical():
            yield Static(Text(T("Prepísať a zmazať „%s“?") % name if len(self.paths) == 1
                              else T("Prepísať a zmazať položky (%d)?") % len(self.paths)), classes="title")
            for text in warnings:
                yield Static(Text("! " + text), classes="danger")
            for text in good:
                yield Static(Text("✓ " + text))
            summary = T("Prepíše sa súborov: %d (%s).") % (len(self.plan.files), core.human_size(self.plan.total))
            if self.plan.companions:
                summary += " " + T("Aj skryté súbory so značkami macOS (._meno): %d.") % len(self.plan.companions)
            yield Static(Text(summary))
            if self.plan.hardlinks:
                yield Static(Text(T("Súbory s ďalším menom (pevný odkaz): %d – neprepíšu sa, lebo by sa zničili aj pod druhým menom; zmaže sa len toto meno.") % len(self.plan.hardlinks)))
            if self.plan.problems:
                yield Static(Text(T("Vynechá sa:") + "\n" + "\n".join(core.safe(p) for p in self.plan.problems[:4])))
            if self.trash[1]:
                yield Checkbox(T("V Koši na tomto disku je %d položiek (%s). Prepísať aj tie.") % (self.trash[1], core.human_size(self.trash[2])), id="trash")
            yield Static(Text(T("Na potvrdenie napíšte výsledok:") + " " + self.question))
            yield Input(id="answer")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                if unreliable:
                    yield Button(T("Len zmazať natrvalo"), id="plain", variant="error")
                yield Button(T("Prepísať a zmazať aj tak") if unreliable else T("Prepísať a zmazať"), id="go",
                             variant="error", disabled=True)

    def on_mount(self) -> None:
        self.query_one("#answer", Input).focus()

    def on_input_changed(self, event: Input.Changed) -> None:
        self.query_one("#go", Button).disabled = event.value.strip() != str(self.answer)

    def on_input_submitted(self, event: Input.Submitted) -> None:
        if event.value.strip() == str(self.answer):
            self._go()

    def _go(self) -> None:
        boxes = self.query("#trash")
        self.dismiss(("shred", bool(boxes and boxes.first().value)))

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "go" and self.query_one("#answer", Input).value.strip() == str(self.answer):
            self._go()
        elif event.button.id == "plain":
            self.dismiss(("plain", False))
        elif event.button.id == "no":
            self.dismiss(None)


class ShredTask:
    """Jedno prepisovanie na pozadí; zobrazuje sa v Prenosoch (Ctrl+T)."""
    _counter = 0

    def __init__(self, title: str, total: int):
        ShredTask._counter += 1
        self.id = f"shred{ShredTask._counter}"
        self.title = title
        self.state = "running"  # running / succeeded / failed / cancelled
        self.done = 0
        self.total = total
        self.current = ""
        self.errors: list[str] = []
        self.damaged: str | None = None
        self.cancelled = False
        self.stopped = threading.Event()  # nastaví worker hneď po skončení zápisu

    @property
    def active(self) -> bool:
        return self.state == "running"

    @property
    def text(self) -> str:
        line = core.human_size(self.done) + " / " + core.human_size(self.total)
        return line + (" · " + core.safe(os.path.basename(self.current)) if self.current and self.active else "")


HINT_MODE = "tui"   # texty o nepoužiteľnom zariadení menujú Ponuku (F9) v tomto rozhraní (posiela sa výslovne, nič sa nenastavuje globálne)


def wiper():
    """Spoločné jadro „Vymazať USB kľúč, kartu alebo externý disk“ (to isté v okne appky a v rscc wipe-device), s prekladom."""
    import rsc_wipe
    rsc_wipe.T = T
    if sys.platform == "darwin":
        rsc_wipe.ENGINE = core.find_engine()
    return rsc_wipe


class WipeScreen(Dialog):
    """Vymazať USB kľúč, kartu alebo externý disk: výber zariadenia, spôsobu (predvolene prepísať, nič sa nepamätá),
    systému súborov, mena, poctivé upozornenie a súčet na potvrdenie. Výsledok: {"device", "fs", "label", "method"} / None.
    Predvolené je Zrušiť."""
    DEFAULT_CSS = """
    WipeScreen OptionList { height: auto; max-height: 8; }
    WipeScreen Checkbox { height: auto; border: none; padding: 0; margin: 0; }
    WipeScreen #details { margin-top: 1; height: auto; }
    WipeScreen #status { height: auto; }
    """

    def __init__(self):
        super().__init__()
        self.devices: list[dict] = []
        self.listing = False
        question, self.answer = shredder().captcha()
        self.question = question

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Vymazať USB kľúč, kartu alebo externý disk")), classes="title")
            for number, text in enumerate(wiper().warning_text(wiper().METHOD_OVERWRITE, HINT_MODE)):
                yield Static(Text("! " + text), id=f"note{number}", classes="danger")
            yield OptionList(id="devices")
            with RadioSet(id="method"):
                for value, text in wiper().method_choices():
                    yield RadioButton(text, value=value == wiper().METHOD_OVERWRITE, id="m_" + value)
            yield Static(Text(""), id="details")
            yield Static(Text(""), id="noserial", classes="danger")
            yield Checkbox(T("FAT32 namiesto exFAT (staré zariadenia, najviac 32 GB vo Windowse)"), id="fat32")
            yield Input(value="USB", placeholder=T("Meno nového oddielu"), id="label")
            yield Static(Text(T("Na potvrdenie napíšte výsledok:") + " " + self.question))
            yield Input(id="answer")
            yield Static(Text(""), id="status")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                yield Button(T("Obnoviť zoznam"), id="refresh")
                yield Button(T("Vymazať celé zariadenie"), id="go", variant="error", disabled=True)

    def on_mount(self) -> None:
        self.query_one("#devices", OptionList).focus()
        self.refresh_devices()

    def _status(self, text: str) -> None:
        self.query_one("#status", Static).update(Text(core.safe(text)))

    @work(thread=True)
    def refresh_devices(self) -> None:
        self.listing = True
        self.app.call_from_thread(self._status, T("Hľadám zariadenia…"))
        try:
            found = wiper().list_devices()
        except Exception as problem:  # noqa: BLE001
            found = []
            self.app.call_from_thread(self._status, core.safe(str(problem)))
        self.listing = False
        self.app.call_from_thread(self._show, found)

    def _show(self, found: list[dict]) -> None:
        self.devices = found
        options = self.query_one("#devices", OptionList)
        options.clear_options()
        for device in found:
            options.add_option(Option(Text(core.safe(device["id"] + "  " + wiper().describe(device))), id=device["id"]))
        if found:
            options.highlighted = 0
            self._status("")
        else:
            self._status(T("Nenašiel sa žiadny USB kľúč, karta ani externý disk, ktoré by sa dali vymazať."))
        self._describe()

    def selected(self) -> dict | None:
        index = self.query_one("#devices", OptionList).highlighted
        return self.devices[index] if index is not None and 0 <= index < len(self.devices) else None

    def _describe(self) -> None:
        device = self.selected()
        lines = []
        if device:
            lines.append(wiper().describe(device))
            for part in device.get("partitions", []):
                lines.append("  · " + " ".join(x for x in (part.get("label") or T("(bez mena)"), core.human_size(part.get("size")),
                                                          part.get("fstype") or "", part.get("mountpoint") or "") if x))
            lines.append(wiper().detail_line(device))
            lines += ["! " + text for text in device["warnings"]]
        self.query_one("#details", Static).update(Text(core.safe("\n".join(lines))))
        # Zreteľný riadok tesne nad potvrdením: zariadenie bez sériového čísla sa dá overiť len slabšie.
        note = wiper().identity_note(device) if device else ""
        self.query_one("#noserial", Static).update(Text(core.safe("! " + note if note else "")))
        self._ready()

    def _ready(self) -> None:
        typed = self.query_one("#answer", Input).value.strip() == str(self.answer)
        self.query_one("#go", Button).disabled = not (typed and self.selected())

    def on_option_list_option_highlighted(self, _event) -> None:
        self._describe()

    def chosen_method(self) -> str:
        module = wiper()
        return module.METHOD_FORMAT if self.query_one("#m_" + module.METHOD_FORMAT, RadioButton).value else module.METHOD_OVERWRITE

    def on_radio_set_changed(self, _event) -> None:
        """Texty upozornenia podľa spôsobu: odsek o pamäti kľúčov a kariet je len pri prepisovaní."""
        for number, text in enumerate(wiper().warning_text(self.chosen_method(), HINT_MODE)):
            self.query_one(f"#note{number}", Static).update(Text("! " + text))

    def on_input_changed(self, _event: Input.Changed) -> None:
        self._ready()

    def _go(self) -> None:
        device = self.selected()
        if not device or self.query_one("#answer", Input).value.strip() != str(self.answer):
            return
        module = wiper()
        fs = "fat32" if self.query_one("#fat32", Checkbox).value else "exfat"
        try:
            label = module.validate_label(fs, self.query_one("#label", Input).value)
        except module.WipeError as problem:
            self._status("✗ " + str(problem))
            return
        self.dismiss({"device": device, "fs": fs, "label": label, "method": self.chosen_method()})

    def on_input_submitted(self, event: Input.Submitted) -> None:
        if event.input.id == "answer":
            self._go()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "go":
            self._go()
        elif event.button.id == "refresh":
            if not self.listing:
                self.refresh_devices()
        else:
            self.dismiss(None)


class WipeProgressScreen(Dialog):
    """Priebeh vymazania celého zariadenia so Zrušiť (po varovaní, že zariadenie ostane nepoužiteľné) a výsledkom;
    pri spôsobe „format“ je priebeh neurčitý."""
    DEFAULT_CSS = """
    WipeProgressScreen ProgressBar { width: 1fr; }
    WipeProgressScreen #status { height: auto; margin-top: 1; }
    """
    BINDINGS = [Binding("escape", "stop", show=False)]

    def __init__(self, device: dict, fs: str, label: str, method: str = "overwrite"):
        super().__init__()
        self.device, self.fs, self.label, self.method = device, fs, label, method
        self.cancel_event = threading.Event()
        self.stop_wait_event = threading.Event()   # macOS: druhé Zrušiť (Esc), keď jadro čaká – zariadenie sa nenaformátuje
        self.wait_offered = False
        self.waiting = False   # jadro oznámilo čakanie PO zrušení (wait_cb), nie len nejaký text priebehu
        self.finished = False
        self.outcome: str | None = None

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Vymazávam: %s") % core.safe(wiper().describe(self.device))), classes="title")
            yield ProgressBar(total=100, show_eta=False, id="bar")
            yield Static(Text(""), id="status")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="stop", disabled=not wiper().can_cancel())
                yield Button(T("Zavrieť"), id="close", disabled=True)

    def on_mount(self) -> None:
        self.run_wipe()

    @work(thread=True)
    def run_wipe(self) -> None:
        module = wiper()
        result, failure = None, None
        try:
            result = module.wipe(self.device, self.fs, self.label,
                                 lambda fraction, text: self.app.call_from_thread(self._progress, fraction, text), self.cancel_event,
                                 self.method, self.stop_wait_event,
                                 lambda waiting: self.app.call_from_thread(self._waiting, waiting), HINT_MODE)
        except module.WipeCancelled as problem:
            failure = module.cancelled_text(problem, self.method, HINT_MODE)
        except module.WipeError as problem:
            failure = str(problem)
        except Exception as problem:  # noqa: BLE001 – pád vlákna nesmie vyzerať ako úspech
            failure = f"{type(problem).__name__}: {problem}"
        self.app.call_from_thread(self._done, result, failure)

    def _progress(self, fraction, text: str) -> None:
        if self.finished:
            return
        bar = self.query_one("#bar", ProgressBar)
        indeterminate = fraction is None or self.method == "format"   # formátovanie nemá percentá
        bar.update(total=None if indeterminate else 100, progress=0 if indeterminate else int(fraction * 100))
        self.query_one("#status", Static).update(Text(core.safe(text)))
        self._offer_wait()

    def _waiting(self, waiting: bool) -> None:
        self.waiting = bool(waiting)
        if not self.finished:
            self._offer_wait()

    def _offer_wait(self) -> None:
        if self.cancel_event.is_set() and not self.stop_wait_event.is_set() and self.waiting and not self.wait_offered:
            # macOS: jadro po zrušení čaká na uvoľnenie zariadenia (až 15 minút) – dá sa výslovne prestať čakať
            stop = self.query_one("#stop", Button)
            stop.label = T("Prestať čakať – zariadenie ostane nenaformátované a bude treba ho znova naformátovať")
            stop.disabled = False
            self.wait_offered = True
        elif self.wait_offered and not self.waiting:
            self.wait_offered = False   # čakanie skončilo (jadro formátuje) – nie je už na čo čakať
            self.query_one("#stop", Button).disabled = True

    def _done(self, result: str | None, failure: str | None) -> None:
        self.finished = True
        self.outcome = result or failure
        bar = self.query_one("#bar", ProgressBar)
        if result:
            bar.update(total=100, progress=100)
        self.query_one("#status", Static).update(Text(("✓ " if result else "✗ ") + core.safe(self.outcome or "")))
        self.query_one("#stop", Button).disabled = True
        close = self.query_one("#close", Button)
        close.disabled = False
        close.focus()

    def action_stop(self) -> None:
        if self.finished:
            self.dismiss(self.outcome)
        elif self.cancel_event.is_set():
            # druhé Zrušiť / Esc: len keď bolo oznámené čakanie (macOS); jadro si samo stráži odstup 2 s od prvého zrušenia
            if self.wait_offered and not self.stop_wait_event.is_set():
                self.stop_wait_event.set()
                self.query_one("#stop", Button).disabled = True
        elif wiper().can_cancel():
            def confirmed(yes) -> None:
                if yes and not self.finished:   # vymazanie skončilo, kým bola otázka otvorená: výsledok sa neprepisuje
                    self.cancel_event.set()
                    self.query_one("#stop", Button).disabled = True
                    self.query_one("#status", Static).update(Text(T("Rušenie…")))
            self.app.push_screen(Confirm(T("Zrušiť vymazanie?"),
                                         wiper().how_to_format_again(HINT_MODE),
                                         T("Zrušiť vymazanie"), no=T("Pokračovať"), danger=True), confirmed)

    def action_cancel(self) -> None:
        self.action_stop()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "close":
            self.dismiss(self.outcome)
        else:
            self.action_stop()


def labeler():
    """Spoločné jadro „Premenovať USB kľúč, kartu alebo externý disk“ (to isté v okne appky a v rscc label-device), s prekladom."""
    import rsc_label
    import rsc_wipe
    rsc_wipe.T = T
    rsc_label.T = T
    if sys.platform == "darwin":
        rsc_label.ENGINE = core.find_engine()
    return rsc_label


class LabelScreen(Dialog):
    """Premenovať USB kľúč, kartu alebo externý disk: výber zväzku, nové meno s kontrolou naživo, premenovanie bez
    potvrdzovania (mení sa len meno). Výsledok: {"text", "result"} po úspechu, inak None."""
    DEFAULT_CSS = """
    LabelScreen OptionList { height: auto; max-height: 8; }
    LabelScreen #status { height: auto; }
    """

    def __init__(self):
        super().__init__()
        self.volumes: list[dict] = []
        self.refused: list[dict] = []
        self.busy = False

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Premenovať USB kľúč, kartu alebo externý disk")), classes="title")
            yield Static(Text(T("Mení sa len meno. Súbory ostanú nedotknuté.")))
            yield Static(Text(T("Zväzok:")))
            yield OptionList(id="volumes")
            yield Static(Text(T("Meno:")))
            yield Input(id="name")
            yield Static(Text(""), id="status")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                yield Button(T("Premenovať"), id="go", variant="primary", disabled=True)

    def on_mount(self) -> None:
        self.query_one("#volumes", OptionList).focus()
        self.refresh_volumes()

    def _status(self, text: str, error: bool = False) -> None:
        self.query_one("#status", Static).update(Text(("✗ " if error and text else "") + core.safe(text)))

    @work(thread=True)
    def refresh_volumes(self) -> None:
        self.app.call_from_thread(self._status, T("Hľadám USB kľúče, karty a externé disky…"))
        try:
            found, refused = labeler().list_volumes()
        except Exception as problem:  # noqa: BLE001
            found, refused = [], []
            self.app.call_from_thread(self._status, str(problem), True)
        self.app.call_from_thread(self._show, found, refused)

    def _show(self, found: list[dict], refused: list[dict]) -> None:
        self.volumes, self.refused = found, refused
        options = self.query_one("#volumes", OptionList)
        options.clear_options()
        for volume in found:
            options.add_option(Option(Text(core.safe(volume["title"])), id=volume["id"]))
        if found:
            options.highlighted = 0
            self._status("")
        else:
            blank = [item for item in refused if item.get("unformatted")]
            refused = [item for item in refused if not item.get("unformatted")]
            if blank:   # zariadenie je, ale nemá žiadny zväzok
                text = T("Na zariadení sa nenašiel žiadny zväzok") + ": " + ", ".join(core.safe(item["name"]) for item in blank[:6]) + ". " \
                    + T("Zariadenie môže byť prázdne, zašifrované alebo v tvare, ktorý tento systém nevie prečítať. Ak je prázdne, naformátujte ho príkazom Vymazať USB kľúč, kartu alebo externý disk… a zvoľte príkaz znova.")
            else:
                text = T("Nenašiel sa žiadny zväzok na premenovanie") + ". " + T("Pripojte USB kľúč, kartu alebo externý disk a zvoľte príkaz znova.")
            if refused:
                text += "\n" + T("Pripojené, ale nedá sa premenovať:") + "\n" + "\n".join(
                    "• " + ((item["name"] + ": ") if item["name"] else "") + item["reason"] for item in refused[:6])
            self._status(text)
        self._chosen()

    def selected(self) -> dict | None:
        index = self.query_one("#volumes", OptionList).highlighted
        return self.volumes[index] if index is not None and 0 <= index < len(self.volumes) else None

    def _chosen(self) -> None:
        volume = self.selected()
        self.query_one("#name", Input).value = volume["name"] if volume else ""
        self._check()

    def _check(self) -> None:
        """Kontrola mena naživo: tlačidlo je zapnuté len pre platné meno, ktoré sa líši od terajšieho."""
        volume = self.selected()
        raw = self.query_one("#name", Input).value
        go = self.query_one("#go", Button)
        if volume is None or self.busy:
            go.disabled = True
            return
        name, problem = labeler().check_name(raw, volume["fs"], volume["platform"])
        blank = not raw.strip()
        self._status("" if blank or name else (problem or ""), bool(problem) and not blank)
        go.disabled = name is None or name == volume["name"]

    def on_option_list_option_highlighted(self, _event) -> None:
        self._chosen()

    def on_input_changed(self, _event: Input.Changed) -> None:
        self._check()

    def on_input_submitted(self, _event: Input.Submitted) -> None:
        self._go()

    @work(thread=True)
    def _rename(self, volume: dict, name: str) -> None:
        module = labeler()
        try:
            result = module.rename(volume, name)
        except module.LabelError as problem:
            self.app.call_from_thread(self._failed, str(problem))
            return
        except Exception as problem:  # noqa: BLE001 – pád vlákna nesmie vyzerať ako úspech
            self.app.call_from_thread(self._failed, f"{type(problem).__name__}: {problem}")
            return
        self.app.call_from_thread(self.dismiss, {"text": module.done_text(result), "result": result})

    def _failed(self, text: str) -> None:
        self.busy = False
        self._status(text, True)
        self.query_one("#go", Button).disabled = False

    def _go(self) -> None:
        volume = self.selected()
        go = self.query_one("#go", Button)
        if volume is None or self.busy or go.disabled:
            return
        name, _problem = labeler().check_name(self.query_one("#name", Input).value, volume["fs"], volume["platform"])
        if name is None:
            return
        self.busy = True
        go.disabled = True
        self._status(T("Premenovávam…"))
        self._rename(volume, name)

    def action_cancel(self) -> None:
        if not self.busy:   # počas premenovania sa nedá zavrieť: výsledok a poznámka („pripojte ručne“) by sa stratili
            self.dismiss(None)

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "go":
            self._go()
        else:
            self.action_cancel()


def devices():
    """Spoločný modul s TFTP a sériovou konzolou (ten istý ako v okne appky), s prekladom rozhrania."""
    import rsc_devices
    rsc_devices.T = T
    return rsc_devices


class MkvScreen(Dialog):
    """Stopy filmu MKV so zaškrtávaním (to isté ako okno „Zvukové stopy a titulky…“ v appke): uloží upravený súbor vedľa
    originálu, alebo len titulky zvlášť. Výsledok: {"mode": "keep" | "subs", "ids": [čísla stôp]} alebo None."""
    DEFAULT_CSS = """
    MkvScreen VerticalScroll { height: auto; max-height: 16; }
    """

    def __init__(self, name: str, tracks: list[dict]):
        super().__init__()
        self.film, self.tracks = name, tracks

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Zvukové stopy a titulky…") + " – " + core.safe(self.film)), classes="title")
            yield Static(Text(T("Zaškrtnuté stopy sa ponechajú v novom súbore vedľa originálu; originál ostane.")))
            with VerticalScroll():
                for track in self.tracks:
                    kind = {"video": T("Video"), "audio": T("Zvuk"), "subtitles": T("Titulky")}.get(track["type"], track["type"])
                    label = " · ".join(x for x in (kind, track["lang"], track["codec"], track["detail"], track["name"],
                                                   T("Predvolená") if track["default"] else "", T("vynútená") if track["forced"] else "") if x)
                    yield Checkbox(Text(core.safe(label)), True, id=f"track{track['id']}")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                yield Button(T("Uložiť titulky zvlášť"), id="subs")
                yield Button(T("Uložiť upravený súbor"), id="keep", variant="primary")

    def on_mount(self) -> None:
        boxes = self.query(Checkbox)
        if boxes:
            boxes.first().focus()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "no":
            self.dismiss(None)
            return
        mode = event.button.id
        ids = [t["id"] for t in self.tracks if self.query_one(f"#track{t['id']}", Checkbox).value
               and (mode == "keep" or t["type"] == "subtitles")]
        if not ids:
            self.notify(T("Ponechajte aspoň jednu stopu.") if mode == "keep" else T("Zaškrtnite aspoň jedny titulky."),
                        severity="warning", markup=False)
            return
        self.dismiss({"mode": mode, "ids": ids})


class TFTPScreen(Dialog):
    """TFTP: nahrať súbor z panela do switcha, routera a pod., alebo stiahnuť súbor z neho do priečinka panela.
    To isté ako TFTP v okne appky (rsc_devices.TFTP). Bez hesla a šifrovania – len pre miestnu sieť."""
    DEFAULT_CSS = """
    TFTPScreen .row { height: auto; }
    TFTPScreen .row Input { width: 1fr; }
    TFTPScreen .lbl { width: 22; padding-top: 1; }
    TFTPScreen Checkbox { height: auto; border: none; padding: 0; margin: 0; }
    TFTPScreen #status { margin-top: 1; height: auto; }
    """

    def __init__(self, folder: str, file: str | None):
        super().__init__()
        self.folder, self.file = folder, file
        self.running = False
        self.cancelled = False

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("TFTP – zariadenie v sieti")), classes="title")
            yield Static(Text(T("Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti.")))
            with Horizontal(classes="row"):
                yield Static(Text(T("Zariadenie:")), classes="lbl")
                yield Input(placeholder="192.168.1.1", id="host")
            with Horizontal(classes="row"):
                yield Static(Text(T("Port:")), classes="lbl")
                yield Input(value="69", id="port")
            with Horizontal(classes="row"):
                yield Static(Text(T("Názov v zariadení:")), classes="lbl")
                yield Input(value=os.path.basename(self.file) if self.file else "", placeholder=T("napr. firmware.bin"),
                            id="name")
            yield Checkbox(T("Stiahnuť súbor zo zariadenia (inak odoslať označený súbor)"), value=self.file is None,
                           id="download")
            yield Static(Text(""), id="status")
            with Horizontal(classes="buttons"):
                yield Button(T("Zavrieť"), id="no")
                yield Button(T("Spustiť"), id="yes", variant="primary")

    def on_mount(self) -> None:
        self.query_one("#host", Input).focus()
        self._describe()

    def on_checkbox_changed(self, _event) -> None:
        self._describe()

    def _describe(self) -> None:
        download = self.query_one("#download", Checkbox).value
        self.query_one("#yes", Button).label = T("Stiahnuť") if download else T("Odoslať")
        self._status(T("Uloží sa do: %s") % display_path(self.folder) if download
                     else T("Odošle sa: %s") % display_path(self.file or "—"))

    def _status(self, text: str) -> None:
        self.query_one("#status", Static).update(Text(core.safe(text)))

    def on_input_submitted(self, _event: Input.Submitted) -> None:
        self._go()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "yes":
            self._go()
        else:
            self.action_cancel()

    def action_cancel(self) -> None:
        # Esc počas prenosu ho najprv zruší (zariadenie dostane chybu), až potom zavrie okno.
        if self.running:
            self.cancelled = True
            return
        self.dismiss(None)

    def _go(self) -> None:
        if self.running:
            return
        tftp = devices().TFTP
        host = self.query_one("#host", Input).value.strip()
        name = self.query_one("#name", Input).value.strip()
        download = self.query_one("#download", Checkbox).value
        try:
            port = int(self.query_one("#port", Input).value.strip())
            if not 1 <= port <= 65535:
                raise ValueError
        except ValueError:
            self._status(T("Port je číslo od 1 do 65535."))
            return
        if not host:
            self._status(T("Zadajte adresu zariadenia, napr. 192.168.1.1."))
            return
        if not name:
            self._status(T("Zadajte názov súboru v zariadení."))
            return
        target = None
        if download:
            local = tftp.local_name(name)
            if not local:
                self._status(T("Zadajte názov súboru v zariadení."))
                return
            target = os.path.join(self.folder, local)
            if os.path.isdir(target):
                self._status(T("V priečinku je podpriečinok s menom „%s“ – zvoľte iný názov.") % local)
                return
            if os.path.lexists(target):
                self.app.push_screen(Confirm(T("„%s“ už v priečinku je") % local, T("Prepísať ho súborom zo zariadenia?"),
                                             T("Prepísať"), danger=True),
                                     lambda yes: yes and self._start(host, port, name, target))
                return
        elif not self.file:
            self._status(T("Označte v paneli súbor, ktorý sa má odoslať."))
            return
        self._start(host, port, name, target)

    def _start(self, host: str, port: int, name: str, target: str | None) -> None:
        self.running, self.cancelled = True, False
        self.query_one("#yes", Button).disabled = True
        self._status(T("Sťahujem…") if target else T("Odosielam…"))
        self._transfer(host, port, name, target)

    @work(thread=True)
    def _transfer(self, host: str, port: int, name: str, target: str | None) -> None:
        module = devices()

        def report(done, _total) -> None:
            self.app.call_from_thread(self._status, (T("Sťahujem…") if target else T("Odosielam…")) + " " + human(done))
        failure = None
        try:
            if target:
                module.TFTP.get(name, host, port, target, report, lambda: self.cancelled)
            else:
                module.TFTP.put(self.file, host, port, name, report, lambda: self.cancelled)
        except module.TFTPFailed as problem:
            failure = str(problem)
        except OSError as problem:
            failure = problem.strerror or str(problem)
        self.app.call_from_thread(self._finished, failure, target)

    def _finished(self, failure: str | None, target: str | None) -> None:
        self.running = False
        self.query_one("#yes", Button).disabled = False
        if failure:
            self._status("✗ " + failure)
        elif target:
            self._status(T("✓ Stiahnuté do „%s“.") % os.path.basename(target))
            self.app.action_refresh()  # type: ignore[attr-defined]
        else:
            self._status(T("✓ Odoslané."))


class SerialScreen(Dialog):
    """Sériová konzola switcha, routera a pod. cez USB kábel: výber kábla a rýchlosti (alebo zistiť automaticky),
    záznam relácie do priečinka panela. Konzola (tio, picocom, minicom, screen) beží v tomto termináli – panely sa
    zatiaľ skryjú a po jej ukončení sa vrátia. Na Windowse sa otvorí PuTTY. Ako okno appky (rsc_devices)."""
    DEFAULT_CSS = """
    SerialScreen OptionList { height: auto; max-height: 8; }
    SerialScreen Checkbox { height: auto; border: none; padding: 0; margin: 0; }
    SerialScreen .sub { margin-top: 1; text-style: bold; }
    SerialScreen #status { margin-top: 1; height: auto; }
    """

    def __init__(self, folder: str | None):
        super().__init__()
        self.folder = folder
        self.ports = devices().SerialConsole.ports()
        self.running = False
        self.closed = False

    def compose(self) -> ComposeResult:
        module = devices()
        with Vertical():
            yield Static(Text(T("Sériová konzola")), classes="title")
            yield Static(Text(T("Kábel:")), classes="sub")
            yield OptionList(*[Option(Text(core.safe(label)), id=path) for path, label in self.ports], id="port")
            yield Static(Text(T("Rýchlosť:")), classes="sub")
            yield OptionList(Option(Text(T("Zistiť automaticky")), id="0"),
                             *[Option(Text(f"{speed} b/s"), id=str(speed)) for speed in module.SerialConsole.SPEEDS],
                             id="speed")
            yield Checkbox(T("Zaznamenať reláciu do súboru v priečinku panela"), value=False, id="log",
                           disabled=not self.folder)
            yield Static(Text(""), id="status")
            with Horizontal(classes="buttons"):
                yield Button(T("Zavrieť"), id="no")
                yield Button(T("Otvoriť konzolu"), id="yes", variant="primary")

    def on_mount(self) -> None:
        self.query_one("#port", OptionList).highlighted = 0
        self.query_one("#speed", OptionList).highlighted = 0
        self.query_one("#port", OptionList).focus()

    def _status(self, text: str) -> None:
        self.query_one("#status", Static).update(Text(core.safe(text)))

    def action_cancel(self) -> None:
        self.closed = True
        self.dismiss(None)

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "yes":
            self._open()
        else:
            self.action_cancel()

    def _open(self) -> None:
        if self.running:
            return
        console = devices().SerialConsole
        ports, speeds = self.query_one("#port", OptionList), self.query_one("#speed", OptionList)
        if ports.highlighted is None:
            return
        port = self.ports[ports.highlighted][0]
        chosen = 0 if speeds.highlighted in (None, 0) else console.SPEEDS[speeds.highlighted - 1]
        tool = console.tool()
        if not tool:
            self._status(T("Chýba program na sériovú konzolu. Nainštalujte PuTTY (winget install PuTTY.PuTTY).") if core.ON_WINDOWS
                         else T("Chýba program na sériovú konzolu. Nainštalujte napr. tio: sudo apt install tio (alebo picocom, minicom, screen)."))
            return
        if not core.ON_WINDOWS and not os.access(port, os.R_OK | os.W_OK):
            self._status("✗ " + console.access_hint(port))
            return
        log = (console.free_log_path(self.folder, port)
               if self.folder and self.query_one("#log", Checkbox).value else None)
        if chosen:
            self.dismiss((tool, port, chosen, log))
            return
        self.running = True
        self.query_one("#yes", Button).disabled = True
        self._status(T("Zisťujem rýchlosť linky…"))
        self._detect(tool, port, log)

    @work(thread=True)
    def _detect(self, tool: str, port: str, log: str | None) -> None:
        module = devices()
        try:
            speed, preview = module.SerialConsole.detect(port, lambda: self.closed)
            failure = None
        except (module.SerialFailed, OSError) as problem:
            speed, preview, failure = None, "", str(problem)
        if not self.closed:
            self.app.call_from_thread(self._detected, tool, port, log, speed, preview, failure)

    def _detected(self, tool, port, log, speed, preview, failure) -> None:
        self.running = False
        self.query_one("#yes", Button).disabled = False
        if failure:
            self._status("✗ " + failure)
            return
        # Bez odpovede zariadenia 9600 b/s (Cisco, HP/Aruba, Juniper a väčšina switchov) – ako okno appky.
        self.dismiss((tool, port, speed or 9600, log))


class TransferDialog(Dialog):
    """F5/F6: cieľ a voľby prenosu (nanečisto, bez overenia, len novšie, preskočiť existujúce, kompresia,
    obmedzenie rýchlosti, vynechať). Voľby sa nepamätajú – každý prenos začína s bezpečnými predvoľbami."""
    DEFAULT_CSS = """
    TransferDialog Checkbox { height: auto; border: none; padding: 0; margin: 0; }
    TransferDialog .row { height: auto; }
    TransferDialog .row Input { width: 1fr; }
    TransferDialog .lbl { width: 36; padding-top: 1; }
    """

    def __init__(self, title: str, label, destination: str, ok: str):
        super().__init__()
        self.title_text, self.label, self.destination, self.ok = title, label, destination, ok

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(self.title_text), classes="title")
            yield Static(self.label if isinstance(self.label, Text) else Text(self.label))
            yield Input(value=self.destination, id="destination")
            yield Checkbox(T("Len vyskúšať nanečisto (nič sa neprenesie)"), id="dry")
            yield Checkbox(T("Neoverovať obsah kontrolnými súčtami (rýchlejšie)"), id="noverify")
            yield Checkbox(T("Prepísať len staršie súbory v cieli"), id="update")
            yield Checkbox(T("Preskočiť súbory, ktoré v cieli už sú"), id="skip")
            yield Checkbox(T("Kompresia pri prenose (pomalé siete)"), id="compress")
            with Horizontal(classes="row"):
                yield Static(Text(T("Obmedziť rýchlosť (MB/s):")), classes="lbl")
                yield Input(placeholder=T("bez obmedzenia"), id="bw")
            with Horizontal(classes="row"):
                yield Static(Text(T("Vynechať (napr. *.tmp .DS_Store):")), classes="lbl")
                yield Input(id="exclude")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                yield Button(self.ok, id="yes", variant="primary")

    def on_mount(self) -> None:
        self.query_one("#destination", Input).focus()

    def _finish(self) -> None:
        bw_text = self.query_one("#bw", Input).value.strip().replace(",", ".")
        try:
            bw = float(bw_text) if bw_text else 0.0
            if bw < 0:
                raise ValueError
        except ValueError:
            self.app.notify(T("Rýchlosť musí byť číslo v MB/s."), severity="error", markup=False)
            return
        self.dismiss({
            "destination": self.query_one("#destination", Input).value.strip(),
            "dry": self.query_one("#dry", Checkbox).value, "noverify": self.query_one("#noverify", Checkbox).value,
            "update": self.query_one("#update", Checkbox).value, "skip": self.query_one("#skip", Checkbox).value,
            "compress": self.query_one("#compress", Checkbox).value, "bw": bw,
            "exclude": self.query_one("#exclude", Input).value.split(),
        })

    def on_input_submitted(self, _event: Input.Submitted) -> None:
        self._finish()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "yes":
            self._finish()
        else:
            self.dismiss(None)


class SearchScreen(Dialog):
    """Alt+F7: hľadanie súborov v priečinku panela (aj na serveri); výsledky sa ukážu v paneli ako zoznam."""

    def __init__(self, folder: str, remote: bool):
        super().__init__()
        self.folder, self.remote = folder, remote

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Hľadať súbory") + " – " + core.safe(display_path(self.folder))), classes="title")
            yield Static(Text(T("Názov (masky, napr. *.jpg *.png):")))
            yield Input(value="*", id="mask")
            yield Static(Text(T("Obsahuje text (nepovinné):")))
            yield Input(id="text")
            yield Checkbox(T("Aj v podpriečinkoch"), value=True, id="deep")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                yield Button(T("Hľadať"), id="yes", variant="primary")

    def on_mount(self) -> None:
        self.query_one("#mask", Input).focus()

    def _finish(self) -> None:
        masks = self.query_one("#mask", Input).value.replace(";", " ").split() or ["*"]
        self.dismiss({"masks": masks, "text": self.query_one("#text", Input).value,
                      "deep": self.query_one("#deep", Checkbox).value})

    def on_input_submitted(self, _event: Input.Submitted) -> None:
        self._finish()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "yes":
            self._finish()
        else:
            self.dismiss(None)


SEARCH_LIMIT = 5000


def name_matches(name: str, masks: list[str]) -> bool:
    """Masky ako filter panela: bez * ? [ sa hľadá časť mena; veľkosť písmen nehrá rolu."""
    low = name.casefold()
    for mask in masks:
        mask = mask.casefold()
        if not any(c in mask for c in "*?["):
            mask = f"*{mask}*"
        if fnmatch.fnmatchcase(low, mask):
            return True
    return False


def contains_text(path: str, needle: bytes) -> bool:
    """Obsahuje súbor text (UTF-8, bez ohľadu na veľkosť písmen ASCII)? Číta po blokoch, s prekryvom."""
    tail = b""
    try:
        with open(path, "rb") as handle:
            while True:
                block = handle.read(1 << 20)
                if not block:
                    return False
                if needle in (tail + block).lower():
                    return True
                tail = block[-len(needle):].lower()
    except OSError:
        return False


def search_local(base: str, masks: list[str], text: str, deep: bool, hidden: bool) -> tuple[list[dict], bool]:
    """Nájdené položky s menami relatívnymi k base; druhá hodnota = zoznam bol orezaný na SEARCH_LIMIT."""
    needle = text.encode("utf-8").lower() if text else b""
    found: list[dict] = []
    for folder, dirs, files in os.walk(base):
        if not hidden:
            dirs[:] = [d for d in dirs if not d.startswith(".")]
        dirs.sort(key=str.casefold)
        candidates = ([] if needle else [(d, True) for d in dirs]) + [(f, False) for f in sorted(files, key=str.casefold)]
        for name, folder_entry in candidates:
            if (not hidden and name.startswith(".")) or not name_matches(name, masks):
                continue
            path = os.path.join(folder, name)
            try:
                info = os.stat(path)
            except OSError:
                continue
            if needle and (not stat.S_ISREG(info.st_mode) or not contains_text(path, needle)):
                continue
            found.append({"name": os.path.relpath(path, base), "dir": folder_entry, "mtime": info.st_mtime,
                          "size": None if folder_entry else info.st_size})
            if len(found) >= SEARCH_LIMIT:
                return found, True
        if not deep:
            break
    return found, False


def safe_relative(path: str) -> bool:
    """Relatívna cesta bez „..“, prázdnych častí a riadiacich znakov – zostane vnútri priečinka hľadania."""
    if not path or path.startswith("/") or any(ord(c) < 32 for c in path):
        return False
    return all(part not in ("", ".", "..") for part in path.split("/"))


def search_remote_command(inner: str, masks: list[str], text: str, deep: bool, hidden: bool) -> str:
    """Príkaz find pre server (POSIX: -exec … {} +, bez GNU -printf); riadky „d cesta“ a „f cesta“."""
    names = " -o ".join(f"-iname {shlex.quote(m if any(c in m for c in '*?[') else f'*{m}*')}" for m in masks)
    prune = "" if hidden else "-name '.?*' -prune -o "
    depth = "" if deep else "-maxdepth 1 "
    start = f"cd -- {remote_arg(inner)} && " if inner else ""
    # Nečitateľné priečinky (find skončí s 1) nevadia – chybové hlásenia sa zahodia, nájdené ostanú. Položky sú
    # oddelené znakom NUL (meno súboru na serveri môže obsahovať nový riadok a podstrčiť tak falošnú položku).
    if text:
        action = f"-type f -exec grep -q -i -F -e {shlex.quote(text)} {{}} \\; -exec printf 'f %s\\0' {{}} +"
    else:
        action = "\\( -type d -exec printf 'd %s\\0' {} + -o -exec printf 'f %s\\0' {} + \\)"
    command = start + f"find . -mindepth 1 {depth}{prune}\\( {names} \\) {action} 2>/dev/null"
    return "sh -c " + shlex.quote(command)


class Job:
    """Jeden prenos vo fronte."""
    counter = 0

    def __init__(self, mode: str, sources: list[str], destination: str, arguments: list[str], title: str):
        Job.counter += 1
        self.id = Job.counter
        self.mode, self.sources, self.destination, self.arguments, self.title = mode, sources, destination, arguments, title
        self.state = "queued"      # queued, running, done, failed, cancelled
        self.paused = False
        self.text = ""
        self.percent: float | None = 0.0   # None = neznáme (neurčitý pruh)
        self.process: subprocess.Popen | None = None
        self.result: dict = {}
        self.cleanup: list[str] = []   # dočasné priečinky (rozbalené z archívu), zmažú sa po prenose
        # Fronta: či čaká vo fronte (inak sa spustí hneď), na ktoré prenosy čaká a či bol spustený z fronty.
        self.queued = False
        self.waits_for: set[int] = set()
        self.from_queue = False
        self.working = False   # jadro prenosu beží (aj po zrušení, kým naozaj neskončí)

    @property
    def active(self) -> bool:
        return self.state in ("queued", "running")

    @property
    def running_paused(self) -> bool:
        return self.state == "running" and self.paused


class TransfersScreen(ModalScreen):
    """Ctrl+T / F9 → Prenosy: fronta s priebehom; P pozastaviť/pokračovať, Delete zrušiť, X vymazať dokončené."""
    DEFAULT_CSS = """
    TransfersScreen { align: center middle; }
    TransfersScreen > Vertical { width: 96%; height: 80%; border: thick $primary; background: $surface; padding: 0 1; }
    TransfersScreen .title { text-style: bold; height: 1; margin: 1 0; }
    TransfersScreen DataTable { height: 1fr; }
    TransfersScreen .hint { height: 1; color: $text-muted; }
    """
    BINDINGS = [Binding("escape,ctrl+t,f10", "close", show=False), Binding("p", "pause", show=False),
                Binding("delete,c", "cancel_job", show=False), Binding("x", "clear", show=False),
                Binding("n", "start_now", show=False), Binding("minus", "earlier", show=False),
                Binding("plus,equals_sign", "later", show=False)]

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Prenosy")), classes="title")
            table = DataTable(cursor_type="row")
            table.add_column(T("Stav"), key="state", width=14)
            table.add_column(T("Prenos"), key="what")
            table.add_column(T("Priebeh"), key="text")
            yield table
            yield Static(Text(T("P pozastaviť / pokračovať · N spustiť hneď · - + posunúť vo fronte · Delete zrušiť · X vymazať dokončené · Esc")),
                         classes="hint")

    def on_mount(self) -> None:
        self.refresh_rows()
        self.set_interval(0.5, self.refresh_rows)
        self.query_one(DataTable).focus()

    def refresh_rows(self) -> None:
        table = self.query_one(DataTable)
        keep = table.cursor_row
        table.clear()
        states = {"queued": T("⏳ čaká"), "running": T("▶ beží"), "done": T("✓ hotovo"), "failed": T("✗ chyba"),
                  "cancelled": T("■ zrušené")}
        for job in self.app.jobs:  # type: ignore[attr-defined]
            state = T("⏸ pozastavené") if job.running_paused else states[job.state]
            table.add_row(Text(state), shown(job.title), shown(job.text), key=str(job.id))
        shred_states = {"running": T("▶ prepisujem"), "succeeded": T("✓ hotovo"), "failed": T("✗ chyba"),
                        "cancelled": T("■ zrušené")}
        for task in self.app.shred_tasks:  # type: ignore[attr-defined]
            table.add_row(Text(shred_states[task.state]), shown(task.title), shown(task.text), key=task.id)
        if table.row_count:
            table.move_cursor(row=min(keep, table.row_count - 1), animate=False)

    def selected_job(self):
        table = self.query_one(DataTable)
        if not table.row_count:
            return None
        key = table.coordinate_to_cell_key((table.cursor_row, 0)).row_key.value
        return next((j for j in self.app.jobs if str(j.id) == key), None)  # type: ignore[attr-defined]

    def selected_shred(self):
        table = self.query_one(DataTable)
        if not table.row_count:
            return None
        key = table.coordinate_to_cell_key((table.cursor_row, 0)).row_key.value
        return next((t for t in self.app.shred_tasks if t.id == key), None)  # type: ignore[attr-defined]

    def action_pause(self) -> None:
        job = self.selected_job()
        if job:
            self.app.toggle_pause(job)  # type: ignore[attr-defined]

    def action_cancel_job(self) -> None:
        task = self.selected_shred()
        if task:
            task.cancelled = True
            return
        job = self.selected_job()
        if job:
            self.app.cancel_job(job)  # type: ignore[attr-defined]
            self.refresh_rows()

    def action_start_now(self) -> None:
        job = self.selected_job()
        if job:
            self.app.start_now(job)  # type: ignore[attr-defined]
            self.refresh_rows()

    def action_earlier(self) -> None:
        self._move(-1)

    def action_later(self) -> None:
        self._move(1)

    def _move(self, delta: int) -> None:
        job = self.selected_job()
        if job and self.app.move_in_queue(job, delta):  # type: ignore[attr-defined]
            self.refresh_rows()
            table = self.query_one(DataTable)
            table.move_cursor(row=table.get_row_index(str(job.id)), animate=False)

    def action_clear(self) -> None:
        self.app.jobs[:] = [j for j in self.app.jobs if j.active or j.working]  # type: ignore[attr-defined]
        self.app.shred_tasks[:] = [t for t in self.app.shred_tasks if t.active]  # type: ignore[attr-defined]
        self.refresh_rows()

    def action_close(self) -> None:
        self.dismiss(None)


# MARK: - Hromadné premenovanie (rovnaké pravidlo ako okno appky: rename_rule v rsync_commander.py) ----

def rename_rule(names: list[str], mask: str, find: str, replace: str, regex: bool,
                counter_start: int, digits: int, letter_case: int) -> list[str] | None:
    """Nové názvy podľa masky ([N] pôvodný názov bez prípony, [C] počítadlo), nahradenia a veľkosti písmen.
    Pri neplatnom regulárnom výraze None."""
    import re
    pattern = None
    template = replace
    if regex and find:
        try:
            pattern = re.compile(find)
        except re.error:
            return None
        template = re.sub(r"\$(\d+)", r"\\g<\1>", replace.replace("\\", "\\\\"))
    results = []
    for index, name in enumerate(names):
        stem_part, dot, ext = name.rpartition(".")
        hidden = dot == "." and stem_part == ""
        if not dot or hidden or not ext:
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


RENAME_PRESETS = (
    ("Očíslovať podľa poradia", "IMG_4821.jpg → Dovolenka 01.jpg", {"mask": "Názov [C]"}),
    ("Pridať text pred názov", "správa.pdf → 2026 správa.pdf", {"mask": "Text [N]"}),
    ("Pridať text za názov", "správa.pdf → správa kópia.pdf", {"mask": "[N] text"}),
    ("Odstrániť alebo nahradiť časť názvu", "IMG_4821.jpg → Foto 4821.jpg", {"find": "IMG_", "replace": "Foto "}),
    ("Podčiarkovníky a bodky na medzery", "Moj.novy_subor.txt → Moj novy subor.txt", {"find": "[._]+", "replace": " ", "regex": True}),
    ("Nechať z názvu len číslo", "scan_0042_final.pdf → 0042.pdf", {"find": "^.*?(\\d+).*$", "replace": "$1", "regex": True}),
    ("Doplniť nulu pred jednociferné číslo", "kapitola 3.txt → kapitola 03.txt", {"find": "(?<!\\d)(\\d)(?!\\d)", "replace": "0$1", "regex": True}),
    ("Všetko malými písmenami", "FOTKA.JPG → fotka.jpg", {"letterCase": 1}),
)


def user_rename_presets() -> list[dict]:
    """Vlastné príklady z okna appky (rename-presets.json; na Linuxe v ~/.config/rsync-commander)."""
    if core.ON_MAC or core.ON_WINDOWS or rsc_paths.portable():
        path = core.data_dir() / "rename-presets.json"
    else:
        path = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "rsync-commander" / "rename-presets.json"
    try:
        items = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    return [i for i in items if isinstance(i, dict) and isinstance(i.get("title"), str)] if isinstance(items, list) else []


class RenameScreen(ModalScreen):
    """Ctrl+N: hromadné premenovanie s maskou, nahradením, počítadlom a veľkosťou písmen; ukážka starý → nový."""
    DEFAULT_CSS = """
    RenameScreen { align: center middle; }
    RenameScreen > Vertical { width: 96%; height: 90%; border: thick $primary; background: $surface; padding: 0 1; }
    RenameScreen .title { text-style: bold; height: 1; margin: 1 0 0 0; }
    RenameScreen .row { height: auto; }
    RenameScreen .row Input { width: 1fr; }
    RenameScreen .lbl { width: 14; padding-top: 1; }
    RenameScreen DataTable { height: 1fr; margin-top: 1; }
    RenameScreen .buttons { height: auto; align-horizontal: right; }
    RenameScreen Button { margin-left: 1; }
    RenameScreen Checkbox { border: none; }
    """
    BINDINGS = [Binding("escape", "cancel", show=False)]

    def __init__(self, names: list[str], existing: set[str]):
        super().__init__()
        self.names = names
        self.existing = set(existing)                       # skutočné mená v priečinku
        self.taken = {n.casefold() for n in existing}
        self.results: list[str] | None = None
        self.presets = [(T(t), T(e), v) for t, e, v in RENAME_PRESETS] + [
            (p["title"], str(p.get("example", "")), p) for p in user_rename_presets()]

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Hromadné premenovanie (%d)") % len(self.names)), classes="title")
            yield OptionList(*[Option(Text.assemble(t, ("  " + e, "dim")), id=str(i)) for i, (t, e, _v) in enumerate(self.presets)],
                             id="presets")
            with Horizontal(classes="row"):
                yield Static(Text(T("Maska:")), classes="lbl")
                yield Input("[N]", id="mask", placeholder=T("[N] = pôvodný názov, [C] = počítadlo"))
            with Horizontal(classes="row"):
                yield Static(Text(T("Nahradiť:")), classes="lbl")
                yield Input(id="find", placeholder=T("text, ktorý sa má v názve nahradiť"))
                yield Input(id="replace", placeholder=T("čím (prázdne = odstrániť)"))
            with Horizontal(classes="row"):
                yield Checkbox(T("Regulárny výraz"), id="regex")
                yield Static(Text(T("Počítadlo od:")), classes="lbl")
                yield Input("1", id="start")
                yield Static(Text(T("Číslic:")), classes="lbl")
                yield Input("2", id="digits")
                yield Checkbox(T("malé písmená"), id="lower")
                yield Checkbox(T("VEĽKÉ PÍSMENÁ"), id="upper")
            table = DataTable(cursor_type="row", id="preview")
            table.add_column(T("Teraz"), key="old")
            table.add_column(T("Nový názov"), key="new")
            yield table
            yield Static(Text(""), id="problem")
            with Horizontal(classes="buttons"):
                yield Button(T("Zrušiť"), id="no")
                yield Button(T("Premenovať"), id="yes", variant="primary")

    def on_mount(self) -> None:
        self.query_one("#presets", OptionList).styles.height = min(len(self.presets) + 2, 8)
        self.update_preview()
        self.query_one("#mask", Input).focus()

    def values(self) -> list[str] | None:
        def number(widget_id: str, default: int) -> int:
            try:
                return int(self.query_one(widget_id, Input).value.strip())
            except ValueError:
                return default
        case = 2 if self.query_one("#upper", Checkbox).value else 1 if self.query_one("#lower", Checkbox).value else 0
        return rename_rule(self.names, self.query_one("#mask", Input).value, self.query_one("#find", Input).value,
                           self.query_one("#replace", Input).value, self.query_one("#regex", Checkbox).value,
                           number("#start", 1), number("#digits", 2), case)

    def problem(self, results: list[str] | None) -> str:
        if results is None:
            return T("Neplatný regulárny výraz.")
        if any(not r or "/" in r or (core.ON_WINDOWS and "\\" in r) or r in (".", "..") for r in results):
            return T("Niektorý nový názov je prázdny alebo obsahuje lomku.")
        if len({r.casefold() for r in results}) != len(results):
            return T("Dve položky by dostali rovnaký názov.")
        selected = set(self.names)
        selected_cf = {n.casefold() for n in self.names}
        # Iná položka s presne týmto menom (aj pri zmene len veľkosti písmen – na disku, ktorý ju rozlišuje, by
        # sa „Foto.jpg“ prepísala), alebo s menom, ktoré sa líši len veľkosťou (disk, ktorý ju nerozlišuje).
        clash = next((r for r, old in zip(results, self.names) if r != old and (
            (r in self.existing and r not in selected)
            or (r.casefold() in self.taken and r.casefold() != old.casefold() and r.casefold() not in selected_cf))), None)
        if clash:
            return T("Položka s názvom %s už v priečinku je.") % core.safe(clash)
        return ""

    def update_preview(self) -> None:
        results = self.values()
        table = self.query_one("#preview", DataTable)
        table.clear()
        for index, old in enumerate(self.names):
            new = results[index] if results else ""
            table.add_row(shown(old), Text(core.safe(new), style="bold" if new != old else "dim"))
        problem = self.problem(results)
        self.query_one("#problem", Static).update(Text(problem, style="bold red"))
        self.query_one("#yes", Button).disabled = bool(problem) or results == self.names

    def on_input_changed(self, _event: Input.Changed) -> None:
        self.update_preview()

    def on_checkbox_changed(self, event: Checkbox.Changed) -> None:
        if event.value and event.checkbox.id in ("lower", "upper"):
            other = "#upper" if event.checkbox.id == "lower" else "#lower"
            self.query_one(other, Checkbox).value = False
        self.update_preview()

    def on_option_list_option_selected(self, event: OptionList.OptionSelected) -> None:
        values = self.presets[int(event.option.id)][2]
        self.query_one("#mask", Input).value = str(values.get("mask", "[N]"))
        self.query_one("#find", Input).value = str(values.get("find", ""))
        self.query_one("#replace", Input).value = str(values.get("replace", ""))
        self.query_one("#regex", Checkbox).value = bool(values.get("regex", False))
        self.query_one("#start", Input).value = str(values.get("counterStart", "1"))
        self.query_one("#digits", Input).value = str(values.get("digits", "2"))
        case = values.get("letterCase", 0)
        self.query_one("#lower", Checkbox).value = case == 1
        self.query_one("#upper", Checkbox).value = case == 2
        self.query_one("#mask", Input).focus()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "yes":
            results = self.values()
            if results and not self.problem(results):
                self.dismiss(results)
        else:
            self.dismiss(None)

    def action_cancel(self) -> None:
        self.dismiss(None)


class DuplicatesScreen(ModalScreen):
    """Duplikáty (rovnaký obsah podľa SHA-256) v priečinku a podpriečinkoch. Medzera označí, A označí v každej
    skupine všetky okrem prvého, Delete zmaže označené (po potvrdení)."""
    DEFAULT_CSS = """
    DuplicatesScreen { align: center middle; }
    DuplicatesScreen > Vertical { width: 96%; height: 90%; border: thick $primary; background: $surface; padding: 0 1; }
    DuplicatesScreen .title { text-style: bold; height: 1; margin: 1 0; }
    DuplicatesScreen DataTable { height: 1fr; }
    DuplicatesScreen .hint { height: 1; color: $text-muted; }
    """
    BINDINGS = [Binding("escape", "close", show=False), Binding("space", "toggle", show=False),
                Binding("a", "auto", show=False), Binding("delete,f8", "delete", show=False),
                Binding("p", "to_pane", show=False)]

    def __init__(self, base: str, groups: list[list[tuple[str, int]]], digests: dict[str, tuple] | None = None):
        super().__init__()
        self.base, self.groups = base, groups
        self.digests = digests or {}   # cesta → (zariadenie, inode, veľkosť, SHA-256) z hľadania
        self.marked: set[str] = set()

    def compose(self) -> ComposeResult:
        with Vertical():
            wasted = sum(size * (len(group) - 1) for group in self.groups for size in [group[0][1]])
            yield Static(Text(T("Duplikáty v %s: %d skupín, zbytočne %s") % (core.safe(display_path(self.base)), len(self.groups),
                                                                         human(wasted))), classes="title")
            table = DataTable(cursor_type="row")
            table.add_column(T("Skupina"), key="group", width=8)
            table.add_column(T("Súbor"), key="path")
            table.add_column(Text(T("Veľkosť"), justify="right"), key="size", width=10)
            yield table
            yield Static(Text(T("Medzera označiť · A v každej skupine všetky okrem prvého · Delete zmazať označené · Esc zavrieť")
                              + " · " + T("P všetky do panela")), classes="hint")

    def on_mount(self) -> None:
        self.refresh_rows()
        self.query_one(DataTable).focus()

    def refresh_rows(self) -> None:
        table = self.query_one(DataTable)
        row = table.cursor_row
        table.clear()
        for number, group in enumerate(self.groups, 1):
            for path, size in group:
                style = "bold red" if path in self.marked else ""
                relative = os.path.relpath(path, self.base)
                table.add_row(Text(str(number), style=style), Text(("✗ " if path in self.marked else "  ") + core.safe(relative), style=style),
                              Text(human(size), justify="right", style=style), key=path)
        if table.row_count:
            table.move_cursor(row=min(row, table.row_count - 1), animate=False)

    def current(self) -> str | None:
        table = self.query_one(DataTable)
        if not table.row_count:
            return None
        return table.coordinate_to_cell_key((table.cursor_row, 0)).row_key.value

    def action_toggle(self) -> None:
        path = self.current()
        if path:
            self.marked ^= {path}
            self.refresh_rows()
            self.query_one(DataTable).action_cursor_down()

    def action_auto(self) -> None:
        self.marked = {path for group in self.groups for path, _size in group[1:]}
        self.refresh_rows()

    def action_delete(self) -> None:
        if not self.marked:
            return
        # V žiadnej skupine nesmú zmiznúť všetky kópie.
        if any(all(path in self.marked for path, _ in group) for group in self.groups):
            self.app.notify(T("V niektorej skupine sú označené všetky kópie – jedna musí ostať."), severity="error", markup=False)
            return

        def verified(path: str) -> bool:
            group = next(g for g in self.groups if any(p == path for p, _ in g))
            keepers = [p for p, _ in group if p not in self.marked]
            return self.unchanged(path) and any(self.unchanged(p) for p in keepers)

        def confirmed(yes) -> None:
            if yes == "extra":
                # Prepísať a zmazať: najprv tá istá kontrola ako pri mazaní; okno sa zavrie (zoznam sa potom načíta nanovo).
                paths = sorted(self.marked)
                if not all(verified(path) for path in paths):
                    self.app.notify(T("medzitým sa zmenil, nezmazaný"), severity="error", markup=False)
                    return
                app = self.app
                self.dismiss(None)
                app._shred_prepare(app.active, paths, lambda: [p for p in paths if not verified(p)])
                return
            if not yes:
                return
            failed = []
            for path in sorted(self.marked):
                group = next(g for g in self.groups if any(p == path for p, _ in g))
                keepers = [p for p, _ in group if p not in self.marked]
                # Medzi hľadaním a mazaním sa mohlo čokoľvek zmeniť: maže sa len súbor, ktorý je stále ten istý
                # (bez odkazu, v tomto priečinku, rovnaký inode, veľkosť aj obsah), a len keď ostáva nezmenená kópia.
                if not self.unchanged(path) or not any(self.unchanged(p) for p in keepers):
                    failed.append(f"{path}: {T('medzitým sa zmenil, nezmazaný')}")
                    continue
                try:
                    os.remove(path)
                except OSError as problem:
                    failed.append(f"{path}: {problem}")
            self.groups = [[item for item in group if item[0] not in self.marked or any(item[0] in f for f in failed)]
                           for group in self.groups]
            self.groups = [group for group in self.groups if len(group) > 1]
            self.marked.clear()
            self.refresh_rows()
            if failed:
                self.app.notify(core.safe("\n".join(failed[:5])), severity="error", markup=False)
        self.app.push_screen(Confirm(T("Zmazať"), T("Zmazať označené duplikáty (%d)? Nedá sa to vrátiť.") % len(self.marked),
                                     T("Zmazať"), danger=True,
                                     extra=T("Prepísať a zmazať…") if core.shred_offered() else None), confirmed)

    def unchanged(self, path: str) -> bool:
        known = self.digests.get(path)
        if known is None:
            return False
        try:
            real_base = os.path.realpath(self.base)
            if os.path.realpath(path) != os.path.join(os.path.realpath(os.path.dirname(path)), os.path.basename(path)) \
                    or not os.path.realpath(path).startswith(real_base.rstrip(os.sep) + os.sep):
                return False
            info = os.lstat(path)
            if stat.S_ISLNK(info.st_mode) or (info.st_dev, info.st_ino, info.st_size) != known[:3]:
                return False
            return file_sha256(path) == known[3]
        except OSError:
            return False

    def action_close(self) -> None:
        self.dismiss(None)

    def action_to_pane(self) -> None:
        """Všetky súbory zo všetkých skupín do panela ako zoznam (kopírovať, presunúť, zmazať ako v priečinku)."""
        self.dismiss([path for group in self.groups for path, _size in group])


def file_sha256(path: str) -> str:
    import hashlib
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def find_duplicates(base: str, hidden: bool, digests: dict | None = None) -> list[list[tuple[str, int]]]:
    """Súbory s rovnakým obsahom: najprv rovnaká veľkosť, potom SHA-256 (prázdne súbory a odkazy sa preskočia)."""
    import hashlib
    by_size: dict[int, list[str]] = {}
    for folder, dirs, files in os.walk(base):
        if not hidden:
            dirs[:] = [d for d in dirs if not d.startswith(".")]
        for name in files:
            if not hidden and name.startswith("."):
                continue
            path = os.path.join(folder, name)
            try:
                if os.path.islink(path):
                    continue
                size = os.path.getsize(path)
            except OSError:
                continue
            if size > 0:
                by_size.setdefault(size, []).append(path)
    groups = []
    for size, paths in by_size.items():
        if len(paths) < 2:
            continue
        by_hash: dict[str, list[str]] = {}
        for path in paths:
            try:
                info = os.lstat(path)
                value = file_sha256(path)
                by_hash.setdefault(value, []).append(path)
                if digests is not None:
                    digests[path] = (info.st_dev, info.st_ino, info.st_size, value)
            except OSError:
                continue
        groups += [[(p, size) for p in sorted(same)] for same in by_hash.values() if len(same) > 1]
    return sorted(groups, key=lambda g: -g[0][1] * (len(g) - 1))


class Viewer(ModalScreen):
    """F3: obsah súboru len na čítanie (prvý 1 MB); binárny súbor ako hex."""
    DEFAULT_CSS = """
    Viewer { background: $background; }
    Viewer .title { dock: top; height: 1; background: $primary; color: $text; padding: 0 1; }
    Viewer TextArea { height: 1fr; }
    """
    BINDINGS = [Binding("escape,f3,f10,q", "close", show=False)]
    LIMIT = 1024 * 1024

    def __init__(self, title: str, data: bytes, truncated: bool):
        super().__init__()
        self.title_text, self.data, self.truncated = core.safe(title), data, truncated

    def compose(self) -> ComposeResult:
        note = ("  · " + T("Zobrazených je len prvých %s.") % human(self.LIMIT)) if self.truncated else ""
        yield Static(Text(self.title_text + note), classes="title")
        if b"\0" in self.data[:8192]:
            sample = self.data[:4096]
            lines = [T("Súbor je binárny – ukážka prvých bajtov:"), ""]
            for offset in range(0, len(sample), 16):
                chunk = sample[offset:offset + 16]
                printable = "".join(chr(b) if 32 <= b < 127 else "." for b in chunk)
                lines.append(f"{offset:08x}  {chunk.hex(' '):<47}  {printable}")
            text = "\n".join(lines)
        else:
            text = self.data.decode("utf-8", errors="replace")
        yield TextArea(core.safe(text).replace("\\x0a", "\n").replace("\\x09", "\t"), read_only=True,
                       show_line_numbers=True, soft_wrap=False)

    def action_close(self) -> None:
        self.dismiss(None)


def informer():
    """Spoločné jadro „Informácie“ (rsc_info.py – to isté ako v okne appky), s prekladom."""
    import rsc_info
    rsc_info.T = T
    return rsc_info


def _windows_registry_path() -> list[str]:
    """Windows: PATH používateľa a počítača z registra (rozbalené %PREMENNÉ%), ako windows_registry_path v okne appky."""
    try:
        import winreg  # type: ignore[import-not-found]
    except ImportError:
        return []
    found: list[str] = []
    for hive, sub in ((winreg.HKEY_CURRENT_USER, "Environment"),
                      (winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment")):
        try:
            with winreg.OpenKey(hive, sub) as key:
                value, _kind = winreg.QueryValueEx(key, "Path")
        except OSError:
            continue
        if isinstance(value, str):
            found += [os.path.expandvars(part.strip().strip('"')) for part in value.split(os.pathsep)]
    return found


def find_ffprobe() -> str | None:
    """ffprobe (súčasť ffmpeg) rovnako opatrne ako whisper_tool v okne: na Windowse nie shutil.which (hľadá aj v aktuálnom
    priečinku, takže podhodený ffprobe.exe by sa spustil), len položky PATH a známe priečinky s plnou cestou a len .exe."""
    if custom := rsc_paths.custom_tool("ffprobe"):   # vlastná cesta z Pomocných nástrojov (len keď prešla kontrolou)
        return custom
    if not core.ON_WINDOWS:
        home = os.path.expanduser("~")
        # Len položky PATH s plnou cestou: prázdna či „.“ by ffprobe hľadala v aktuálnom priečinku.
        entries = [e for e in os.environ.get("PATH", "").split(os.pathsep) if os.path.isabs(e)]
        found = shutil.which("ffprobe", path=os.pathsep.join(entries + [
            os.path.join(home, ".local", "bin"), os.path.join(home, "bin"), "/usr/local/bin", "/usr/bin"]))
        return os.path.abspath(found) if found else None
    home = os.path.expanduser("~")
    folders = [os.path.expandvars(e.strip().strip('"')) for e in os.environ.get("PATH", "").split(os.pathsep)]
    folders += _windows_registry_path()   # PATH z registra: ffmpeg nainštalovaný počas behu sa nájde bez reštartu
    folders += [os.path.join(home, ".local", "bin"), os.path.join(home, "bin")]
    local = os.environ.get("LOCALAPPDATA")
    if local:
        folders += [os.path.join(local, "whisper.cpp"), os.path.join(local, "whisper.cpp", "bin"),
                    os.path.join(local, "whisper.cpp", "rsync-commander"),
                    os.path.join(local, "Microsoft", "WinGet", "Links")]
    here = os.path.normcase(os.path.realpath(os.getcwd()))
    for folder in folders:
        if not folder or not os.path.isabs(folder) or not os.path.splitdrive(folder)[0] \
                or os.path.normcase(os.path.realpath(folder)) == here:
            continue
        candidate = os.path.join(folder, "ffprobe.exe")
        if os.path.isfile(candidate):
            return os.path.abspath(candidate)
    return None


class InfoScreen(Dialog):
    """Alt+Enter: informácie o súbore, priečinku alebo viacerých položkách. Čo siaha na disk (lstat, počítanie priečinka,
    ffprobe, EXIF), beží vo vlákne a zruší sa so zavretím okna; vzdialené panely, archívy a zoznamy výsledkov ukážu len to, čo
    vie výpis."""
    DEFAULT_CSS = """
    InfoScreen > Vertical { width: 100; }
    InfoScreen VerticalScroll { height: auto; max-height: 30; }
    """
    BINDINGS = [Binding("alt+enter,enter,q", "cancel", show=False)]

    def __init__(self, title: str, state: dict, job: tuple | None):
        super().__init__()
        self.title_text, self.state, self.job = title, state, job
        self.cancel = threading.Event()
        self.rows_shown: list = []

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(core.safe(self.title_text)), classes="title")
            with VerticalScroll():
                yield Static(Text(""), id="rows")

    def on_mount(self) -> None:
        self.call_after_refresh(self.start)   # až keď sú zložky z compose() pripojené

    def start(self) -> None:
        if self.cancel.is_set():
            return
        self.render_rows()
        if self.job is not None:
            self.run_job(self.job, self.cancel)

    def run_job(self, job: tuple, cancel: threading.Event) -> None:
        """Blokujúca práca beží v obyčajnom démonovom vlákne (Textual worker nie je démon a pri čakaní na disk by zdržal
        koniec `rscc ui`); výsledky sa doručia cez call_from_thread, zastarané (iné `cancel`) sa zahodia."""
        app = self.app
        threading.Thread(target=self._run_job_thread, args=(app, job, cancel), daemon=True).start()

    def _run_job_thread(self, app, job: tuple, cancel: threading.Event) -> None:
        module = informer()

        def emit(stage: str, data) -> None:
            if cancel.is_set():
                return
            try:
                app.call_from_thread(self.delivered, cancel, stage, data)
            except Exception:  # noqa: BLE001 – aplikácia už končí
                pass
        try:
            if job[0] == "single":
                module.job_single(job[1], job[2], find_ffprobe, cancel, emit)
            else:
                module.job_multi(job[1], cancel, emit)
        except Exception:  # noqa: BLE001 – chyba pri jednej položke nesmie zhodiť rozhranie; riadky z výpisu ostanú
            pass

    def delivered(self, cancel: threading.Event, stage: str, data) -> None:
        if cancel is not self.cancel or cancel.is_set():
            return
        informer().apply_stage(self.state, stage, data)
        self.render_rows()

    def render_rows(self) -> None:
        from rich.table import Table
        rows = informer().state_rows(self.state, human=human,
                                     fmt_time=lambda t: time.strftime("%Y-%m-%d %H:%M", time.localtime(t)))
        grid = Table.grid(padding=(0, 1), expand=True)
        grid.add_column(justify="right", no_wrap=True, style="dim")
        grid.add_column(overflow="fold", ratio=1)
        for label, value in rows:
            grid.add_row(Text(core.safe(label)), Text("\n".join(core.safe(line) for line in value.split("\n"))))
        self.rows_shown = rows
        found = self.query("#rows")
        if found:
            found.first(Static).update(grid)

    def on_unmount(self) -> None:
        self.cancel.set()

    def action_cancel(self) -> None:
        self.cancel.set()
        self.dismiss(None)


# MARK: - Poslať do TV alebo projektora (rsc_cast.py) ------------------------------------------------

class CastDevicesScreen(Dialog):
    """Výber televízora alebo projektora: zoznam sa plní naživo, hľadanie beží v démonovom vlákne (call_from_thread);
    zastaralé nálezy (iné číslo hľadania) sa zahodia. Názvy zo siete idú vždy ako čistý text (core.safe + Text)."""
    DEFAULT_CSS = """
    CastDevicesScreen > Vertical { width: 80; }
    CastDevicesScreen OptionList { height: auto; min-height: 3; max-height: 12; }
    CastDevicesScreen #status { margin-bottom: 1; }
    """
    BINDINGS = [Binding("r", "search", show=False)]

    def __init__(self, engine, last: dict, transcode: bool = False):
        super().__init__()
        self.engine, self.last, self.transcode = engine, last, transcode
        self.devices: list[dict] = []
        self.gen = 0
        self.searching = False

    def compose(self) -> ComposeResult:
        with Vertical():
            yield Static(Text(T("Poslať do TV alebo projektora")), classes="title")
            yield Static(Text(""), id="status")
            yield OptionList(id="devices")
            yield Checkbox(T("Previesť pre TV (ak súbor nejde prehrať)"), self.transcode, id="transcode")
            with Horizontal(classes="buttons"):
                yield Button(T("Hľadať znova (R)"), id="again")
                yield Button(T("Poslať"), id="send", variant="primary", disabled=True)
                yield Button(T("Zrušiť"), id="no")

    def on_mount(self) -> None:
        self.query_one(OptionList).focus()
        self.action_search()

    def action_search(self) -> None:
        if self.searching:
            return
        self.gen += 1
        gen, app = self.gen, self.app
        self.searching = True
        self.devices.clear()
        self.query_one(OptionList).clear_options()
        self.query_one("#send", Button).disabled = True
        self.query_one("#again", Button).disabled = True
        self.query_one("#status", Static).update(Text(T("Hľadám televízory a projektory v sieti…")))

        def work() -> None:
            def deliver(function, *args) -> None:
                try:
                    app.call_from_thread(function, gen, *args)
                except Exception:  # noqa: BLE001 – aplikácia už končí
                    pass
            try:
                self.engine.discover(on_device=lambda device: deliver(self.found, device))
            except Exception:  # noqa: BLE001 – chyba hľadania = prázdny zoznam
                pass
            deliver(self.searched)
        threading.Thread(target=work, daemon=True).start()

    def found(self, gen: int, device) -> None:
        if gen != self.gen or not isinstance(device, dict) or any(d.get("id") == device.get("id") for d in self.devices):
            return
        self.devices.append(device)
        kind = "Chromecast" if device.get("kind") == "chromecast" else "DLNA"
        model = core.safe(str(device.get("model") or ""))
        name = core.safe(str(device.get("name") or device.get("host") or "?"))
        label = Text.assemble(name, ("  " + (model + " · " if model and model != name else "") + kind, "dim"))
        options = self.query_one(OptionList)
        options.add_option(Option(label, id=str(len(self.devices) - 1)))
        if options.highlighted is None or (self.last.get("id") and self.last.get("id") == device.get("id")):
            options.highlighted = len(self.devices) - 1
        self.query_one("#send", Button).disabled = False
        self.query_one("#status", Static).update(Text(T("Nájdené: %d") % len(self.devices)))

    def searched(self, gen: int) -> None:
        if gen != self.gen:
            return
        self.searching = False
        self.query_one("#again", Button).disabled = False
        if not self.devices:
            self.query_one("#status", Static).update(Text(T(
                "Nenašiel sa žiadny televízor ani projektor. Počítač aj zariadenie musia byť v tej istej sieti a firewall nesmie blokovať prichádzajúce spojenia. Podporované sú zariadenia s DLNA a Chromecast.")))

    def choose(self) -> None:
        index = self.query_one(OptionList).highlighted
        if index is None or not 0 <= index < len(self.devices):
            return
        self.gen += 1   # oneskorené nálezy sa zahodia
        self.dismiss({"device": self.devices[index], "transcode": bool(self.query_one("#transcode", Checkbox).value)})

    def on_option_list_option_selected(self, _event) -> None:
        self.choose()

    def on_button_pressed(self, event: Button.Pressed) -> None:
        if event.button.id == "send":
            self.choose()
        elif event.button.id == "again":
            self.action_search()
        else:
            self.action_cancel()

    def action_cancel(self) -> None:
        self.gen += 1
        self.dismiss(None)


class CastControlScreen(Dialog):
    """Ovládanie prehrávania na TV (klávesy ako pri `rscc cast`). Relácia (rsc_cast.CastSession) beží vo vlastnom démonovom
    vlákne a jej stavy sem chodia cez call_from_thread; zatvorenie okna a koniec rscc ju zastavia."""
    DEFAULT_CSS = """
    CastControlScreen > Vertical { width: 90; }
    CastControlScreen #now { text-style: bold; }
    CastControlScreen #msg { color: $warning; }
    CastControlScreen #items { margin-top: 1; height: auto; max-height: 12; }
    CastControlScreen #keys { color: $text-muted; margin-top: 1; }
    CastControlScreen Input { display: none; }
    CastControlScreen Input.shown { display: block; }
    """
    BINDINGS = [Binding("space", "toggle", show=False), Binding("left", "seek(-10)", show=False),
                Binding("right", "seek(10)", show=False), Binding("down", "seek(-60)", show=False),
                Binding("up", "seek(60)", show=False), Binding("plus,equals_sign", "volume(5)", show=False),
                Binding("minus", "volume(-5)", show=False), Binding("m", "mute", show=False),
                Binding("n", "next", show=False), Binding("p", "previous", show=False), Binding("g", "jump", show=False),
                Binding("s,q,escape", "stop", show=False)]

    def __init__(self, engine, device: dict, paths: list[str], transcode: bool, notes: list[str] | None = None):
        super().__init__()
        self.engine, self.device, self.paths, self.transcode = engine, device, paths, transcode
        self.notes = notes or []
        self.latest: dict = {}
        self.titles: list[str] = []
        self.session = None
        self.closing = False
        self.stopped = False

    def compose(self) -> ComposeResult:
        name = core.safe(str(self.device.get("name") or self.device.get("host") or "?"))
        with Vertical():
            yield Static(Text(T("Na TV: %s") % name), classes="title")
            yield Static(Text(T("Pripájam sa k zariadeniu…")), id="now")
            yield Static(Text(""), id="bar")
            yield Static(Text("\n".join(core.safe(n) for n in self.notes)), id="notes")
            yield Static(Text(""), id="msg")
            yield Static(Text(""), id="items")
            yield Input(placeholder=T("Skok na čas (mm:ss alebo h:mm:ss, Enter): "), id="jump", disabled=True)   # kým sa nezadáva, nechytá klávesy
            yield Static(Text(T("Medzerník pauza · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- hlasitosť · m stlmiť · n/p ďalšie/predošlé · g skok na čas · s alebo q koniec")), id="keys")

    def on_mount(self) -> None:
        engine, app = self.engine, self.app

        def on_status(status: dict) -> None:   # z vlákna relácie
            if self.closing:
                return
            try:
                app.call_from_thread(self.show_status, status)
            except Exception:  # noqa: BLE001 – aplikácia už končí
                pass
        try:
            self.session = engine.CastSession(self.device, self.paths, ffmpeg=engine.find_tool("ffmpeg"), ffprobe=engine.find_tool("ffprobe"),
                                              on_status=on_status, transcode=self.transcode)
            # Počítač ostane hore po celý život procesu rscc (rovnako ako pri prenosoch), aj po "final" stave relácie.
            core.keep_awake()
            self.app.cast_screens.add(self)
            self.session.start()
        except Exception as problem:  # noqa: BLE001 – chyba sa ukáže v okne, zatvorí sa klávesom q
            self.query_one("#msg", Static).update(Text(T("Chyba: %s") % core.safe(str(problem))))

    def show_status(self, status) -> None:
        if self.closing or not isinstance(status, dict):
            return
        self.latest.update(status)
        if isinstance(status.get("items"), list):
            self.titles = [str(i.get("title", "")) for i in status["items"] if isinstance(i, dict)]
        state = self.latest
        self.query_one("#now", Static).update(Text(core.cast_line(state)))
        try:
            position, duration = float(state.get("position") or 0), float(state.get("duration") or 0)
        except (TypeError, ValueError):
            position = duration = 0.0
        width = 50
        filled = max(0, min(width, int(width * position / duration))) if duration > 0 else 0
        self.query_one("#bar", Static).update(Text(f"{core.clock(position)} {'█' * filled}{'░' * (width - filled)} {core.clock(duration or None)}"))
        message = T("Chyba: %s") % core.safe(str(state["error"])) if state.get("error") else ""
        if state.get("hint"):
            message += ("\n" if message else "") + core.safe(str(state["hint"]))
        self.query_one("#msg", Static).update(Text(message))
        index = state.get("index") if isinstance(state.get("index"), int) else -1
        if len(self.titles) > 1:
            first = max(0, min(index - 4, len(self.titles) - 10))
            rows = [("▶ " if n == index else "  ") + core.safe(title) for n, title in enumerate(self.titles) if first <= n < first + 10]
            self.query_one("#items", Static).update(Text("\n".join(rows)))

    def _call(self, name: str, *args) -> None:
        if self.session is not None and not self.closing:
            try:
                getattr(self.session, name)(*args)
            except Exception as problem:  # noqa: BLE001
                self.query_one("#msg", Static).update(Text(T("Chyba: %s") % core.safe(str(problem))))

    def action_toggle(self) -> None:
        self._call("toggle")

    def action_seek(self, seconds: int) -> None:
        self._call("seek_by", seconds)

    def action_volume(self, delta: int) -> None:
        self._call("volume_by", delta)

    def action_mute(self) -> None:
        self._call("mute", not self.latest.get("muted"))

    def action_next(self) -> None:
        self._call("next")

    def action_previous(self) -> None:
        self._call("previous")

    def action_jump(self) -> None:
        field = self.query_one("#jump", Input)
        field.value = ""
        field.disabled = False
        field.add_class("shown")
        field.focus()

    def on_input_submitted(self, event: Input.Submitted) -> None:
        target = core.parse_clock(event.value)
        self.hide_jump()
        if target is not None:
            self._call("seek_to", target)

    def hide_jump(self) -> None:
        field = self.query_one("#jump", Input)
        field.remove_class("shown")
        field.disabled = True
        self.set_focus(None)

    def action_stop(self) -> None:
        if self.query_one("#jump", Input).has_class("shown"):
            self.hide_jump()   # Esc pri zadávaní času len zruší zadávanie
            return
        self.shutdown()
        self.dismiss(None)

    def action_cancel(self) -> None:
        self.action_stop()

    def shutdown(self, wait: bool = False) -> None:
        """Zastaví TV, zavrie server a zmaže dočasné súbory; opakované volanie nič nerobí. S wait počká krátko (koniec rscc)."""
        session, self.closing = self.session, True
        self.app.cast_screens.discard(self)
        if session is not None and not self.stopped:
            self.stopped = True
            try:
                session.stop(wait=wait, timeout=3.0) if wait else session.stop()
            except Exception:  # noqa: BLE001
                pass

    def on_unmount(self) -> None:
        self.shutdown()


class HelpScreen(Viewer):
    def __init__(self):
        text = {"sk": HELP_SK, "fr": HELP_FR, "es": HELP_ES, "cs": HELP_CS, "pl": HELP_PL}.get(core.LANG_CODE, HELP_EN)
        super().__init__(T("Pomocník"), text.encode("utf-8"), False)


# MARK: - Panel ------------------------------------------------------------------------------------

class Pane(Vertical):
    DEFAULT_CSS = """
    Pane { width: 1fr; border: round $panel-lighten-2; }
    Pane .path { height: 1; padding: 0 1; color: $text-muted; }
    Pane.active .path { background: $block-cursor-background; color: $block-cursor-foreground; text-style: bold; }
    Pane DataTable { height: 1fr; scrollbar-size-vertical: 1; }
    Pane .info { height: 1; padding: 0 1; color: $text-muted; }
    """

    def __init__(self, path: str, side: str):
        super().__init__(id=side)
        self.path = path
        self.entries: list[dict] = []
        self.selected: set[str] = set()
        self.loading = False
        self.error = ""
        self.free = ""
        self.anchor: int | None = None
        self.all_entries: list[dict] = []      # všetko z priečinka; self.entries = po filtri a triedení
        self.sort_key = "name"                 # name, ext, size, mtime
        self.sort_reverse = False
        self.filter = ""                       # masky oddelené medzerou alebo ; (priečinky sa zobrazujú vždy)
        self.search = ""                       # rýchle hľadanie písaním
        self.search_at = 0.0
        self.dir_sizes: dict[str, int] = {}    # vypočítané veľkosti priečinkov (Ctrl+Medzera)
        self.archive: str | None = None        # otvorený archív (len na čítanie) a priečinok v ňom
        self.inner = ""
        self.marks: dict[str, str] = {}        # porovnanie panelov: meno → only / newer / older
        # Zoznam výsledkov (hľadanie, duplikáty): path = priečinok hľadania, mená položiek = cesty relatívne k nemu,
        # takže F3/F4/F5/F6/F8 fungujú ako v priečinku. back = kam sa vráti ⌫.
        self.virtual: dict | None = None

    def compose(self) -> ComposeResult:
        yield Static(Text(""), classes="path")
        table = DataTable(cursor_type="row", zebra_stripes=False, show_cursor=False)
        table.add_column(T("Názov"), key="name")
        table.add_column(Text(T("Veľkosť"), justify="right"), key="size", width=9)
        table.add_column(T("Zmenené"), key="mtime", width=16)
        yield table
        yield Static(Text(""), classes="info")

    @property
    def table(self) -> DataTable:
        return self.query_one(DataTable)

    @property
    def app_(self) -> "Commander":
        return self.app  # type: ignore[return-value]

    def on_resize(self, _event: events.Resize) -> None:
        self.populate(keep=True)

    def load(self, path: str | None = None, focus_name: str | None = None, archive: str | None = None,
             inner: str = "") -> None:
        if path is not None and self.virtual is not None:
            self.virtual = None
            self.selected.clear()
            self.dir_sizes.clear()
            self.marks.clear()
            self.all_entries = []
        if path is not None and (path != self.path or archive != self.archive):
            self.selected.clear()
            self.dir_sizes.clear()
            self.marks.clear()
            self.end_search()
            self.path = path
            self.archive, self.inner = archive, inner
        self.loading = True
        self.error = ""
        self.update_path()
        self.query_one(".info", Static).update(Text(T("Načítava sa…")))
        self._load(self.path, focus_name)

    def update_path(self) -> None:
        if self.virtual is not None:
            self.query_one(".path", Static).update(shown("🔍 " + self.virtual["title"] + " · " + display_path(self.path)))
        else:
            self.query_one(".path", Static).update(shown(display_path(self.path)))

    def show_virtual(self, title: str, base: str, entries: list[dict]) -> None:
        """Výsledky hľadania alebo duplikáty ako zoznam v paneli (mená = cesty relatívne k base)."""
        back = (self.path, self.current_name()) if self.virtual is None else self.virtual["back"]
        if self.archive:
            back = (os.path.dirname(self.archive), os.path.basename(self.archive))
        self.archive, self.inner = None, ""
        self.selected.clear()
        self.dir_sizes.clear()
        self.marks.clear()
        self.end_search()
        self.path = base
        self.virtual = {"title": title, "back": back}
        self.all_entries = entries
        self.loading, self.error, self.free = False, "", ""
        self.update_path()
        self.populate()
        self.table.move_cursor(row=1 if self.table.row_count > 1 else 0, animate=False)

    def virtual_renamed(self, old: str, new: str) -> None:
        for entry in self.all_entries:
            if entry["name"] == old:
                entry["name"] = new

    def virtual_removed(self, names: set[str]) -> None:
        self.all_entries = [e for e in self.all_entries if e["name"] not in names]
        self.selected -= names

    def restat_virtual(self, path: str) -> list[dict]:
        """Obnovenie zoznamu výsledkov: na tomto počítači zmiznú zmazané a presunuté položky, veľkosti sa obnovia."""
        if is_remote(path):
            return list(self.all_entries)
        entries = []
        for entry in self.all_entries:
            try:
                info = os.stat(os.path.join(path, entry["name"]))
            except OSError:
                continue
            folder = stat.S_ISDIR(info.st_mode)
            entries.append({**entry, "dir": folder, "size": None if folder else info.st_size, "mtime": info.st_mtime})
        return entries

    @work(thread=True, exclusive=True, group="list")
    def _load(self, path: str, focus_name: str | None) -> None:
        hidden = self.app_.show_hidden
        try:
            if self.virtual is not None:
                entries, free = self.restat_virtual(path), ""
            elif self.archive:
                entries, free = list_archive(self.archive, self.inner, self.app_.env), ""
            elif is_remote(path):
                entries, free = list_remote(path, hidden, self.app_.env), ""
            else:
                entries = list_local(path, hidden)
                try:
                    free = human(shutil.disk_usage(path).free)
                except OSError:
                    free = ""
            error = ""
        except OSError as problem:
            entries, free, error = [], "", str(problem.strerror or problem)
        self.app.call_from_thread(self._loaded, path, entries, free, error, focus_name)

    def _loaded(self, path: str, entries: list[dict], free: str, error: str, focus_name: str | None) -> None:
        if path != self.path:
            return
        self.loading = False
        self.all_entries = entries
        self.free = free
        self.error = error
        if error:
            self.app_.notify(core.safe(T("Priečinok sa nedá otvoriť: %s") % error), severity="error", markup=False)
        self.populate(focus_name=focus_name)
        if is_remote(path) and not error and self.virtual is None and not self.archive:
            self._load_free(path)

    @work(thread=True, exclusive=True, group="free")
    def _load_free(self, path: str) -> None:
        """Voľné miesto na serveri (`df` cez ssh robí jadro: --remote-free); na pozadí, bez údaja sa nič neukáže."""
        try:
            done = subprocess.run([core.engine_or_exit(), "-language", core.LANG_CODE, "--remote-free", path],
                                  capture_output=True, text=True, env=self.app_.env, stdin=subprocess.DEVNULL,
                                  encoding="utf-8", errors="replace", timeout=10, **NO_WINDOW)
        except (OSError, subprocess.SubprocessError):
            return
        text = done.stdout.strip()
        if done.returncode == 0 and text.isdigit() and int(text) > 0:
            self.app.call_from_thread(self._free_loaded, path, human(int(text)))

    def _free_loaded(self, path: str, free: str) -> None:
        if path == self.path and self.free != free:
            self.free = free
            self.update_info()

    def matches_filter(self, entry: dict) -> bool:
        if not self.filter or entry["dir"]:
            return True
        name = entry["name"].casefold()
        for mask in self.filter.replace(";", " ").split():
            mask = mask.casefold()
            if not any(c in mask for c in "*?["):
                mask = f"*{mask}*"
            if fnmatch.fnmatchcase(name, mask):
                return True
        return False

    def sort_value(self, entry: dict):
        # Veľkosť a dátum: obrátené poradie sa týka len hodnoty, rovnaké (aj neznáme) ostanú podľa mena abecedne.
        sign = -1 if self.sort_reverse else 1
        if self.sort_key == "size":
            size = self.dir_sizes.get(entry["name"]) if entry["dir"] else entry.get("size")
            return (size is None, sign * (size or 0), entry["name"].casefold())
        if self.sort_key == "mtime":
            return (sign * (entry.get("mtime") or 0), entry["name"].casefold())
        if self.sort_key == "ext":
            return (os.path.splitext(entry["name"])[1].casefold(), entry["name"].casefold())
        return entry["name"].casefold()

    def apply_view(self) -> None:
        """Filter a triedenie; priečinky vždy navrchu. Výber skrytých položiek sa zruší (F8 nesmie zmazať, čo nevidno)."""
        visible = [e for e in self.all_entries if self.matches_filter(e)]
        textual_order = self.sort_reverse and self.sort_key in ("name", "ext")
        folders = sorted((e for e in visible if e["dir"]), key=self.sort_value, reverse=textual_order)
        files = sorted((e for e in visible if not e["dir"]), key=self.sort_value, reverse=textual_order)
        self.entries = folders + files
        self.selected &= {e["name"] for e in self.entries}

    def update_header(self) -> None:
        arrow = " ↓" if self.sort_reverse else " ↑"
        labels = {"name": T("Názov") + (arrow if self.sort_key == "name" else
                                         f" ({T('prípona')}){arrow}" if self.sort_key == "ext" else ""),
                  "size": T("Veľkosť") + (arrow if self.sort_key == "size" else ""),
                  "mtime": T("Zmenené") + (arrow if self.sort_key == "mtime" else "")}
        for column in self.table.columns.values():
            label = labels.get(column.key.value)
            if label is not None:
                column.label = Text(label, justify="right" if column.key.value == "size" else "left")

    def populate(self, keep: bool = False, focus_name: str | None = None) -> None:
        table = self.table
        current = self.current_name() if keep else None
        self.apply_view()
        self.update_header()
        # Šírka ešte nemusí byť známa (prvé naplnenie pred rozložením okna): vtedy sa nič neskracuje,
        # skutočnú šírku dorovná on_resize.
        width = max(10, table.size.width - 9 - 16 - 6) if table.size.width else 10_000
        if table.size.width:
            table.columns[next(iter(table.columns))].width = width
            table.columns[next(iter(table.columns))].auto_width = False
        table.clear()
        colors = self.app_.colors
        if self.archive or self.virtual is not None or parent(self.path) != self.path:
            table.add_row(Text("..", style=colors["dir"]), Text(""), Text(""), key="..")
        for entry in self.entries:
            name = core.safe(entry["name"])
            label = name + ("/" if entry["dir"] else "")
            mark = self.marks.get(entry["name"])
            style = colors["selected"] if entry["name"] in self.selected else (
                colors["cmp_" + mark] if mark else colors["dir"] if entry["dir"] else "")
            if len(label) > width:
                label = label[:max(1, width - 1)] + "…"
            when = time.strftime("%Y-%m-%d %H:%M", time.localtime(entry["mtime"])) if entry.get("mtime") else ""
            size_value = self.dir_sizes.get(entry["name"]) if entry["dir"] else entry.get("size")
            size = Text(human(size_value), justify="right", style=style)
            table.add_row(Text(label, style=style), size, Text(when, style=style), key=entry["name"])
        wanted = focus_name or current
        if wanted is not None:
            for index, row in enumerate(table.ordered_rows):
                if row.key.value == wanted:
                    table.move_cursor(row=index, animate=False)
                    break
        self.update_info()

    def update_info(self) -> None:
        if self.search:
            self.query_one(".info", Static).update(Text("🔍 " + core.safe(self.search), style="bold"))
            return
        if self.selected:
            total = sum((self.dir_sizes.get(e["name"]) or 0) if e["dir"] else (e.get("size") or 0)
                        for e in self.entries if e["name"] in self.selected)
            text = T("vybraté: %d · %s") % (len(self.selected), human(total)) if total \
                else T("vybraté: %d") % len(self.selected)
        else:
            text = T("%d položiek") % len(self.entries)
            if self.filter:
                text = T("filter: %s") % core.safe(self.filter) + " · " + text
            if self.free:
                text += " · " + T("voľné: %s") % self.free
            if self.virtual is not None:
                text += " · " + T("výsledky – ⌫ späť do priečinka")
        self.query_one(".info", Static).update(Text(text))

    def current_name(self) -> str | None:
        table = self.table
        if not table.row_count:
            return None
        try:
            return table.coordinate_to_cell_key((table.cursor_row, 0)).row_key.value
        except Exception:  # noqa: BLE001 – prázdna tabuľka počas prekreslenia
            return None

    def current_entry(self) -> dict | None:
        name = self.current_name()
        return next((e for e in self.entries if e["name"] == name), None)

    def chosen(self) -> list[dict]:
        """Vybraté položky; bez výberu tá pod kurzorom (nie „..“)."""
        if self.selected:
            return [e for e in self.entries if e["name"] in self.selected]
        entry = self.current_entry()
        return [entry] if entry else []

    def set_active(self, active: bool) -> None:
        self.set_class(active, "active")
        self.table.show_cursor = active
        if active:
            self.table.focus()

    def open_current(self) -> None:
        name = self.current_name()
        if name == "..":
            self.go_up()
        elif name is not None:
            entry = self.current_entry()
            if entry and entry["dir"] and self.archive:
                inner = posixpath.join(self.inner, name) if self.inner else name
                self.load(self.archive + "/" + inner, archive=self.archive, inner=inner)
            elif entry and entry["dir"]:
                self.load(join(self.path, name))
            elif entry and not self.archive and not is_remote(self.path) and is_archive_name(name):
                archive = join(self.path, name)
                self.load(archive, archive=archive, inner="")
            elif entry:
                self.app_.action_view()

    def go_up(self) -> None:
        if self.virtual is not None:
            path, focus = self.virtual["back"]
            self.load(path, focus_name=focus)
            return
        if self.archive:
            if self.inner:
                head, name = posixpath.split(self.inner)
                self.load(self.archive + ("/" + head if head else ""), focus_name=name, archive=self.archive, inner=head)
            else:
                archive = self.archive
                self.load(os.path.dirname(archive), focus_name=os.path.basename(archive))
            return
        up = parent(self.path)
        if up != self.path:
            if is_remote(self.path):
                old = split_remote(self.path)[1].rstrip("/")
                name = posixpath.basename(old)
            else:
                name = os.path.basename(self.path.rstrip("\\/"))
            self.load(up, focus_name=name)

    def toggle(self, name: str | None = None, advance: bool = True, step: int = 1) -> None:
        """Insert/Medzera (step 1), Shift+šípka (step ±1): prepne výber položky pod kurzorom a posunie sa."""
        name = name or self.current_name()
        row = self.table.cursor_row
        self.anchor = row
        if name is not None and name != "..":
            self.selected ^= {name}
            self.populate(keep=True)
        if advance:
            self.table.move_cursor(row=max(0, min(row + step, self.table.row_count - 1)), animate=False)
        self.update_info()

    def select_range(self, start: int, end: int) -> None:
        """Shift+klik: označí všetko od posledného označeného riadka po kliknutý."""
        low, high = sorted((start, end))
        for row in self.table.ordered_rows[low:high + 1]:
            if row.key.value != "..":
                self.selected.add(row.key.value)
        self.populate(keep=True)

    def on_click(self, event: events.Click) -> None:
        # Klik už posunul kurzor v tabuľke; so Shiftom sa označí rozsah od kotvy (niektoré terminály Shift+klik
        # nechávajú pre vlastné označovanie textu a do appky ho nepošlú).
        if event.shift and self.anchor is not None:
            self.select_range(self.anchor, self.table.cursor_row)
        else:
            self.anchor = self.table.cursor_row

    def select_all(self, mode: str) -> None:
        names = {e["name"] for e in self.entries}
        self.selected = names if mode == "all" else set() if mode == "none" else names - self.selected
        self.populate(keep=True)

    # Rýchle hľadanie: písmená a číslice skočia na položku, ktorej meno tak začína (inak ho obsahuje).
    def end_search(self) -> None:
        if self.search:
            self.search = ""
            self.update_info()

    def find(self, text: str) -> bool:
        low = text.casefold()
        rows = [row.key.value for row in self.table.ordered_rows]
        names = [n for n in rows if n != ".."]
        own = lambda n: n.replace("\\", "/").rsplit("/", 1)[-1].casefold()  # noqa: E731 – v zozname výsledkov meno bez priečinka
        hit = next((n for n in names if own(n).startswith(low)), None) \
            or next((n for n in names if low in n.casefold()), None)
        if hit is None:
            return False
        self.table.move_cursor(row=rows.index(hit), animate=False)
        return True

    def search_back(self) -> None:
        self.search = self.search[:-1]
        if self.search:
            self.find(self.search)
        self.update_info()

    def on_key(self, event: events.Key) -> None:
        app = self.app_
        if len(app.screen_stack) > 1 or (app.escape_at and time.monotonic() - app.escape_at < 1.5):
            return
        if self.search and event.key in ("escape", "enter", "up", "down", "pageup", "pagedown", "home", "end", "tab"):
            self.end_search()
            if event.key == "escape":
                event.stop()
            return
        char = event.character
        if not char or len(char) != 1 or not char.isprintable() or char in "+-* " or event.key.startswith(("ctrl+", "alt+")):
            return
        now = time.monotonic()
        if now - self.search_at > 4:
            self.search = ""
        self.search_at = now
        if self.find(self.search + char):
            self.search += char
        else:
            app.bell()
        self.update_info()
        event.stop()

    def on_data_table_row_selected(self, _event: DataTable.RowSelected) -> None:
        self.open_current()

    def on_descendant_focus(self, _event) -> None:
        if self.app_.active is not self:
            self.app_.activate(self)


# MARK: - Spodná lišta s F-klávesami ---------------------------------------------------------------

class FKey(Static):
    """Jedno pole lišty ako v mc: číslo a za ním súvislé farebné pole cez celú šírku bunky."""
    DEFAULT_CSS = """
    FKey { width: 1fr; height: 1; }
    """

    def __init__(self, number: int, label: str, action: str):
        super().__init__()
        self.number, self.label, self.action = number, label, action
        self.hovered = False

    def render(self) -> Text:
        colors = self.app.colors  # type: ignore[attr-defined]
        number = str(self.number)
        width = max(len(number) + 1, self.size.width)
        label = (self.label + " " * width)[:width - len(number) - 1]
        return Text.assemble((number, colors["key_number"]),
                             (label, colors["key_hover"] if self.hovered else colors["key_label"]), (" ", ""))

    def on_enter(self, _event: events.Enter) -> None:
        self.hovered = True
        self.refresh()

    def on_leave(self, _event: events.Leave) -> None:
        self.hovered = False
        self.refresh()

    def on_click(self) -> None:
        self.app.call_later(self.app.run_action, self.action)


# MARK: - Aplikácia --------------------------------------------------------------------------------

THEMES = {
    "modern": {"cmp_only": "bold #98c379", "cmp_newer": "bold #98c379", "cmp_older": "#d19a66", "theme": "rscc-modern", "dir": "bold #61afef", "selected": "bold #e5c07b",
               "key_number": "#7f848e", "key_label": "#c8ccd4 on #343a46", "key_hover": "#ffffff on #44506a"},
    "classic": {"cmp_only": "bold #55ff55", "cmp_newer": "bold #55ff55", "cmp_older": "#ff55ff", "theme": "rscc-classic", "dir": "bold white", "selected": "bold yellow",
                "key_number": "#ffffff on #000000", "key_label": "#000000 on #00aaaa", "key_hover": "#000000 on #55ffff"},
    # Ako „Zelený terminál“ a „Jantárový terminál“ v okne appky (Theme.swift).
    "green": {"cmp_only": "bold #ffffff", "cmp_newer": "bold #ffffff", "cmp_older": "#22aa44", "theme": "rscc-green", "dir": "bold #aaffbb", "selected": "bold #ffff55",
              "key_number": "#22aa44", "key_label": "#000000 on #22aa44", "key_hover": "#000000 on #33ff66"},
    "amber": {"cmp_only": "bold #ffffff", "cmp_newer": "bold #ffffff", "cmp_older": "#b37b00", "theme": "rscc-amber", "dir": "bold #ffd060", "selected": "bold #ffffff",
              "key_number": "#b37b00", "key_label": "#1a1000 on #b37b00", "key_hover": "#1a1000 on #ffb000"},
}


class Commander(App):
    TITLE = "Rsync Commander"
    CSS = """
    Screen { layout: vertical; }
    #panes { height: 1fr; }
    #progress { height: auto; display: none; padding: 0 1; }
    #progress.running { display: block; }
    #progress ProgressBar { width: 1fr; }
    #progress Bar { width: 1fr; }
    #status { height: 1; padding: 0 1; color: $text-muted; }
    #keys { height: 1; }
    """
    BINDINGS = [
        Binding("tab", "switch", show=False, priority=True),
        Binding("f1", "help", show=False, priority=True),
        Binding("f2", "favorites", show=False, priority=True),
        Binding("f3", "view", show=False, priority=True),
        Binding("f4", "edit", show=False, priority=True),
        Binding("f5", "copy", show=False, priority=True),
        Binding("f6", "move", show=False, priority=True),
        Binding("shift+f6", "rename", show=False, priority=True),
        Binding("f7", "mkdir", show=False, priority=True),
        Binding("f8,delete", "delete", show=False, priority=True),
        Binding("f9", "menu", show=False, priority=True),
        Binding("f10,ctrl+q", "quit", show=False, priority=True),
        Binding("ctrl+r", "refresh", show=False),
        Binding("ctrl+u", "swap", show=False),
        Binding("ctrl+h", "hidden", show=False),
        Binding("ctrl+g", "goto", show=False),
        Binding("backspace", "up", show=False),
        Binding("insert,space", "toggle", show=False),
        Binding("shift+down", "toggle_step(1)", show=False),
        Binding("shift+up", "toggle_step(-1)", show=False),
        Binding("plus", "select('all')", show=False),
        Binding("minus", "select('none')", show=False),
        Binding("asterisk", "select('invert')", show=False),
        Binding("ctrl+f3", "sort('name')", show=False),
        Binding("ctrl+f4", "sort('ext')", show=False),
        Binding("ctrl+f5", "sort('mtime')", show=False),
        Binding("ctrl+f6", "sort('size')", show=False),
        Binding("ctrl+f", "filter", show=False),
        Binding("ctrl+t", "transfers", show=False),
        Binding("ctrl+space,ctrl+@", "dir_size", show=False),
        Binding("ctrl+d", "select_differences", show=False),
        Binding("ctrl+o", "shell", show=False),
        Binding("ctrl+n", "multi_rename", show=False),
        Binding("alt+f7", "search", show=False, priority=True),
        Binding("alt+enter", "info", show=False, priority=True),
    ]

    def __init__(self, left: str, right: str):
        super().__init__()
        self.settings = self.load_settings()
        self.show_hidden = bool(self.settings.get("hidden", False))
        self.theme_key = self.settings.get("theme") if self.settings.get("theme") in THEMES else "modern"
        self.start = (left, right)
        self.escape_at = 0.0
        self.cast_screens: set = set()   # bežiace ovládania TV (stop pri konci)
        self.jobs: list[Job] = []
        self.shred_tasks: list[ShredTask] = []
        self.mkv_cancel: threading.Event | None = None   # úprava MKV je obsadená (nahrávanie stôp aj beh); Event ju zruší
        self.mkv_dialog_open = False   # mkv_cancel je obsadený len oknom s výberom stôp (žiadne vlákno nebeží): ukončenie nečaká
        self.pdf_cancel: threading.Event | None = None   # beží úprava PDF (Event ju zruší: pred ďalšou stranou, gs sa zabije)
        self.terminating = False   # SIGTERM/SIGHUP už dorazil: úlohy sa zrušili, appka sa ukončí po upratovaní
        sort = self.settings.get("sort")
        self.start_sort = (sort[0], bool(sort[1])) if isinstance(sort, list) and len(sort) == 2 \
            and sort[0] in ("name", "ext", "size", "mtime") else ("name", False)
        self.askpass = AskpassServer(self)
        self.env = core.engine_env()
        self.env["RSCC_TUI_ASKPASS"] = self.askpass.variable
        # Vlastné ssh volania rozhrania (nový priečinok, mazanie, zobrazenie na serveri) sa na heslo pýtajú
        # cez askpass aj na macOS – inak by ssh písal výzvu priamo do terminálu, ktorý patrí rozhraniu.
        self.ssh_env = dict(self.env)
        own = core.askpass_script()
        if own:
            self.ssh_env.update({"SSH_ASKPASS": own, "SSH_ASKPASS_REQUIRE": "force"})
            self.ssh_env.setdefault("DISPLAY", ":0")
        self.active: Pane | None = None

    # Nastavenia rozhrania (téma, skryté súbory, posledné priečinky) – vlastný malý súbor, nie nastavenia okna.
    @staticmethod
    def settings_file() -> Path:
        return core.data_dir() / "rscc-tui.json"

    def load_settings(self) -> dict:
        try:
            data = json.loads(self.settings_file().read_text(encoding="utf-8-sig"))
            return data if isinstance(data, dict) else {}
        except (OSError, ValueError):
            return {}

    def save_settings(self) -> None:
        left, right = self.query_one("#left", Pane), self.query_one("#right", Pane)
        data = {"theme": self.theme_key, "hidden": self.show_hidden, "left": left.path, "right": right.path,
                "sort": [self.active.sort_key, self.active.sort_reverse]}
        if isinstance(self.settings.get("castDevice"), dict):
            data["castDevice"] = self.settings["castDevice"]
        # Predvoľbu „samotné rscc otvorí panely“ rozhranie nevymýšľa: kým sa používateľ nerozhodol (otázka pri
        # prvom samotnom rscc), kľúč v súbore nie je.
        preference = core.panes_preference()
        if preference is not None:
            data["default"] = preference
        try:
            self.settings_file().parent.mkdir(parents=True, exist_ok=True)
            self.settings_file().write_text(json.dumps(data), encoding="utf-8")   # ASCII: cesta mimo UTF-8 sa dá zapísať
        except OSError:
            pass

    @property
    def colors(self) -> dict:
        return THEMES[self.theme_key]

    def compose(self) -> ComposeResult:
        left, right = self.start
        with Horizontal(id="panes"):
            yield Pane(left, "left")
            yield Pane(right, "right")
        with Horizontal(id="progress"):
            yield Static(Text(""), id="progress-text")
            yield ProgressBar(total=100, show_eta=False, id="bar")
        yield Static(Text(""), id="status")
        labels = [(1, T("Pomoc"), "help"), (2, T("Obľúb."), "favorites"), (3, T("Zobraz"), "view"),
                  (4, T("Uprav"), "edit"), (5, T("Kopír."), "copy"), (6, T("Presuň"), "move"),
                  (7, T("NovýPr"), "mkdir"), (8, T("Zmaž"), "delete"), (9, T("Ponuka"), "menu"),
                  (10, T("Koniec"), "quit")]
        with Horizontal(id="keys"):
            for number, label, action in labels:
                yield FKey(number, label, action)

    def on_mount(self) -> None:
        self.register_theme(Theme(name="rscc-modern", primary="#3b82f6", secondary="#61afef", accent="#e5c07b",
                                  background="#1e2127", surface="#262a32", panel="#2f343e", error="#e06c75",
                                  warning="#e5c07b", success="#98c379", dark=True))
        self.register_theme(Theme(name="rscc-classic", primary="#00aaaa", secondary="#55ffff", accent="#ffff55",
                                  background="#0000aa", surface="#0000aa", panel="#0000aa", foreground="#55ffff",
                                  error="#ff5555", warning="#ffff55", success="#55ff55", dark=True))
        self.register_theme(Theme(name="rscc-green", primary="#33ff66", secondary="#22aa44", accent="#aaffbb",
                                  background="#000000", surface="#000000", panel="#0a1f0f", foreground="#33ff66",
                                  error="#ff5555", warning="#aaffbb", success="#33ff66", dark=True,
                                  variables={"block-cursor-background": "#33ff66", "block-cursor-foreground": "#000000",
                                             "text-muted": "#22aa44", "input-selection-background": "#22aa44"}))
        self.register_theme(Theme(name="rscc-amber", primary="#ffb000", secondary="#b37b00", accent="#ffd060",
                                  background="#1a1000", surface="#1a1000", panel="#2a1c00", foreground="#ffb000",
                                  error="#ff6040", warning="#ffd060", success="#ffb000", dark=True,
                                  variables={"block-cursor-background": "#ffb000", "block-cursor-foreground": "#1a1000",
                                             "text-muted": "#b37b00", "input-selection-background": "#b37b00"}))
        self.theme = self.colors["theme"]
        left, right = self.query_one("#left", Pane), self.query_one("#right", Pane)
        for pane in (left, right):
            pane.sort_key, pane.sort_reverse = self.start_sort
        left.load()
        right.load()
        self.activate(left)
        if getattr(core, "PANES_JUST_ENABLED", False):
            self.notify(T("Samotné rscc odteraz otvorí panely. Vypnúť: F9 → Spúšťať panely samotným rscc, alebo rscc ui --no-default."),
                        timeout=12, markup=False)

    def activate(self, pane: Pane) -> None:
        self.active = pane
        for other in self.query(Pane):
            other.set_active(other is pane)

    @property
    def other(self) -> Pane:
        return self.query_one("#right" if self.active.id == "left" else "#left", Pane)

    def status(self, text: str) -> None:
        self.query_one("#status", Static).update(shown(text))

    # Esc a číslica = F1–F10 (terminály, ktoré F-klávesy neposielajú, napr. niektoré cez ssh).
    def on_key(self, event: events.Key) -> None:
        if event.key == "escape" and len(self.screen_stack) == 1:
            self.escape_at = time.monotonic()
            event.stop()
            return
        if self.escape_at and time.monotonic() - self.escape_at < 1.5 and event.character and event.character.isdigit():
            self.escape_at = 0.0
            number = int(event.character) or 10
            action = {1: "help", 2: "favorites", 3: "view", 4: "edit", 5: "copy", 6: "move", 7: "mkdir",
                      8: "delete", 9: "menu", 10: "quit"}[number]
            event.stop()
            self.call_later(self.run_action, action)
            return
        self.escape_at = 0.0

    # --- navigácia ---
    def action_switch(self) -> None:
        if len(self.screen_stack) == 1:
            self.activate(self.other)
        else:
            self.screen.focus_next()

    def check_action(self, action: str, parameters: tuple) -> bool | None:
        # Kým je otvorený dialóg, F-klávesy a Delete patria jemu (Delete maže znak v poli), nie panelom.
        if len(self.screen_stack) > 1 and action not in ("switch",):
            return False
        return True

    @property
    def transfer(self) -> subprocess.Popen | None:
        """Proces bežiaceho prenosu (alebo None)."""
        job = next((j for j in self.jobs if j.state == "running"), None)
        return job.process if job else None

    def action_up(self) -> None:
        if self.active.search:
            self.active.search_back()
            return
        self.active.go_up()

    def action_sort(self, key: str) -> None:
        pane = self.active
        if pane.sort_key == key:
            pane.sort_reverse = not pane.sort_reverse
        else:
            pane.sort_key, pane.sort_reverse = key, key in ("size", "mtime")  # najväčšie / najnovšie navrchu
        pane.populate(keep=True)

    def action_sort_menu(self) -> None:
        options = [("name", T("Podľa mena")), ("ext", T("Podľa prípony")), ("mtime", T("Podľa dátumu zmeny")),
                   ("size", T("Podľa veľkosti"))]
        pane = self.active
        options = [(k, ("✓ " if k == pane.sort_key else "  ") + label) for k, label in options]
        self.push_screen(Choose(T("Triediť (opakovaním obrátiť poradie)"), options),
                         lambda key: self.action_sort(key) if key else None)

    def action_filter(self) -> None:
        pane = self.active

        def apply(value) -> None:
            if value is None:
                return
            pane.filter = value.strip()
            pane.populate(keep=True)
        self.push_screen(Ask(T("Filter"), T("Zobraziť len súbory podľa masky (napr. *.jpg *.png; prázdne = všetko):"),
                             pane.filter, "OK"), apply)

    def action_toggle(self) -> None:
        self.active.toggle()

    def action_toggle_step(self, step: int) -> None:
        self.active.toggle(step=step)

    def action_select(self, mode: str) -> None:
        self.active.select_all(mode)

    def action_refresh(self) -> None:
        for pane in self.query(Pane):
            pane.load(focus_name=pane.current_name())

    def action_swap(self) -> None:
        left, right = self.query_one("#left", Pane), self.query_one("#right", Pane)
        lp, rp = left.path, right.path
        left.load(rp)
        right.load(lp)

    def action_hidden(self) -> None:
        self.show_hidden = not self.show_hidden
        self.action_refresh()

    def action_theme(self) -> None:
        options = [("modern", T("Moderná tmavá")), ("classic", T("Klasická modrá (Norton / Volkov Commander)")),
                   ("green", T("Zelený terminál")), ("amber", T("Jantárový terminál"))]
        options = [(key, ("✓ " if key == self.theme_key else "  ") + label) for key, label in options]
        self.push_screen(Choose(T("Téma"), options), self.set_theme_key)

    def set_theme_key(self, key) -> None:
        if key not in THEMES:
            return
        self.theme_key = key
        self.theme = self.colors["theme"]
        for pane in self.query(Pane):
            pane.populate(keep=True)
        for key in self.query(FKey):
            key.refresh()

    def action_help(self) -> None:
        self.push_screen(HelpScreen())

    def action_goto(self) -> None:
        def go(value) -> None:
            if not value:
                return
            try:
                target = core.Favorites.resolve(value.strip())
            except core.UsageError as problem:
                self.notify(core.safe(str(problem)), severity="error", markup=False)
                return
            if not is_remote(target):
                target = os.path.abspath(os.path.expanduser(target))
            self.active.load(target)
        self.push_screen(Ask(T("Ísť na cestu…"), T("Cesta (aj server:/cesta alebo +obľúbená):"), self.active.path, "OK"), go)

    def action_favorites(self) -> None:
        screen = FavoritesScreen()

        def picked(key) -> None:
            if key is None:
                return
            path = screen.items[int(key)]["path"]
            self.active.load(path if is_remote(path) else os.path.expanduser(path))
        self.push_screen(screen, picked)

    def action_add_favorite(self) -> None:
        pane = self.active
        if pane.archive:
            self.read_only(pane)
            return
        default = core.Favorites.title({"path": pane.path, "name": ""})

        def go(name) -> None:
            if name is None:
                return
            try:
                added = core.Favorites.add(pane.path, name.strip())
            except (OSError, subprocess.SubprocessError) as problem:
                self.notify(core.safe(str(problem)), severity="error", markup=False)
                return
            self.notify((T("Pridané do obľúbených: +%s") if added else T("Už je medzi obľúbenými: +%s"))
                        % core.safe(name.strip() or default), markup=False)
        self.push_screen(Ask(T("Pridať do obľúbených"), Text(T("Meno pre %s (v príkazoch +meno):") % core.safe(display_path(pane.path))),
                             default, T("Pridať")), go)

    def action_menu(self) -> None:
        running = sum(1 for j in self.jobs if j.active)
        options = [("transfers", T("Prenosy…") + (f"  ({running})" if running else "")),
                   ("add_favorite", T("Pridať tento priečinok do obľúbených…")),
                   ("mirror", T("Zrkadliť do druhého panela…")), ("verify", T("Overiť voči druhému panelu")),
                   ("compare", T("Porovnať panely")), ("select_differences", T("Označiť rozdiely (Ctrl+D)")),
                   ("saved_jobs", T("Uložené úlohy…")), ("unpack", T("Rozbaliť do druhého panela")),
                   ("pack", T("Zbaliť do ZIP…")), ("shell", T("Príkazový riadok tu (Ctrl+O)")),
                   ("multi_rename", T("Hromadné premenovanie… (Ctrl+N)")), ("search", T("Hľadať súbory… (Alt+F7)")), ("duplicates", T("Hľadať duplikáty…")),
                   ("dir_size", T("Veľkosť priečinkov")), ("info", T("Informácie (Alt+Enter)")),
                   ("pdf", T("PDF…")), ("mkv", T("Zvukové stopy a titulky…")),
                   ("cast", T("Poslať do TV…")),
                   ("tftp", T("TFTP – zariadenie v sieti…")), ("serial", T("Sériová konzola…")),
                   ("wipe_device", T("Vymazať USB kľúč, kartu alebo externý disk…")),
                   ("label_device", T("Premenovať USB kľúč, kartu alebo externý disk…")),
                   ("checksums", T("Kontrolné súčty…")), ("sort_menu", T("Triediť…")), ("filter", T("Filter…")),
                   ("same", T("Rovnaký priečinok v druhom paneli")),
                   ("swap", T("Vymeniť panely")), ("goto", T("Ísť na cestu…")),
                   ("hidden", T("Skryté súbory: zobraziť / skryť")), ("theme", T("Téma…")),
                   ("default", ("✓ " if core.panes_by_default() else "  ") + T("Spúšťať panely samotným rscc")),
                   ("shred_offer", ("✓ " if core.shred_offered() else "  ") + T("Pri mazaní ponúkať aj „Prepísať a zmazať“")),
                   ("refresh", T("Obnoviť"))]
        if self.transfer is not None:
            options.insert(0, ("cancel", T("Zrušiť prenos")))
        if self.mkv_cancel is not None:
            options.insert(0, ("mkv_cancel", T("Zrušiť úpravu MKV")))

        def picked(key) -> None:
            if key == "same":
                self.other.load(self.active.path)
            elif key == "cancel":
                self.cancel_transfer()
            elif key == "mkv_cancel":
                if self.mkv_cancel is not None:
                    self.mkv_cancel.set()
            elif key == "shred_offer":
                enabled = not core.shred_offered()
                try:
                    core.set_shred_offered(enabled)
                except OSError as problem:
                    self.notify(core.safe(str(problem)), severity="error", markup=False)
                    return
                self.notify(T("F8 ponúkne aj „Prepísať a zmazať“.") if enabled
                            else T("F8 už neponúkne „Prepísať a zmazať“."), markup=False)
            elif key == "default":
                enabled = not core.panes_by_default()
                try:
                    core.set_panes_by_default(enabled)
                except OSError as problem:
                    self.notify(core.safe(str(problem)), severity="error", markup=False)
                    return
                self.notify(T("Samotné rscc teraz otvorí dva panely.") if enabled
                            else T("Samotné rscc teraz vypíše prehľad príkazov (dva panely: rscc ui)."), markup=False)
            elif key:
                self.call_later(self.run_action, key)
        self.push_screen(Choose(T("Ponuka"), options), picked)

    # --- súbory ---
    def action_view(self) -> None:
        pane = self.active
        entry = pane.current_entry()
        if not entry or entry["dir"]:
            return
        if pane.archive:
            inner = posixpath.join(pane.inner, entry["name"]) if pane.inner else entry["name"]
            self._view_archived(pane.archive + "/" + inner, entry["name"])
            return
        path = join(pane.path, entry["name"])
        self._view(path)

    @work(thread=True)
    def _view_archived(self, inner_path: str, name: str) -> None:
        try:
            paths, cleanup = extract_archive([inner_path], self.env)
            with open(paths[0], "rb") as handle:
                data = handle.read(Viewer.LIMIT + 1)
        except OSError as problem:
            self.call_from_thread(self.notify, core.safe(str(problem)), severity="error", markup=False)
            return
        finally:
            if "cleanup" in locals() and cleanup:
                shutil.rmtree(cleanup, ignore_errors=True)
        self.call_from_thread(self.push_screen, Viewer(display_path(inner_path), data[:Viewer.LIMIT], len(data) > Viewer.LIMIT))

    @work(thread=True)
    def _view(self, path: str) -> None:
        limit = Viewer.LIMIT
        try:
            if is_remote(path):
                host, inner = split_remote(path)
                arguments = [ssh_tool(), "-o", "ConnectTimeout=15", *ssh_options(host), "--", host,
                             rsc_paths.login_shell(f"head -c {limit + 1} -- {remote_arg(inner)}")]
                arguments, folder = exact_command(arguments)
                done = subprocess.run(arguments, capture_output=True, env={**self.ssh_env, "RSC_HOST": host},
                                      stdin=subprocess.DEVNULL, cwd=folder, timeout=120, **NO_WINDOW)
                if done.returncode != 0:
                    raise OSError(done.stderr.decode("utf-8", "replace").strip() or f"exit {done.returncode}")
                data = done.stdout
            else:
                # FIFO alebo zariadenie by vlákno zablokovalo navždy: číta sa len obyčajný súbor (odkaz len na taký)
                info = os.lstat(path)
                if stat.S_ISLNK(info.st_mode):
                    info = os.stat(path)
                if not stat.S_ISREG(info.st_mode):
                    raise OSError(T("nie je to obyčajný súbor"))
                with open(path, "rb") as handle:
                    data = handle.read(limit + 1)
        except (OSError, subprocess.SubprocessError) as problem:
            self.call_from_thread(self.notify, core.safe(str(problem)), severity="error", markup=False)
            return
        self.call_from_thread(self.push_screen, Viewer(display_path(path), data[:limit], len(data) > limit))

    def read_only(self, *panes: Pane) -> bool:
        """Archív je len na čítanie: do neho sa nič nezapíše, z neho sa dá len kopírovať von."""
        if any(pane.archive for pane in panes):
            self.notify(T("Archív je len na čítanie – položky z neho skopírujete von cez F5."), severity="warning",
                        markup=False)
            return True
        return False

    def in_results(self, *panes: Pane) -> bool:
        """Porovnanie, zrkadlenie, overenie či ZIP potrebujú skutočný priečinok, nie zoznam výsledkov."""
        if any(pane.virtual is not None for pane in panes):
            self.notify(T("V zozname výsledkov to nejde – ⌫ vráti panel do priečinka."), severity="warning", markup=False)
            return True
        return False

    def action_edit(self) -> None:
        if self.read_only(self.active):
            return
        entry = self.active.current_entry()
        if not entry or entry["dir"]:
            return
        if is_remote(self.active.path):
            self.notify(T("Upraviť sa dá len súbor na tomto počítači."), severity="warning", markup=False)
            return
        editor = os.environ.get("VISUAL") or os.environ.get("EDITOR") or next(
            (e for e in (["notepad"] if core.ON_WINDOWS else ["nano", "vim", "vi"]) if shutil.which(e)), None)
        if not editor:
            self.notify(T("Chýba editor – nastavte premennú EDITOR (napr. nano)."), severity="warning", markup=False)
            return
        with self.suspend():
            subprocess.call([*shlex.split(editor, posix=not core.ON_WINDOWS), join(self.active.path, entry["name"])])  # console-ok: deliberately visible, runs in the terminal
        self.active.load(focus_name=entry["name"])

    def action_mkdir(self) -> None:
        pane = self.active
        if self.read_only(pane):
            return
        if pane.virtual is not None:
            self.notify(T("V zozname výsledkov sa priečinok vytvoriť nedá") + "\n" +
                        T("Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo."), severity="warning", markup=False)
            return

        def create(name) -> None:
            if not name:
                return
            if "/" in name or (core.ON_WINDOWS and "\\" in name):
                self.notify(T("Názov nesmie obsahovať lomku."), severity="error", markup=False)
                return
            self._fs_op(pane, "mkdir", [join(pane.path, name)], focus=name)
        self.push_screen(Ask(T("Nový priečinok"), T("Názov nového priečinka:"), "", T("Vytvoriť")), create)

    def action_rename(self) -> None:
        pane = self.active
        if self.read_only(pane):
            return
        entry = pane.current_entry()
        if not entry:
            return

        # V zozname výsledkov je meno cesta od priečinka hľadania: premenuje sa len posledná časť, v jej priečinku.
        folder, own = "", entry["name"]
        if pane.virtual is not None:
            folder, own = posixpath.split(entry["name"]) if is_remote(pane.path) else os.path.split(entry["name"])

        def rename(name) -> None:
            if not name or name == own:
                return
            if "/" in name or (core.ON_WINDOWS and "\\" in name):
                self.notify(T("Názov nesmie obsahovať lomku."), severity="error", markup=False)
                return
            new = (posixpath.join(folder, name) if is_remote(pane.path) else os.path.join(folder, name)) if folder else name
            self._fs_op(pane, "rename", [join(pane.path, entry["name"]), join(pane.path, new)], focus=new,
                        names=[entry["name"], new])
        self.push_screen(Ask(T("Premenovať"), T("Nový názov:"), own, T("Premenovať")), rename)

    def action_delete(self) -> None:
        pane = self.active
        if self.read_only(pane):
            return
        items = pane.chosen()
        if not items:
            return
        what = core.safe(items[0]["name"]) if len(items) == 1 else T("%d položiek") % len(items)
        paths = [join(pane.path, e["name"]) for e in items]
        # „Prepísať a zmazať“ (USB kľúče, karty) len na tomto počítači; vypína sa v F9 alebo v Nastaveniach appky.
        offer = not is_remote(pane.path) and core.shred_offered()

        def confirmed(answer) -> None:
            if answer == "extra":
                self._shred_prepare(pane, paths)
            elif answer:
                pane.selected.clear()
                self._fs_op(pane, "delete", paths, names=[e["name"] for e in items])
        self.push_screen(Confirm(T("Zmazať"), T("Zmazať %s? Nedá sa to vrátiť.") % what, T("Zmazať"), danger=True,
                                 extra=T("Prepísať a zmazať…") if offer else None), confirmed)

    @work(thread=True)
    def _shred_prepare(self, pane: Pane, paths: list[str], verify=None) -> None:
        shred = shredder()
        folder = os.path.dirname(os.path.abspath(paths[0]))
        plan = shred.plan(paths)
        info = shred.disk_info(folder)
        trash = shred.trash_summary(folder)

        def chosen(answer) -> None:
            if not answer:
                return
            pane.selected.clear()
            if answer[0] == "plain":
                self._shred_plain(pane, paths)
                return
            if not answer[1]:
                self._shred_start(pane, plan, paths, None, verify)
                return
            self._shred_start(pane, plan, paths, trash[0], verify)
        self.call_from_thread(self.push_screen, ShredScreen(paths, plan, info, trash), chosen)

    @work(thread=True)
    def _shred_plain(self, pane: Pane, paths: list[str]) -> None:
        """„Len zmazať natrvalo“: rovnaké pravidlá ako prepisovanie (odkazy, iné disky)."""
        errors = shredder().remove_permanently(paths)
        if errors:
            self.call_from_thread(self.notify, core.safe("\n".join(errors[:6])), severity="error", markup=False, timeout=15)
        self.call_from_thread(self._reload_after, pane, None)

    @work(thread=True)
    def _shred_start(self, pane: Pane, plan, paths: list[str], include, verify) -> None:
        """Po potvrdení: prvý plán ostáva (identity sa nepripínajú znova), len sa pridá obsah Koša.
        Plánovanie Koša beží vo vlákne, nie v UI."""
        shred = shredder()
        if verify is not None:
            bad = verify()
            if bad:
                self.call_from_thread(self.notify, core.safe("\n".join(f"{p}: {T('medzitým sa zmenil, nezmazaný')}" for p in bad[:5])),
                                      severity="error", markup=False)
                return
        full = plan
        if include:
            extra = shred.plan([], include=include)
            full = shred.Plan(items=plan.items + extra.items, problems=plan.problems + extra.problems,
                              companions=plan.companions + extra.companions, sidecars=plan.sidecars | extra.sidecars)
        self.call_from_thread(self._shred_run, pane, full, paths)

    def _shred_run(self, pane: Pane, plan, paths: list[str]) -> None:
        name = core.safe(os.path.basename(paths[0])) if len(paths) == 1 else ""
        title = T("Prepísať a zmazať: „%s“") % name if len(paths) == 1 else T("Prepísať a zmazať: položky (%d)") % len(paths)
        task = ShredTask(title, plan.total)
        self.shred_tasks.append(task)
        self.notify(T("Prepisovanie beží – priebeh v Prenosoch (Ctrl+T)."), markup=False)
        self._shred_work(pane, plan, task)

    @work(thread=True)
    def _shred_work(self, pane: Pane, plan, task: ShredTask) -> None:
        def step(done: int, path: str) -> None:
            task.done, task.current = done, path  # obyčajné atribúty, okno Prenosov ich číta samo; worker nikdy nečaká na UI
        try:
            errors, damaged = shredder().run(plan, step, lambda: task.cancelled)
        except Exception as problem:  # noqa: BLE001 – priebeh nesmie ostať visieť
            errors, damaged = [f"{type(problem).__name__}: {problem}"], None
        task.stopped.set()

        def finished() -> None:
            task.errors, task.damaged = list(errors), damaged
            task.state = "failed" if (damaged or errors) else ("cancelled" if task.cancelled else "succeeded")
            if task.state == "succeeded":
                task.done = task.total
            if damaged:
                self.notify(T("Súbor „%s“ sa stihol prepísať len čiastočne – jeho obsah je už poškodený, meno ostalo. Ostatné nezmazané položky sú nedotknuté.") % core.safe(os.path.basename(damaged))
                            + ("\n" + core.safe("\n".join(errors[:4])) if errors else ""),
                            severity="warning", markup=False, timeout=15)
            elif errors:
                self.notify(core.safe("\n".join(errors[:6])), severity="error", markup=False, timeout=15)
            elif task.cancelled:
                self.notify(T("Prepisovanie zrušené"), markup=False)
            else:
                self.notify(T("Prepísané a zmazané: %d") % len([i for i in plan.items if i.kind != "dir"]), markup=False)
            self._reload_after(pane, None)
        try:
            self.call_from_thread(finished)
        except Exception:  # noqa: BLE001 – appka sa medzitým ukončila
            pass

    @work(thread=True)
    def _fs_op(self, pane: Pane, operation: str, paths: list[str], focus: str | None = None,
               names: list[str] | None = None) -> None:
        error = ""
        try:
            if is_remote(paths[0]):
                host = split_remote(paths[0])[0]
                inner = [split_remote(p)[1] for p in paths]
                if operation == "mkdir":
                    command = "mkdir -- " + remote_arg(inner[0])
                    refused = []
                elif operation == "rename":
                    command = f"if [ -e {remote_arg(inner[1])} ]; then echo 'exists' >&2; exit 1; fi; " \
                              f"mv -- {remote_arg(inner[0])} {remote_arg(inner[1])}"
                    command = "sh -c " + shlex.quote(command)
                    refused = []
                else:
                    import rsc_shred
                    command = "sh -c " + shlex.quote(rsc_shred.remote_delete_script([remote_arg(p) for p in inner]))
                    refused = [p for p in inner if not rsc_shred.remote_deletable(p)]
                if refused:   # domovský priečinok ani koreň sa takto nemažú
                    code, output = 1, T("Niektoré položky sa nepodarilo zmazať") + ": " + ", ".join(refused[:8])
                else:
                    code, output = run_ssh(host, command, self.ssh_env)
                if code != 0:
                    error = output or f"exit {code}"
            elif operation == "mkdir":
                os.mkdir(paths[0])
            elif operation == "rename":
                if os.path.lexists(paths[1]):
                    raise FileExistsError(17, os.strerror(17), paths[1])
                os.rename(paths[0], paths[1])
            else:
                import rsc_shred
                for path in paths:
                    rsc_shred.delete_tree(path)   # Windows: ani za odkaz či junction, vymenený počas mazania
        except OSError as problem:
            error = str(problem)
        if error:
            self.call_from_thread(self.notify, core.safe(error), severity="error", markup=False)
        elif names and pane.virtual is not None:
            # Zoznam výsledkov sa znova nenačíta zo servera – zmena sa zapíše doň priamo.
            if operation == "rename":
                self.call_from_thread(pane.virtual_renamed, names[0], names[1])
            elif operation == "delete":
                self.call_from_thread(pane.virtual_removed, set(names))
        self.call_from_thread(self._reload_after, pane, focus)

    def _reload_after(self, pane: Pane, focus: str | None) -> None:
        pane.load(focus_name=focus or pane.current_name())
        if self.other.path == pane.path:
            self.other.load(focus_name=self.other.current_name())

    # --- prenosy (jadro) ---
    def action_copy(self) -> None:
        self._ask_transfer("copy")

    def action_move(self) -> None:
        self._ask_transfer("move")

    def _ask_transfer(self, mode: str) -> None:
        source = self.active
        if self.read_only(self.other) or (mode == "move" and self.read_only(source)):
            return
        if self.other.virtual is not None:
            self.notify(T("Do zoznamu výsledkov sa kopírovať nedá") + "\n" + T("V druhom paneli otvorte priečinok, kam sa má kopírovať."),
                        severity="warning", markup=False)
            return
        items = source.chosen()
        if not items:
            self.notify(T("Nič nie je vybraté."), severity="warning", markup=False)
            return
        if source.virtual is not None:
            # Z rôznych priečinkov do jedného: rovnaké mená by sa navzájom prepísali.
            seen: set[str] = set()
            for entry in items:
                own = entry["name"].replace("\\", "/").rsplit("/", 1)[-1]
                key = own.casefold() if core.ON_WINDOWS or sys.platform == "darwin" else own
                if key in seen:
                    self.notify(T("Viac položiek má rovnaký názov") + "\n" + T("„%s“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich.") % core.safe(own),
                                severity="error", markup=False, timeout=10)
                    return
                seen.add(key)
        what = core.quoted(core.safe(items[0]['name'])) if len(items) == 1 else T("%d položiek") % len(items)
        title = T("Kopírovať") if mode == "copy" else T("Presunúť")
        label = (T("Kopírovať %s do:") if mode == "copy" else T("Presunúť %s do:")) % what

        def go(answer) -> None:
            if not answer or not answer["destination"]:
                return
            try:
                destination = core.Favorites.resolve(answer["destination"])
            except core.UsageError as problem:
                self.notify(core.safe(str(problem)), severity="error", markup=False)
                return
            if source.archive:
                inner_paths = [source.archive + "/" + (posixpath.join(source.inner, e["name"]) if source.inner else e["name"])
                               for e in items]
            sources = [join(source.path, e["name"]) for e in items]
            source.selected.clear()
            source.populate(keep=True)
            extra = [flag for key, flag in (("dry", "--dry-run"), ("noverify", "--no-verify"), ("update", "--update-only"),
                                             ("skip", "--skip-existing"), ("compress", "--compress")) if answer[key]]
            if answer["bw"]:
                extra += ["--bw", f"{answer['bw']:g}"]
            if answer["exclude"]:
                extra += ["--excludes", "\n".join(answer["exclude"])]
            job_title = f"{title}: {what} → {display_path(destination)}" + (" · " + T("nanečisto") if answer["dry"] else "")
            if source.archive:
                self._copy_from_archive(inner_paths, destination, extra, job_title)
            else:
                self.run_transfer(mode, sources, destination, extra=extra, title=job_title)
        self.push_screen(TransferDialog(title, label, self.other.path, title), go)

    @work(thread=True)
    def _copy_from_archive(self, inner_paths: list[str], destination: str, extra: list[str], title: str) -> None:
        """Z archívu: jadro položky rozbalí do dočasného priečinka, odtiaľ idú bežným prenosom (s overením)."""
        self.call_from_thread(self.status, T("Rozbaľuje sa…"))
        try:
            paths, cleanup = extract_archive(inner_paths, self.env)
        except OSError as problem:
            self.call_from_thread(self.notify, core.safe(str(problem)), severity="error", markup=False)
            self.call_from_thread(self.status, "")
            return
        self.call_from_thread(self.status, "")
        self.call_from_thread(self.run_transfer, "copy", paths, destination, False, extra, title,
                              [cleanup] if cleanup else [])

    def action_mirror(self) -> None:
        if self.read_only(self.active, self.other) or self.in_results(self.active, self.other):
            return
        source, target = self.active.path, self.other.path
        message = Text(T("Zrkadliť „%s“ do „%s“?") % (core.safe(display_path(source)), core.safe(display_path(target)))
                       + "\n\n" + T("Cieľ bude presnou kópiou zdroja: čo v cieli je a v zdroji nie, sa ZMAŽE."))

        def go(yes) -> None:
            if yes:
                self.run_transfer("mirror", [source], target, contents=True,
                                  title=f"{T('Zrkadliť')}: {display_path(source)} → {display_path(target)}")
        self.push_screen(Confirm(T("Zrkadliť"), message, T("Zrkadliť"), danger=True), go)

    def action_verify(self) -> None:
        if self.read_only(self.active, self.other) or self.in_results(self.active, self.other):
            return
        self.run_transfer("verify", [self.active.path], self.other.path, contents=True,
                          title=f"{T('Overiť')}: {display_path(self.active.path)} ↔ {display_path(self.other.path)}")

    def action_compare(self) -> None:
        """Porovnanie priamo v paneloch: rozdiely sa vyfarbia (zelené = len tu alebo novšie tu, iná farba = novšie
        v druhom paneli); Ctrl+D ich v aktívnom paneli označí a F5 ich prenesie."""
        if self.read_only(self.active, self.other) or self.in_results(self.active, self.other):
            return
        left, right = self.query_one("#left", Pane), self.query_one("#right", Pane)
        if is_remote(left.path) and is_remote(right.path):
            self.notify(T("Medzi dvoma servermi sa porovnávať nedá."), severity="warning", markup=False)
            return
        self._compare(left.path, right.path)

    @work(thread=True)
    def _compare(self, left: str, right: str) -> None:
        self.call_from_thread(self.status, T("Porovnáva sa…"))
        command = [core.engine_or_exit(), "-language", core.LANG_CODE, "--compare", left, right, "--json"]
        done = subprocess.run(command, capture_output=True, text=True, env=self.env, stdin=subprocess.DEVNULL,
                              encoding="utf-8", errors="replace", **NO_WINDOW)
        try:
            data = json.loads(done.stdout.strip().split("\n")[-1]) if done.stdout.strip() else {}
        except ValueError:
            data = {}
        self.call_from_thread(self._compared, left, right, data, done.stderr.strip())

    def _compared(self, left: str, right: str, data: dict, error: str) -> None:
        self.status("")
        lp, rp = self.query_one("#left", Pane), self.query_one("#right", Pane)
        if "items" not in data:
            self.notify(core.safe(data.get("error") or error or T("Porovnanie zlyhalo.")), severity="error", markup=False)
            return
        if lp.path != left or rp.path != right:
            return
        lp.marks, rp.marks = {}, {}
        ranks = {"only": 2, "newer": 1, "older": 0}

        def mark(pane: Pane, name: str, kind: str) -> None:
            if ranks[kind] > ranks.get(pane.marks.get(name, ""), -1):
                pane.marks[name] = kind
        for item in data["items"]:
            path = str(item.get("path", ""))
            name = path.split("/", 1)[0]
            nested = "/" in path
            kind = item.get("kind")
            if kind == "onlyLeft":
                mark(lp, name, "newer" if nested else "only")
            elif kind == "onlyRight":
                mark(rp, name, "newer" if nested else "only")
            elif kind == "newerLeft":
                mark(lp, name, "newer")
                mark(rp, name, "older")
            elif kind == "newerRight":
                mark(rp, name, "newer")
                mark(lp, name, "older")
            else:   # rovnaký čas, iný obsah – obe strany
                mark(lp, name, "newer")
                mark(rp, name, "newer")
        lp.populate(keep=True)
        rp.populate(keep=True)
        if not data["items"]:
            self.notify(T("Žiadne rozdiely."), markup=False)
        else:
            self.notify(T("Rozdielov: %d vľavo, %d vpravo · Ctrl+D označí rozdiely v aktívnom paneli, F5 ich prenesie.")
                        % (sum(1 for k in lp.marks.values() if k != "older"), sum(1 for k in rp.marks.values() if k != "older")),
                        markup=False, timeout=10)

    def action_select_differences(self) -> None:
        pane = self.active
        if not pane.marks:
            self.notify(T("Najprv porovnajte panely (F9 → Porovnať panely)."), severity="warning", markup=False)
            return
        pane.selected = {name for name, kind in pane.marks.items() if kind in ("only", "newer")}
        pane.populate(keep=True)

    # --- hromadné premenovanie a duplikáty ---
    def action_multi_rename(self) -> None:
        pane = self.active
        if self.read_only(pane):
            return
        if pane.virtual is not None:
            self.notify(T("Hromadné premenovanie funguje v priečinku"), severity="warning", markup=False)
            return
        names = [e["name"] for e in pane.chosen()]
        if not names:
            self.notify(T("Nič nie je vybraté."), severity="warning", markup=False)
            return
        taken = {e["name"] for e in pane.all_entries}

        def done(results) -> None:
            if results:
                pairs = [(old, new) for old, new in zip(names, results) if old != new]
                pane.selected.clear()
                self._rename_many(pane, pairs)
        self.push_screen(RenameScreen(names, taken), done)

    @work(thread=True)
    def _rename_many(self, pane: Pane, pairs: list[tuple[str, str]]) -> None:
        """Premenovanie po krokoch; keď nový názov patrí inej položke (výmena), ide sa cez dočasné názvy a po chybe
        sa dočasné názvy vrátia. Nič sa neprepíše."""
        olds = {old.casefold() for old, _ in pairs}
        token = tokens.token_hex(4)
        if any(new.casefold() in olds and new.casefold() != old.casefold() for old, new in pairs):
            steps = [(old, f".rsc-rename-{token}-{i}") for i, (old, _) in enumerate(pairs)]
            steps += [(f".rsc-rename-{token}-{i}", new) for i, (_, new) in enumerate(pairs)]
        else:
            steps = list(pairs)
        error = ""
        if is_remote(pane.path):
            host, inner = split_remote(pane.path)
            quote = lambda name: remote_arg(posixpath.join(inner, name) if inner else name)  # noqa: E731
            # Po chybe sa vráti, čo sa už premenovalo (aj dočasné názvy pri výmene), v opačnom poradí.
            undo = " ".join(f"if [ -e {quote(b)} ] || [ -L {quote(b)} ]; then [ -e {quote(a)} ] || [ -L {quote(a)} ] || "
                            f"mv -- {quote(b)} {quote(a)}; fi;" for a, b in reversed(steps)) or ":;"
            body = f"undo() {{ {undo} }}; " + " ".join(
                f"if [ -e {quote(b)} ] || [ -L {quote(b)} ]; then echo exists >&2; undo; exit 17; fi; "
                f"mv -- {quote(a)} {quote(b)} || {{ undo; exit 1; }};" for a, b in steps)
            code, output = run_ssh(host, "sh -c " + shlex.quote(body), self.ssh_env)
            if code != 0:
                error = output or f"exit {code}"
        else:
            done: list[tuple[str, str]] = []
            try:
                for old, new in steps:
                    source, target = join(pane.path, old), join(pane.path, new)
                    # Nič sa neprepíše: cieľ smie existovať len ako tá istá položka (zmena veľkosti písmen na disku,
                    # ktorý ju nerozlišuje) – nie ako iný súbor, napr. „Foto.jpg“ vedľa „foto.jpg“.
                    if os.path.lexists(target) and not (os.path.lexists(source) and os.path.samefile(source, target)):
                        raise FileExistsError(17, os.strerror(17), new)
                    os.rename(source, target)
                    done.append((old, new))
            except OSError as problem:
                error = str(problem)
                for old, new in reversed(done):   # vrátiť, čo sa už premenovalo
                    try:
                        os.rename(join(pane.path, new), join(pane.path, old))
                    except OSError:
                        pass
        if error:
            self.call_from_thread(self.notify, core.safe(T("Premenovanie sa nedokončilo: %s") % error), severity="error",
                                  markup=False)
        self.call_from_thread(pane.load, None, pairs[0][1] if pairs and not error else None)

    def action_duplicates(self) -> None:
        pane = self.active
        if pane.archive or is_remote(pane.path):
            self.notify(T("Duplikáty sa hľadajú v priečinku na tomto počítači."), severity="warning", markup=False)
            return
        self.status(T("Hľadajú sa duplikáty…"))
        self._duplicates(pane.path)

    @work(thread=True)
    def _duplicates(self, base: str) -> None:
        digests: dict = {}
        groups = find_duplicates(base, self.show_hidden, digests)
        self.call_from_thread(self.status, "")
        if not groups:
            self.call_from_thread(self.notify, T("Žiadne duplikáty."), markup=False)
            return
        pane = self.active

        def closed(paths) -> None:
            if paths:
                entries = []
                for path in paths:
                    try:
                        info = os.stat(path)
                    except OSError:
                        continue
                    entries.append({"name": os.path.relpath(path, base), "dir": False, "size": info.st_size,
                                    "mtime": info.st_mtime})
                pane.show_virtual(T("Duplikáty"), base, entries)
                self.activate(pane)
            else:
                self.action_refresh()
        self.call_from_thread(self.push_screen, DuplicatesScreen(base, groups, digests), closed)

    # --- hľadanie súborov (výsledky ako zoznam v paneli) ---
    def action_search(self) -> None:
        pane = self.active
        if self.read_only(pane):
            return
        base = pane.path

        def go(answer) -> None:
            if answer:
                self.status(T("Hľadá sa…"))
                self._search(pane, base, answer)
        self.push_screen(SearchScreen(base, is_remote(base)), go)

    @work(thread=True, exclusive=True, group="search")
    def _search(self, pane: Pane, base: str, answer: dict) -> None:
        masks, text, deep = answer["masks"], answer["text"], answer["deep"]
        error, cut = "", False
        if is_remote(base):
            host, inner = split_remote(base)
            code, output = run_ssh(host, search_remote_command(inner, masks, text, deep, self.show_hidden), self.ssh_env,
                                   timeout=600, want_output=True)
            entries = []
            if code not in (0, 1) or (code == 1 and output and not output.startswith(("d ", "f "))):
                error = output or f"exit {code}"
            else:
                for item in output.split("\0"):
                    kind, _space, path = item.partition(" ")
                    path = path[2:] if path.startswith("./") else path
                    # Len cesty vnútri hľadaného priečinka (nič absolútne ani s „..“) – F8 by inak mazal mimo neho.
                    if kind in ("d", "f") and safe_relative(path):
                        entries.append({"name": path, "dir": kind == "d", "size": None, "mtime": None})
                cut = len(entries) > SEARCH_LIMIT
                entries = sorted(entries, key=lambda e: e["name"].casefold())[:SEARCH_LIMIT]
        else:
            try:
                entries, cut = search_local(base, masks, text, deep, self.show_hidden)
            except OSError as problem:
                entries, error = [], str(problem)
        self.call_from_thread(self._searched, pane, base, " ".join(masks) + (f" · {core.quoted(text)}" if text else ""),
                              entries, cut, error)

    def _searched(self, pane: Pane, base: str, title: str, entries: list[dict], cut: bool, error: str) -> None:
        self.status("")
        if error:
            self.notify(core.safe(T("Hľadanie zlyhalo: %s") % error), severity="error", markup=False)
            return
        if not entries:
            self.notify(T("Nič sa nenašlo."), markup=False)
            return
        pane.show_virtual(T("Hľadanie: %s") % title, base, entries)
        self.activate(pane)
        if cut:
            self.notify(T("Zobrazilo sa prvých %d nájdených.") % SEARCH_LIMIT, severity="warning", markup=False)

    # --- shell a uložené úlohy ---
    def action_shell(self) -> None:
        """Ctrl+O: panely sa skryjú a v aktuálnom priečinku sa otvorí shell (na serveri cez ssh); exit sa vráti."""
        pane = self.active
        if pane.archive:
            folder = os.path.dirname(pane.archive)
        else:
            folder = pane.path
        if is_remote(folder):
            host, inner = split_remote(folder)
            command = [ssh_tool(), "-t", *ssh_options(host), "--", host,
                       rsc_paths.login_shell(("cd -- " + remote_arg(inner) + " && " if inner else "") + 'exec "${SHELL:-/bin/sh}" -l')]
            # Windows: ssh z MSYS2 číta úvodzovky inak – ako pri ostatných príkazoch cez skript pre pribalený sh.
            command, cwd = exact_command(command)
        else:
            shell = os.environ.get("COMSPEC", "cmd.exe") if core.ON_WINDOWS else os.environ.get("SHELL") or "/bin/sh"
            command, cwd = [shell], folder
        with self.suspend():
            print(T("Príkazový riadok v %s – späť do panelov: exit") % core.safe(display_path(folder)), flush=True)
            try:
                subprocess.call(command, cwd=cwd)  # console-ok: deliberately visible, runs in the terminal
            except OSError as problem:
                print(core.safe(str(problem)))
        self.action_refresh()

    def _local_folder(self) -> str | None:
        """Priečinok aktívneho panela na tomto počítači (nie server, nie archív) – inak None s hlásením."""
        pane = self.active
        if pane.archive or is_remote(pane.path):
            self.notify(T("TFTP a sériová konzola pracujú s priečinkom na tomto počítači – otvorte ho v paneli."),
                        severity="warning", markup=False)
            return None
        return pane.path

    def action_tftp(self) -> None:
        folder = self._local_folder()
        if folder is None:
            return
        files = [e for e in self.active.chosen() if not e["dir"]]
        file = join(folder, files[0]["name"]) if files else None
        self.push_screen(TFTPScreen(folder, file))

    def action_wipe_device(self) -> None:
        def chosen(choice) -> None:
            if choice:
                self.push_screen(WipeProgressScreen(choice["device"], choice["fs"], choice["label"], choice.get("method", "overwrite")), finished)

        def finished(message) -> None:
            if message:
                self.notify(core.safe(message), markup=False, timeout=15)
            self.action_refresh()
        self.push_screen(WipeScreen(), chosen)

    def action_label_device(self) -> None:
        """Premenovať zväzok USB kľúča, karty alebo externého disku; panely, ktoré boli v ňom, sa presunú pod nový prípojný bod."""
        if self.transfer is not None:
            self.notify(T("Počkajte, kým skončí prebiehajúci prenos."), severity="warning", markup=False)
            return
        panes = [(pane, pane.path) for pane in self.query(Pane)]

        def finished(done) -> None:
            if not done:
                return
            result = done["result"]
            module = labeler()
            for pane, before in panes:
                if pane.archive or is_remote(before):
                    continue
                target = module.follow_path(before, result.get("oldMount", ""), result.get("newMount", ""))
                if target and os.path.isdir(target):
                    pane.load(target)
            self.notify(core.safe(done["text"]), markup=False, timeout=15)
            self.action_refresh()
        self.push_screen(LabelScreen(), finished)

    def action_serial(self) -> None:
        pane = self.active
        folder = None if pane.archive or is_remote(pane.path) else pane.path
        if not devices().SerialConsole.ports():
            self.notify(T("Nenašiel sa žiadny USB sériový kábel. Pripojte konzolový kábel (USB) a skúste znova."),
                        severity="warning", markup=False)
            return
        self.push_screen(SerialScreen(folder), self._serial_open)

    def _serial_open(self, choice) -> None:
        if not choice:
            return
        tool, port, speed, log = choice
        console = devices().SerialConsole
        command = console.command(tool, port, speed, log)
        if console.tool_name(tool) == "minicom":
            console.write_minirc()
        if core.ON_WINDOWS:
            try:
                subprocess.Popen(command, cwd=str(Path.home()))  # noqa: S603 – PuTTY je samostatné okno  # console-ok: deliberately visible window (PuTTY)
            except OSError as problem:
                self.notify(core.safe(str(problem)), severity="error", markup=False)
            return
        with self.suspend():
            print(T("Sériová konzola %s, %d b/s – späť do panelov: ukončite konzolu.") % (core.safe(port), speed), flush=True)
            print(console.hint(tool), flush=True)
            if log:
                print(T("Záznam: %s") % core.safe(log), flush=True)
            try:
                subprocess.call(command)  # console-ok: deliberately visible, runs in the terminal
            except OSError as problem:
                print(core.safe(str(problem)))
        self.action_refresh()

    @staticmethod
    def saved_jobs() -> list[dict]:
        """Uložené úlohy z okna appky: na macOS JSON so štruktúrou JobOptions, inde zoznam {name, mode, sources,
        destination, contents, flags}. Vráti [{name, mode, sources, destination, flags}] s prepínačmi jadra."""
        result = []
        raw = core.Settings.value("savedJobs")
        try:
            items = json.loads(raw) if isinstance(raw, (str, bytes)) else []
        except ValueError:
            items = []
        allowed = {"--contents", "--no-verify", "--compress", "--checksum-compare", "--skip-existing", "--update-only",
                   "--xattrs", "--no-partial", "--no-archive", "--keep-ds-store", "--via-ssh"}
        for item in items if isinstance(items, list) else []:
            if not isinstance(item, dict):
                continue
            options = item.get("options") if isinstance(item.get("options"), dict) else item
            mode, sources, destination = options.get("mode"), options.get("sources"), options.get("destination")
            if mode not in ("copy", "move", "mirror", "verify") or not isinstance(sources, list) or not isinstance(destination, str):
                continue
            flags: list[str] = []
            if "options" in item:   # macOS
                if options.get("contentsOnly"):
                    flags.append("--contents")
                if options.get("verifyAfter") is False:
                    flags.append("--no-verify")
                for key, flag in (("compress", "--compress"), ("checksumCompare", "--checksum-compare"),
                                  ("ignoreExisting", "--skip-existing"), ("updateOnly", "--update-only"), ("xattrs", "--xattrs")):
                    if options.get(key):
                        flags.append(flag)
                if options.get("excludeDSStore") is False:
                    flags.append("--keep-ds-store")
                if isinstance(options.get("bwlimitMB"), (int, float)) and options["bwlimitMB"] > 0:
                    flags += ["--bw", f"{options['bwlimitMB']:g}"]
                if isinstance(options.get("excludes"), str) and options["excludes"].strip():
                    flags += ["--excludes", options["excludes"]]
            else:                   # okno Qt (Linux, Windows)
                if item.get("contents"):
                    flags.append("--contents")
                raw_flags = [f for f in item.get("flags") or [] if isinstance(f, str)]
                index = 0
                while index < len(raw_flags):
                    flag = raw_flags[index]
                    if flag in ("--bw", "--excludes") and index + 1 < len(raw_flags):
                        flags += [flag, raw_flags[index + 1]]
                        index += 2
                        continue
                    if flag in allowed:
                        flags.append(flag)
                    index += 1
            result.append({"name": str(item.get("name") or f"{mode}: {destination}"), "mode": mode,
                           "sources": [s for s in sources if isinstance(s, str)], "destination": destination, "flags": flags})
        return result

    def action_saved_jobs(self) -> None:
        jobs = self.saved_jobs()
        options = [(str(i), Text.assemble(core.safe(job["name"]),
                                          ("  " + core.safe(f"{job['mode']}: {', '.join(job['sources'][:2])} → {job['destination']}"), "dim")))
                   for i, job in enumerate(jobs)]

        def picked(key) -> None:
            if key is None:
                return
            job = jobs[int(key)]
            missing = next((s for s in job["sources"] if not is_remote(s) and not os.path.lexists(s)), None)
            if missing:
                self.notify(T("Zdroj úlohy sa nenašiel: %s") % core.safe(missing), severity="error", markup=False)
                return
            contents = "--contents" in job["flags"]
            extra = [f for f in job["flags"] if f != "--contents"]
            message = Text(core.safe(f"{job['mode']}: {', '.join(job['sources'])} → {job['destination']}"))
            if job["mode"] == "mirror":
                message.append("\n\n" + T("Cieľ bude presnou kópiou zdroja: čo v cieli je a v zdroji nie, sa ZMAŽE."))
            self.push_screen(Confirm(T("Spustiť úlohu „%s“?") % core.safe(job["name"]), message, T("Spustiť"),
                                     danger=job["mode"] in ("mirror", "move")),
                             lambda yes: yes and self.run_transfer(job["mode"], job["sources"], job["destination"],
                                                                   contents, extra, "⏵ " + job["name"]))
        self.push_screen(Choose(T("Uložené úlohy"), options, T("Žiadne uložené úlohy – uložíte ich v okne appky (Úlohy → Uložiť ako úlohu).")),
                         picked)

    # --- archívy: rozbaliť a zbaliť ---
    def action_unpack(self) -> None:
        pane, target = self.active, self.other
        if self.read_only(target) or self.in_results(target):
            return
        if pane.archive:
            names = [e["name"] for e in pane.chosen()]
            paths = [pane.archive + "/" + (posixpath.join(pane.inner, n) if pane.inner else n) for n in names]
            self._unpack(paths, target.path, os.path.basename(pane.archive), None)
            return
        entry = pane.current_entry()
        if not entry or entry["dir"] or is_remote(pane.path) or not is_archive_name(entry["name"]):
            self.notify(T("Postavte kurzor na archív (zip, tar, 7z …) alebo otvorte archív a označte v ňom položky."),
                        severity="warning", markup=False)
            return
        archive = join(pane.path, entry["name"])
        stem = os.path.basename(entry["name"])   # v zozname výsledkov je meno cesta
        for suffix in sorted(ARCHIVE_SUFFIXES, key=len, reverse=True):
            if stem.lower().endswith(suffix):
                stem = stem[:-len(suffix)] or stem
                break
        self._unpack(None, join(target.path, stem), entry["name"], archive)

    @work(thread=True)
    def _unpack(self, paths: list[str] | None, destination: str, label: str, archive: str | None) -> None:
        self.call_from_thread(self.status, T("Rozbaľuje sa…"))
        try:
            if paths is None:
                paths = [archive + "/" + e["name"] for e in list_archive(archive, "", self.env)]
            extracted, cleanup = extract_archive(paths, self.env)
        except OSError as problem:
            self.call_from_thread(self.notify, core.safe(str(problem)), severity="error", markup=False)
            self.call_from_thread(self.status, "")
            return
        self.call_from_thread(self.status, "")
        self.call_from_thread(self.run_transfer, "copy", extracted, destination, False, [],
                              f"{T('Rozbaliť')}: {label} → {display_path(destination)}", [cleanup] if cleanup else [])

    def action_pack(self) -> None:
        pane, target = self.active, self.other
        if self.read_only(pane, target) or self.in_results(pane, target):
            return
        if is_remote(pane.path) or is_remote(target.path):
            self.notify(T("Zbaliť sa dajú súbory na tomto počítači do priečinka na tomto počítači."), severity="warning",
                        markup=False)
            return
        items = pane.chosen()
        if not items:
            self.notify(T("Nič nie je vybraté."), severity="warning", markup=False)
            return
        default = (items[0]["name"] if len(items) == 1 else os.path.basename(pane.path.rstrip("\\/")) or "archiv") + ".zip"

        def go(name) -> None:
            if not name:
                return
            name = name.strip()
            if not name.lower().endswith(".zip"):
                name += ".zip"
            if "/" in name or "\\" in name:
                self.notify(T("Názov nesmie obsahovať lomku."), severity="error", markup=False)
                return
            self._pack([join(pane.path, e["name"]) for e in items], join(target.path, name))
        self.push_screen(Ask(T("Zbaliť do ZIP"), T("Názov archívu v druhom paneli:"), default, T("Zbaliť")), go)

    @work(thread=True)
    def _pack(self, paths: list[str], archive: str) -> None:
        import zipfile
        self.call_from_thread(self.status, T("Balí sa…"))
        error = ""
        if os.path.lexists(archive):
            error = T("Archív %s už existuje.") % archive
        else:
            try:
                with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, allowZip64=True) as bundle:
                    for path in paths:
                        base = os.path.dirname(path.rstrip("\\/"))
                        if os.path.isdir(path) and not os.path.islink(path):
                            for folder, dirs, files in os.walk(path):
                                dirs[:] = [d for d in dirs if not os.path.islink(os.path.join(folder, d))]
                                relative = os.path.relpath(folder, base)
                                if not files and not dirs:
                                    bundle.writestr(relative.replace(os.sep, "/") + "/", "")
                                for file in files:
                                    full = os.path.join(folder, file)
                                    if not os.path.islink(full):
                                        bundle.write(full, os.path.relpath(full, base))
                        elif not os.path.islink(path):
                            bundle.write(path, os.path.basename(path))
            except OSError as problem:
                error = str(problem)
                try:
                    os.remove(archive)
                except OSError:
                    pass
        self.call_from_thread(self.status, "")
        if error:
            self.call_from_thread(self.notify, core.safe(error), severity="error", markup=False)
        else:
            self.call_from_thread(self.notify, T("Zbalené: %s") % core.safe(display_path(archive)), markup=False)
        self.call_from_thread(self.action_refresh)

    # --- PDF a MKV (rsc_pdf.py, rsc_mkv.py: to isté ako rscc pdf a rscc mkv a ako v okne appky) ---
    def _local_files(self, wanted, empty: str) -> list[str] | None:
        """Vybrané súbory tohto počítača, ktoré vyhovujú `wanted(názov)`; inak upozornenie a None."""
        pane = self.active
        if self.read_only(pane) or self.in_results(pane):
            return None
        if is_remote(pane.path):
            self.notify(T("PDF a videá MKV sa dajú upraviť len na tomto počítači."), severity="warning", markup=False)
            return None
        paths = [join(pane.path, e["name"]) for e in pane.chosen() if not e["dir"] and wanted(e["name"])]
        if not paths:
            self.notify(empty, severity="warning", markup=False)
            return None
        return paths

    def action_pdf(self) -> None:
        paths = self._local_files(lambda name: name.lower().endswith(".pdf"), T("Označte súbory PDF."))
        if paths is None:
            return
        problem = core.pdf_engine().pdf_tools_problem()
        if problem:
            self.notify(core.safe(problem), severity="error", markup=False)
            return
        suffix = f" ({len(paths)})" if len(paths) > 1 else ""
        options = [("split", T("Rozdeliť na strany") + suffix), ("extract", T("Vybrať strany…") + suffix),
                   ("rotate", T("Otočiť strany…") + suffix),
                   ("compress", T("Zmenšiť…") + suffix),
                   ("lock", T("Zamknúť heslom…") + suffix), ("unlock", T("Odomknúť…") + suffix)]

        def picked(key) -> None:
            if key:
                self.call_later(self._pdf_dialog, key, paths)
        self.push_screen(Choose("PDF", options), picked)

    def _pdf_dialog(self, key: str, paths: list[str]) -> None:
        if key == "split":
            self._pdf_split_check(paths)
        elif key == "extract":
            self.push_screen(Ask(T("Vybrať strany z PDF"), T("Napíšte strany, napríklad 1-3,7. Nové PDF vznikne vedľa originálu, originál ostane."),
                                 "", T("Vybrať strany")),
                             lambda pages: self._pdf_work("extract", paths, pages=pages) if pages and pages.strip() else None)
        elif key == "rotate":
            angles = [("90", T("o 90 ° doprava")), ("180", T("o 180 °")), ("270", T("o 90 ° doľava"))]

            def angle_picked(angle) -> None:
                if not angle:
                    return
                self.push_screen(Ask(T("Otočiť strany PDF"), T("Nové PDF vznikne vedľa originálu, originál ostane. Prázdne pole znamená všetky strany.")
                                     + "\n" + T("Strany:"), "", T("Otočiť")),
                                 lambda pages: self._pdf_work("rotate", paths, pages=(pages or "").strip(), angle=int(angle))
                                 if pages is not None else None)
            self.push_screen(Choose(T("Otočiť:"), angles), angle_picked)
        elif key == "compress":
            qualities = [("small", T("Malé (najmenší súbor)")), ("medium", T("Stredné (do e-mailu)")), ("print", T("Na tlač"))]
            self.push_screen(Choose(T("Zmenšiť…"), qualities),
                             lambda quality: self._pdf_work("compress", paths, quality=quality) if quality else None)
        elif key == "lock":
            def first(password) -> None:
                if password is None:
                    return
                if not password:
                    self.notify(T("Heslo nesmie byť prázdne."), severity="warning", markup=False)
                    return

                def again(second) -> None:
                    if second is None:
                        return
                    if second != password:
                        self.notify(T("Heslá sa nezhodujú alebo sú prázdne."), severity="error", markup=False)
                        return
                    self._pdf_work("lock", paths, secret=Secret(password))
                self.push_screen(Ask(T("Zamknúť PDF heslom"), T("Znova:"), "", T("Zamknúť"), password=True), again)
            self.push_screen(Ask(T("Zamknúť PDF heslom"), T("Heslo sa bude pýtať pri otvorení. Keď ho zabudnete, PDF sa nedá otvoriť. Nové PDF vznikne vedľa originálu.")
                                 + "\n" + T("Heslo:"), "", T("Zamknúť"), password=True), first)
        elif key == "unlock":
            self.push_screen(Ask(T("Odomknúť PDF"), T("Zadajte aktuálne heslo. Nové PDF bez hesla vznikne vedľa originálu.") + "\n" + T("Heslo:"),
                                 "", T("Odomknúť"), password=True),
                             lambda password: self._pdf_work("unlock", paths, secret=Secret(password)) if password else None)

    @work(thread=True, group="pdf")
    def _pdf_split_check(self, paths: list[str]) -> None:
        """Počet strán a voľné miesto sa zisťujú v pracovnom vlákne; pýta sa až v hlavnom."""
        self.call_from_thread(self.status, T("Pracujem…"))
        lines = core.pdf_engine().pdf_split_warnings(paths)
        self.call_from_thread(self.status, "")

        def ask() -> None:
            if not lines:
                self._pdf_work("split", paths)
                return
            self.push_screen(Confirm(T("Rozdeliť na strany"), Text(core.safe("\n".join(lines)) + "\n\n" + T("Pokračovať?")), T("Rozdeliť")),
                             lambda yes: self._pdf_work("split", paths) if yes else None)
        self.call_from_thread(ask)

    def _pdf_work(self, action: str, paths: list[str], pages: str = "", angle: int = 0, quality: str = "medium", secret: Secret | None = None) -> None:
        """Obsadí úpravu PDF hneď (v hlavnom vlákne) a spustí ju na pozadí; keď už jedna beží, len to oznámi."""
        if self.pdf_cancel is not None or self.terminating:
            self.notify(T("Pracujem…"), severity="warning", markup=False)
            if secret:
                secret.value = ""
            return
        cancel = self.pdf_cancel = threading.Event()
        try:
            self._pdf_run(cancel, action, paths, pages, angle, quality, secret)
        except BaseException:
            self.pdf_cancel = None
            if secret:
                secret.value = ""
            raise

    @work(thread=True, group="pdf", description="PDF")
    def _pdf_run(self, cancel: threading.Event, action: str, paths: list[str], pages: str = "", angle: int = 0, quality: str = "medium",
                 secret: Secret | None = None) -> None:
        self._pdf_thread(cancel, action, paths, pages, angle, quality, secret)

    def _pdf_thread(self, cancel: threading.Event, action: str, paths: list[str], pages: str, angle: int, quality: str,
                    secret: Secret | None) -> None:
        try:
            self._pdf_body(cancel, action, paths, pages, angle, quality, secret)
        finally:
            self.pdf_cancel = None   # vždy sa uvoľní (aj po výnimke), inak by sa appka nedala ukončiť bez otázky
            if secret:
                secret.value = ""   # aj keď zlyhalo ešte pred prácou (napr. chýbajúci modul)

    def _pdf_body(self, cancel: threading.Event, action: str, paths: list[str], pages: str, angle: int, quality: str,
                  secret: Secret | None) -> None:
        engine = core.pdf_engine()
        password = secret.value if secret else ""
        self.call_from_thread(self.status, T("Pracujem…"))
        made: list[str] = []
        errors: list[str] = []
        cancelled = False
        for path in paths:
            if cancel.is_set():
                cancelled = True
                break
            try:
                if action == "split":
                    made += engine.pdf_split([path], cancel)
                elif action == "extract":
                    made += engine.pdf_extract([path], pages)
                elif action == "rotate":
                    made += engine.pdf_rotate([path], angle, pages)
                elif action == "compress":
                    made += engine.pdf_compress([path], quality, cancel)
                elif action == "lock":
                    made += engine.pdf_lock([path], password)
                else:
                    made += engine.pdf_unlock([path], password)
            except engine.PdfCancelled:
                cancelled = True
                break
            except (RuntimeError, OSError) as problem:
                errors.append(str(problem))
            except Exception:   # noqa: BLE001 – text cudzej výnimky (aj argv, heslo) sa nikdy nezobrazí
                errors.append(engine._pdf_error_text(path))
        password = ""
        if secret:
            secret.value = ""
        self.call_from_thread(self.status, "")
        if cancelled:
            self.call_from_thread(self.notify, T("Zrušené."), markup=False)
        for text in errors:
            self.call_from_thread(self.notify, core.safe(text), severity="error", markup=False, timeout=12)
        if made:
            names = ", ".join(os.path.basename(p) for p in made[:3]) + (" …" if len(made) > 3 else "")
            self.call_from_thread(self.notify, T("Hotovo: %s") % core.safe(names), markup=False)
        if action == "compress" and made and engine.ghostscript_tool():
            note = engine.ghostscript_note(engine.ghostscript_tool())
            if note:
                self.call_from_thread(self.notify, core.safe(note), severity="warning", markup=False, timeout=12)
        self.call_from_thread(self.action_refresh)

    def action_mkv(self) -> None:
        paths = self._local_files(lambda name: name.lower().endswith((".mkv", ".mka", ".mks", ".webm")), T("Označte jeden súbor MKV."))
        if paths is None:
            return
        if len(paths) != 1:
            self.notify(T("Označte jeden súbor MKV."), severity="warning", markup=False)
            return
        if self.mkv_cancel is not None or self.terminating:
            self.notify(T("Pracujem…"), severity="warning", markup=False)
            return
        if not core.mkv_tool("mkvmerge") or not core.mkv_tool("mkvextract"):
            self.notify(core.mkv_missing(), severity="error", markup=False, timeout=12)
            return
        # Obsadené hneď (v hlavnom vlákne), nie až v pracovnom: druhé F9 → MKV počas nahrávania stôp alebo okna s výberom
        # tak nespustí druhú úpravu a ukončenie appky vie, že niečo beží. Uvoľní sa na každej ceste von.
        self.mkv_cancel = core.mkv_engine().Cancel()
        try:
            self._mkv_load(paths[0], self.mkv_cancel)
        except BaseException:
            self.mkv_cancel = None
            raise

    @work(thread=True, group="mkv")
    def _mkv_load(self, path: str, cancel: threading.Event) -> None:
        mkv = core.mkv_engine()
        handed_over = False
        try:
            self.call_from_thread(self.status, T("Pracujem…"))
            try:
                tracks = mkv.load_tracks(core.mkv_tool("mkvmerge"), path, cancel)
            except (mkv.MkvError, OSError) as problem:
                self.call_from_thread(self.status, "")
                if not cancel.is_set():
                    self.call_from_thread(self.notify, core.safe(str(problem)), severity="error", markup=False)
                return
            self.call_from_thread(self.status, "")
            if cancel.is_set():
                return

            def picked(answer) -> None:
                self.mkv_dialog_open = False
                if answer and not self.terminating and self.mkv_cancel is cancel:
                    self._mkv_work(path, tracks, answer["mode"], answer["ids"], cancel)
                elif self.mkv_cancel is cancel:
                    self.mkv_cancel = None   # okno zrušené (Zrušiť, Esc) alebo appka sa ukončuje: úprava je voľná
            self.mkv_dialog_open = True
            self.call_from_thread(self.push_screen, MkvScreen(os.path.basename(path), tracks), picked)
            handed_over = True
        finally:
            if not handed_over:
                self.mkv_cancel, self.mkv_dialog_open = None, False

    @work(thread=True, group="mkv")
    def _mkv_work(self, path: str, tracks: list[dict], mode: str, ids: list[int], cancel: threading.Event) -> None:
        mkv = core.mkv_engine()
        self.mkv_cancel = cancel

        def progress(percent: int) -> None:
            self.call_from_thread(self.status, f"{T('Pracujem…')} {percent} %")
        try:
            if mode == "keep":
                defaults = {t["id"] for t in tracks if t["default"] and t["id"] in ids}
                done = mkv.remux(core.mkv_tool("mkvmerge"), path, tracks, set(ids), defaults, progress, cancel)
            else:
                done = mkv.extract(core.mkv_tool("mkvextract"), path, tracks, set(ids), progress, cancel)
        except (mkv.MkvError, OSError) as problem:
            done = {"ok": False, "error": str(problem), "paths": [], "warnings": [], "cancelled": False}
        finally:
            self.mkv_cancel = None
        self.call_from_thread(self.status, "")
        if done.get("cancelled"):
            self.call_from_thread(self.notify, T("Zrušené."), markup=False)
        elif done.get("ok"):
            names = ", ".join(os.path.basename(p) for p in done.get("paths", [])[:3])
            self.call_from_thread(self.notify, T("Hotovo: %s") % core.safe(names), markup=False)
            for warning in done.get("warnings", [])[:3]:
                self.call_from_thread(self.notify, core.safe(warning), severity="warning", markup=False)
        else:
            self.call_from_thread(self.notify, core.safe(done.get("error") or T("zlyhalo")), severity="error", markup=False, timeout=12)
        self.call_from_thread(self.action_refresh)

    def run_transfer(self, mode: str, sources: list[str], destination: str, contents: bool = False,
                     extra: list[str] | None = None, title: str = "", cleanup: list[str] | None = None) -> None:
        """Prenos; keď už iný beží, otázka: spustiť hneď popri ňom, alebo do fronty (prenosy vo fronte idú po jednom)."""
        # Cesta s pomlčkou na začiatku (napr. z upravených uložených úloh) by jadro vzalo ako voľbu.
        bad = next((p for p in [destination, *sources] if p.startswith("-")), None)
        if bad is not None:
            self.notify(T("Cesta nesmie začínať pomlčkou: %s") % core.safe(bad), severity="error", markup=False)
            return
        # Server → server: najprv kontrola spojenia (na pozadí), prípadne nastavenie prístupu alebo prenos cez tento počítač.
        try:
            pair = core.pair_endpoints(sources, destination)
        except core.UsageError as problem:
            self.notify(core.safe(str(problem)), severity="error", markup=False)
            return
        if pair is not None and "--via-mac" not in (extra or []):
            def proceed(via_this_computer: bool) -> None:
                self._start_transfer(mode, sources, destination, contents, (extra or []) + (["--via-mac"] if via_this_computer else []),
                                     title, cleanup)
            self._pair_check(pair, proceed)
            return
        self._start_transfer(mode, sources, destination, contents, extra, title, cleanup)

    # --- server → server ---
    @work(thread=True, group="pair")
    def _pair_check(self, pair: tuple[str, str], proceed) -> None:
        a, b = pair
        self.call_from_thread(self.status, T("Kontrolujem spojenie servera %s so serverom %s…") % (core.safe(core.remote_host(a)), core.safe(core.remote_host(b))))
        result = core.pair_call("--pair-check", a, b, env=self.env)
        self.call_from_thread(self.status, "")
        self.call_from_thread(self._pair_decide, pair, result, proceed)

    def _pair_decide(self, pair: tuple[str, str], result: dict | None, proceed) -> None:
        a, b = pair
        host_a, host_b = core.safe(core.remote_host(a)), core.safe(core.remote_host(b))
        kind = (result or {}).get("result")
        detail = core.safe(str((result or {}).get("detail") or ""))
        if result is None:
            self.notify(T("Kontrola spojenia medzi servermi nevrátila výsledok."), severity="error", markup=False)
        elif kind == "ok":
            proceed(False)
        elif kind == "sameHost":
            self.notify(detail, severity="warning", markup=False, timeout=10)
        elif kind == "auth":
            def answered(choice) -> None:
                if choice is True:
                    self._pair_setup(pair, proceed)
                elif choice == "extra":
                    proceed(True)
            self.push_screen(Confirm(T("Server %s sa na server %s neprihlási") % (host_a, host_b),
                                     Text(core.pair_setup_text(a, b)), T("Nastaviť prístup"), danger=True,
                                     extra=T("Preniesť cez tento počítač")),
                             answered)
        else:
            # hostKey, unreachable, proxy, noRsync: jedine cez tento počítač (overenie kľúča servera sa nikdy neobchádza).
            self._pair_offer_via(T("Spojenie medzi servermi nejde"), detail, host_a, host_b, proceed)

    def _pair_offer_via(self, title: str, detail: str, host_a: str, host_b: str, proceed) -> None:
        self.push_screen(Confirm(title, Text(detail + "\n\n" + T("Súbory prejdú cez tento počítač: najprv zo servera %s sem a potom na server %s.") % (host_a, host_b)),
                                 T("Preniesť cez tento počítač")),
                         lambda yes: yes and proceed(True))

    @work(thread=True, group="pair")
    def _pair_setup(self, pair: tuple[str, str], proceed) -> None:
        a, b = pair
        self.call_from_thread(self.status, T("Nastavujem prístup…"))
        result = core.pair_call("--pair-setup", a, b, core.PAIR_SETUP_TIMEOUT, env=self.env)
        self.call_from_thread(self.status, "")
        if result is not None and result.get("result") == "ok":
            self.call_from_thread(proceed, False)
        else:
            detail = core.safe(str((result or {}).get("detail") or T("Kontrola spojenia medzi servermi nevrátila výsledok.")))
            self.call_from_thread(self._pair_offer_via, T("Nastavenie prístupu nevyšlo"), detail,
                                  core.safe(core.remote_host(a)), core.safe(core.remote_host(b)), proceed)

    def _start_transfer(self, mode: str, sources: list[str], destination: str, contents: bool = False,
                        extra: list[str] | None = None, title: str = "", cleanup: list[str] | None = None) -> None:
        arguments = ["--headless", mode, destination, *sources]
        if contents:
            arguments.append("--contents")
        arguments += extra or []
        job = Job(mode, sources, destination, arguments, title or f"{mode}: {display_path(destination)}")
        job.cleanup = cleanup or []
        if not any(j.active for j in self.jobs):
            self.jobs.append(job)
            self.pump()
            return

        def chosen(how: str | None) -> None:
            if how is None:
                self.status(T("Prenos zrušený – nič sa nezmenilo."))
                return
            waits = how == "now" and self.colliding(job)
            job.queued = how == "queue" or waits
            job.waits_for = {j.id for j in self.jobs if j.state == "running"} if job.queued else set()
            self.jobs.append(job)
            if waits:
                self.notify(self.collision_note(job), markup=False)
            elif job.queued:
                self.notify(T("Prenos je vo fronte – spustí sa, keď skončí to, čo beží teraz (Ctrl+T)."), markup=False)
            self.pump()

        choices = [("queue", T("Do fronty – počká, kým skončí to, čo beží teraz"))]
        busy = self.colliding(job)
        if not busy:
            choices.append(("now", T("Spustiť hneď popri ňom")))
        title = T("Iný prenos práve zapisuje na to isté miesto") if busy else T("Už beží iný prenos – „%s“") % core.safe(job.title)
        self.push_screen(Choose(title, choices), chosen)

    def colliding(self, job: Job) -> bool:
        """Zapisuje niektorý bežiaci prenos na to isté miesto? Taký prenos nejde popri ňom, naraz by si prepísali súbory."""
        def what(j: Job) -> tuple:
            return j.mode, j.sources, j.destination, j.arguments
        # Zrušený prenos, ktorého proces ešte neskončil, stále zapisuje.
        return any(j is not job and j.working
                   and rsc_paths.transfers_collide(what(j), what(job), is_remote) for j in self.jobs)

    @staticmethod
    def collision_note(job: Job) -> str:
        return T("„%s“ čaká vo fronte: iný prenos práve zapisuje na to isté miesto.") % core.safe(job.title)

    def _launch(self, job: Job) -> None:
        job.state = "running"
        job.working = True
        job.text = T("Prenos")
        self.query_one("#bar", ProgressBar).update(total=100, progress=0)
        self._transfer(job)

    def pump(self) -> None:
        """Spustí prenosy, ktoré nečakajú vo fronte, a prvý z fronty, keď skončilo všetko, na čo čaká;
        obnoví riadok s priebehom."""
        for job in [j for j in self.jobs if j.state == "queued" and not j.queued]:
            if self.colliding(job):   # napr. práve zrušený prenos ešte dobieha
                job.queued = True
            else:
                self._launch(job)
        running = [j for j in self.jobs if j.state == "running"]
        first = next((j for j in self.jobs if j.state == "queued" and j.queued), None)
        if first is not None and not any(j.from_queue or j.id in first.waits_for for j in running) and not self.colliding(first):
            first.from_queue = True
            first.waits_for = set()
            self._launch(first)
        self.show_progress()

    def start_now(self, job: Job) -> None:
        """Prenos z fronty sa spustí hneď popri tých, čo bežia."""
        if job.state == "queued":
            if self.colliding(job):
                self.notify(self.collision_note(job), severity="warning", markup=False)
                return
            job.queued = False
            job.waits_for = set()
            self.pump()

    def move_in_queue(self, job: Job, delta: int) -> bool:
        """Posunie čakajúci prenos vo fronte o jedno miesto (-1 skôr, +1 neskôr)."""
        waiting = [j for j in self.jobs if j.state == "queued" and j.queued]
        if job not in waiting:
            return False
        index = waiting.index(job)
        if not 0 <= index + delta < len(waiting):
            return False
        other = waiting[index + delta]
        a, b = self.jobs.index(job), self.jobs.index(other)
        self.jobs[a], self.jobs[b] = other, job
        # Fronta ide po jednom: obom stačí čakať na to, na čo čakal ktorýkoľvek z nich.
        union = job.waits_for | other.waits_for
        job.waits_for, other.waits_for = set(union), set(union)
        self.pump()
        return True

    def show_progress(self) -> None:
        running = [j for j in self.jobs if j.state == "running"]
        job = running[0] if running else None
        panel = self.query_one("#progress")
        if job is None:
            panel.remove_class("running")
            return
        panel.add_class("running")
        waiting = sum(1 for j in self.jobs if j.state == "queued")
        text = ("⏸ " if job.paused else "🛡 " if job.result.get("phase") == "verify" else "") + core.safe(job.text)
        if len(running) > 1:
            text += "  · " + T("beží: %d") % len(running)
        if waiting:
            text += "  · " + T("vo fronte: %d") % waiting
        self.query_one("#progress-text", Static).update(Text(text, style="bold cyan" if job.result.get("phase") == "verify" else ""))
        bar = self.query_one("#bar", ProgressBar)
        if job.percent is None:
            bar.update(total=None)   # percento sa nedá určiť: neurčitý pruh
        else:
            bar.update(total=100, progress=job.percent)

    @work(thread=True, group="transfer")
    def _transfer(self, job: Job) -> None:
        command = [core.engine_or_exit(), "-language", core.LANG_CODE, *job.arguments, "--json", "--control"]
        host = core.remote_host(job.destination) if is_remote(job.destination) else next(
            (core.remote_host(a) for a in job.sources if is_remote(a)), "")
        env = {**self.env, "RSC_HOST": host} if host else self.env
        try:
            process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, bufsize=0,
                                       **NO_WINDOW)
        except OSError as problem:
            self.call_from_thread(self._transfer_done, job, {"ok": False, "text": str(problem)})
            return
        job.process = process
        if job.state == "cancelled":  # zrušený skôr, než sa stihol spustiť
            self._send(job, "cancel")
        result: dict = {}
        for raw in process.stdout:
            try:
                event = json.loads(raw)
            except ValueError:
                continue
            if "output" in event:
                continue
            if event.get("done"):
                result = event
                continue
            if event.get("state") in ("running", "paused"):
                self.call_from_thread(self._transfer_progress, job, event)
        process.wait()
        self.call_from_thread(self._transfer_done, job, result or {"ok": False, "text": f"exit {process.returncode}"})

    def _transfer_progress(self, job: Job, event: dict) -> None:
        text = event.get("text", "")
        file = event.get("file") or ""
        if file and event.get("phase") == "transfer" and not core.STATS_LINE.match(file):
            text += "  " + file
        job.text = text
        job.paused = event.get("state") == "paused"
        phase = event.get("phase")
        if phase != job.result.get("phase"):
            job.percent = None   # nová fáza: percento z predchádzajúcej sa nezobrazuje
        job.result["phase"] = phase
        if "percent" in event:
            # null (alebo neplatná hodnota) = neznáme: neurčitý pruh, nie stará hodnota
            value = event["percent"]
            ok = isinstance(value, (int, float)) and not isinstance(value, bool)
            number = float(value) if ok and value == value and abs(value) != float("inf") else None   # NaN a ±inf sú neznáme
            job.percent = None if number is None else min(100.0, max(0.0, number))
        self.show_progress()

    def _transfer_done(self, job: Job, result: dict) -> None:
        for folder in job.cleanup:
            if Path(folder).name.startswith("rsc-archive-") and Path(folder).parent == Path(tempfile.gettempdir()).resolve():
                shutil.rmtree(folder, ignore_errors=True)
        cancelled = job.state == "cancelled"
        job.result = result
        job.process = None
        job.working = False
        job.paused = False
        ok = bool(result.get("ok"))
        job.state = "cancelled" if cancelled else ("done" if ok else "failed")
        text = core.safe(result.get("text", ""))
        if not ok and result.get("error") and result["error"] != result.get("text"):
            text += "\n" + core.safe(result["error"])
        job.text = text
        differences = result.get("differences") or []
        severity = "information" if ok and not differences else ("warning" if ok else "error")
        if result.get("missingRsync"):
            text += "\n" + core.T("Server nemá rsync. Skúste --via-ssh (prenos cez ssh a tar, bez overenia) alebo nainštalujte rsync na server.")
        elif result.get("rsyncStatus") in core.CONNECTION_STATUSES:
            text += "\n" + core.T("Spojenie so serverom alebo prihlásenie zlyhalo. Skontrolujte adresu, sieť a heslo alebo kľúč (heslo sa dá uložiť v appke).")
        self.notify((core.safe(job.title) + "\n" + text) if job.title else text, severity=severity, markup=False,
                    timeout=8 if ok else 15)
        self.status(text.splitlines()[0] if text else "")
        if differences and len(self.screen_stack) == 1:
            body = (T("Rozdiely (%d):") % len(differences)) + "\n\n" + "\n".join(differences[:2000])
            self.push_screen(Viewer(T("Porovnanie"), body.encode("utf-8"), False))
        self.action_refresh()
        self.pump()

    def _send(self, job: Job, command: str) -> None:
        process = job.process
        if process is None:
            return
        try:
            process.stdin.write(command.encode() + b"\n")
            process.stdin.flush()
        except (OSError, ValueError):
            pass

    def toggle_pause(self, job: Job) -> None:
        if job.state == "running":
            self._send(job, "pause")

    def cancel_job(self, job: Job) -> None:
        if job.state == "queued":
            job.state = "cancelled"
            job.text = T("Zrušené.")
            self.pump()
        elif job.state == "running":
            job.state = "cancelled"
            job.text = T("Prenos sa ruší…")
            self._send(job, "cancel")

    def cancel_transfer(self) -> None:
        """Zruší bežiaci prenos (ponuka F9); čakajúce ostanú vo fronte."""
        job = next((j for j in self.jobs if j.state == "running"), None)
        if job is not None:
            self.status(T("Prenos sa ruší…"))
            self.cancel_job(job)

    def action_transfers(self) -> None:
        self.push_screen(TransfersScreen())

    # --- veľkosť priečinkov a kontrolné súčty ---
    def action_info(self) -> None:
        """Alt+Enter: informácie o vybraných položkách (alebo o tej pod kurzorom)."""
        pane = self.active
        chosen = pane.chosen()
        if not chosen:
            return
        plain = pane.archive is None and pane.virtual is None and not is_remote(pane.path)

        def shown_path(entry: dict) -> str:
            if pane.archive:
                return display_path(pane.archive + "/" + (posixpath.join(pane.inner, entry["name"]) if pane.inner else entry["name"]))
            return display_path(join(pane.path, entry["name"]))
        job: tuple | None = None
        if len(chosen) == 1:
            entry = chosen[0]
            ext = os.path.splitext(entry["name"])[1].lstrip(".").upper()
            state = {"items": 1, "type": T("Priečinok") if entry["dir"] else (ext or T("Súbor")), "count": None,
                     "info": {"name": entry["name"], "path": shown_path(entry), "kind": "dir" if entry["dir"] else "file",
                              "size": None if entry["dir"] else entry.get("size"), "mtime": entry.get("mtime")}}
            if plain:
                real = join(pane.path, entry["name"])
                state["info"]["path"] = real
                state["count"] = {"done": False} if entry["dir"] else None
                job = ("single", real, entry["name"])
            title = entry["name"]
        else:
            state = {"items": len(chosen), "count": {"done": False}}
            if plain:
                job = ("multi", [(join(pane.path, e["name"]), e["dir"], e.get("size")) for e in chosen])
            else:
                state["count"] = ({"done": True, "bytes": sum(e.get("size") or 0 for e in chosen), "unreadable": 0}
                                  if not any(e["dir"] for e in chosen) else None)
            title = T("Označené položky")
        self.push_screen(InfoScreen(title, state, job))

    def action_cast(self) -> None:
        """F9 → Poslať do TV…: vybrané súbory lokálneho panela (priečinok sa rozbalí o jednu úroveň) → výber zariadenia → ovládanie."""
        pane = self.active
        if pane.archive is not None or pane.virtual is not None or is_remote(pane.path):
            self.notify(T("Do TV alebo projektora sa dajú poslať len súbory z tohto počítača – skopírujte ich najprv do lokálneho priečinka."),
                        severity="warning", markup=False)
            return
        chosen = [e for e in pane.chosen() if e["name"] != ".."]
        engine = core.cast_engine()
        try:
            paths, notes = core.cast_expand([join(pane.path, e["name"]) for e in chosen], engine)
        except core.UsageError as problem:
            self.notify(core.safe(str(problem)), severity="error", markup=False)
            return
        if not paths:
            self.notify(T("Nie je čo poslať – označte video, hudbu, obrázky alebo prezentáciu (PDF, PPTX, ODP)."), severity="warning", markup=False)
            return
        last = self.settings.get("castDevice") if isinstance(self.settings.get("castDevice"), dict) else {}

        def picked(choice) -> None:
            if not choice:
                return
            device = choice["device"]
            self.settings["castDevice"] = {"id": str(device.get("id", "")), "name": core.safe(str(device.get("name", "")))}
            self.save_settings()
            self.push_screen(CastControlScreen(engine, device, paths, choice["transcode"], notes))
        self.push_screen(CastDevicesScreen(engine, last), picked)

    def action_dir_size(self) -> None:
        pane = self.active
        if pane.archive:
            return
        if pane.selected:
            names = [e["name"] for e in pane.entries if e["name"] in pane.selected and e["dir"]]
        elif pane.current_name() == "..":
            names = [e["name"] for e in pane.entries if e["dir"]]
        else:
            entry = pane.current_entry()
            names = [entry["name"]] if entry and entry["dir"] else []
        if names:
            self.status(T("Počíta sa veľkosť…"))
            self._dir_size(pane, pane.path, names)

    @work(thread=True)
    def _dir_size(self, pane: Pane, base: str, names: list[str]) -> None:
        sizes: dict[str, int] = {}
        error = ""
        if is_remote(base):
            host, inner = split_remote(base)
            paths = [posixpath.join(inner, n) if inner else n for n in names]
            code, output = run_ssh(host, "du -sk -- " + " ".join(remote_arg(p) for p in paths) + " 2>/dev/null; true",
                                   self.ssh_env, timeout=600, want_output=True)
            lines = [line.split("\t", 1)[0] for line in output.split("\n") if "\t" in line]
            for name, value in zip(names, lines):
                if value.isdigit():
                    sizes[name] = int(value) * 1024
            if not sizes and code != 0:
                error = output
        else:
            for name in names:
                total = 0
                stack = [os.path.join(base, name)]
                while stack:
                    folder = stack.pop()
                    try:
                        with os.scandir(folder) as items:
                            for item in items:
                                try:
                                    if item.is_dir(follow_symlinks=False):
                                        stack.append(item.path)
                                    else:
                                        total += item.stat(follow_symlinks=False).st_size
                                except OSError:
                                    pass
                    except OSError:
                        pass
                sizes[name] = total
                self.call_from_thread(self._dir_sizes_found, pane, base, {name: total})
        self.call_from_thread(self._dir_sizes_found, pane, base, sizes, True, error)

    def _dir_sizes_found(self, pane: Pane, base: str, sizes: dict, finished: bool = False, error: str = "") -> None:
        if pane.path != base:
            return
        pane.dir_sizes.update(sizes)
        pane.populate(keep=True)
        if finished:
            self.status(core.safe(error) if error else "")

    def action_checksums(self) -> None:
        pane = self.active
        if self.read_only(pane):
            return
        files = [e for e in pane.chosen() if not e["dir"]]
        if not files:
            self.notify(T("Vyberte súbory (priečinky sa nepočítajú)."), severity="warning", markup=False)
            return
        options = [("sha256", "SHA-256"), ("md5", "MD5"), ("sha1", "SHA-1"), ("sha512", "SHA-512")]
        if not is_remote(pane.path):
            options.append(("crc32", "CRC32"))
        self.push_screen(Choose(T("Kontrolné súčty"), options),
                         lambda key: self._checksums(pane.path, [e["name"] for e in files], key) if key else None)

    @work(thread=True)
    def _checksums(self, base: str, names: list[str], algorithm: str) -> None:
        self.call_from_thread(self.status, T("Počítajú sa kontrolné súčty…"))
        lines = []
        if is_remote(base):
            host, inner = split_remote(base)
            tool = {"sha256": "sha256sum", "md5": "md5sum", "sha1": "sha1sum", "sha512": "sha512sum"}[algorithm]
            command = "cd -- " + remote_arg(inner or ".") + " && " + tool + " -- " + " ".join(shlex.quote(n) for n in names)
            code, output = run_ssh(host, command, self.ssh_env, timeout=3600, want_output=True)
            lines = output.splitlines() if code == 0 else [T("Chyba: %s") % output]
        else:
            for name in names:
                try:
                    lines.append(f"{core.file_digest(os.path.join(base, name), algorithm)}  {name}")
                except OSError as problem:
                    lines.append(f"{T('Chyba: %s') % problem}  {name}")
        self.call_from_thread(self.status, "")
        title = f"{algorithm.upper()} · {display_path(base)}"
        self.call_from_thread(self.push_screen, Viewer(title, "\n".join(lines).encode("utf-8"), False))

    # --- heslá (volá AskpassServer z vlákna cez call_from_thread) ---
    def ask_password(self, request: dict, reply) -> None:
        prompt = core.safe(str(request.get("prompt", "")).strip())
        if request.get("kind") == "hostkey":
            message = Text(prompt)
            self.push_screen(Confirm(T("Neznámy server"), message, T("Dôverovať"), T("Nedôverovať")),
                             lambda yes: reply({"answer": "yes" if yes else "no"}))
            return
        label = prompt
        if request.get("rejected"):
            label = T("Uložené heslo server neprijal.") + "\n" + label
        save = T("Uložiť heslo do peňaženky systému") if request.get("can_save") else None

        def answered(value) -> None:
            if value is None:
                reply(None)
            else:
                reply(value if isinstance(value, dict) else {"answer": value, "save": False})
        self.push_screen(Ask(T("Heslo"), label, "", "OK", password=True, save_label=save), answered)

    def quit_questions(self) -> list[tuple[str, str, str, str]]:
        """Otázky pred ukončením pre všetko, čo práve beží: (kľúč, nadpis, text, tlačidlo)."""
        questions = []
        if self.pdf_cancel is not None:
            questions.append(("pdf", T("Úprava PDF ešte beží"), T("Ak appku ukončíte teraz, úprava sa zruší a nedokončené súbory sa zmažú."), T("Zrušiť a ukončiť")))
        if self.mkv_cancel is not None and not self.mkv_dialog_open:
            questions.append(("mkv", T("Úprava MKV ešte beží"), T("Ak appku ukončíte teraz, úprava sa zruší a čiastočný súbor sa zmaže."), T("Zrušiť a ukončiť")))
        if [t for t in self.shred_tasks if t.active]:
            questions.append(("shred", T("Prepisovanie ešte beží"),
                              T("Ak appku ukončíte teraz, súbor, ktorý sa práve prepisuje, ostane poškodený a ostatné položky sa nezmažú."), T("Zrušiť a ukončiť")))
        active = [j for j in self.jobs if j.active]
        if active:
            questions.append(("jobs", T("Koniec"), T("Prenosy ešte bežia alebo čakajú (%d). Ukončiť a zrušiť ich?") % len(active), T("Ukončiť")))
        return questions

    def action_quit(self) -> None:
        self.quit_ask(set())

    def quit_ask(self, asked: set) -> None:
        """Najprv sa opýta na všetko, čo beží (jedna otázka za druhou); nič sa nezruší, kým každá odpoveď nie je „ukončiť“. Potom sa
        zistí, či medzitým nevzniklo niečo nové, a až nakoniec sa zruší všetko."""
        pending = [q for q in self.quit_questions() if q[0] not in asked]
        if not pending:
            self.quit_now()
            return
        key, title, message, yes = pending[0]
        self.push_screen(Confirm(title, message, yes, danger=True, no=T("Počkať") if key != "jobs" else None),
                         lambda answer: self.quit_ask(asked | {key}) if answer else None)

    def quit_now(self) -> None:
        shreds = [t for t in self.shred_tasks if t.active]
        for task in shreds:
            task.cancelled = True
        for job in [j for j in self.jobs if j.active]:
            self.cancel_job(job)
        self.quit_shreds = shreds
        self.stop_media_jobs()

    def stop_media_jobs(self, hard: bool = False) -> None:
        """Zruší úpravu MKV a PDF a ukončí appku, keď sa upracú (najviac 15 s; potom sa appka ukončí aj tak a Python počká na
        pracovné vlákna, ktoré po zrušení čoskoro skončia). Slučku neblokuje. `hard`: nástroj sa zabije hneď (druhý signál)."""
        first = not self.terminating
        self.terminating = True
        if self.mkv_dialog_open:   # nebeží nič, len otvorené okno: uvoľní sa hneď, nečaká sa
            self.mkv_cancel, self.mkv_dialog_open = None, False
        for cancel in (self.mkv_cancel, self.pdf_cancel):
            if cancel is not None:
                if hard and hasattr(cancel, "kill"):
                    cancel.kill()
                else:
                    cancel.set()
        if not first:
            return   # už sa čaká na upratovanie
        deadline = time.monotonic() + 15

        def poll() -> None:
            idle = self.mkv_cancel is None and self.pdf_cancel is None and all(t.stopped.is_set() for t in getattr(self, "quit_shreds", []))
            if idle or time.monotonic() >= deadline:
                self.finish()
            else:
                self.set_timer(0.1, poll)
        poll()

    def finish(self) -> None:
        for screen in list(self.cast_screens):
            screen.shutdown(wait=True)   # TV sa zastaví a server zavrie, kým rscc končí
        self.save_settings()
        self.askpass.close()
        self.exit()


def run(paths: list[str], module) -> int:
    global core
    core = module
    saved: dict = {}
    try:
        saved = json.loads((core.data_dir() / "rscc-tui.json").read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        pass

    def resolve(value: str | None, fallback: str) -> str:
        if not value:
            return fallback
        try:
            value = core.Favorites.resolve(value)
        except core.UsageError as problem:
            core.fail(str(problem))
            raise SystemExit(core.EXIT_USAGE) from None
        return value if is_remote(value) else os.path.abspath(os.path.expanduser(value))

    def usable(value) -> str | None:
        return value if isinstance(value, str) and (is_remote(value) or os.path.isdir(value)) else None

    left = resolve(paths[0] if paths else None, usable(saved.get("left")) or os.getcwd())
    right = resolve(paths[1] if len(paths) > 1 else None, usable(saved.get("right")) or str(Path.home()))
    app = Commander(left, right)

    def on_signal(_number, _frame) -> None:
        """SIGTERM/SIGHUP (zatvorenie terminálu, kill): úpravy MKV a PDF sa zrušia a upracú (Textual signály sám nerieši), potom
        sa appka ukončí; druhý signál zabije nástroj hneď."""
        loop = getattr(app, "_loop", None)
        if loop is None:
            raise SystemExit(core.EXIT_INTERRUPTED)
        hard = app.terminating
        loop.call_soon_threadsafe(app.stop_media_jobs, hard)
    previous = {}
    for name in ("SIGTERM", "SIGHUP"):
        number = getattr(signal, name, None)
        if number is not None:
            try:
                previous[number] = signal.signal(number, on_signal)
            except (ValueError, OSError):
                pass
    try:
        app.run()
    finally:
        for number, handler in previous.items():
            try:
                signal.signal(number, handler if handler is not None else signal.SIG_DFL)
            except (ValueError, OSError):
                pass
    return core.EXIT_OK
