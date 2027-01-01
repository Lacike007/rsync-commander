#!/usr/bin/env python3
"""rscc – Rsync Commander v termináli (Linux, macOS, Windows).

Príkazy bez rozhrania (copy, move, mirror, verify, compare, ls, sum, fav) potrebujú len Python 3.9+ a jadro
appky (rsynccommander na Linuxe, Rsync Commander.app na macOS, engine\\RsyncCommander.exe vo Windowse).
Prenosy robí to isté jadro ako okno appky (`--headless … --json --control`), obľúbené, porty a kľúče k serverom
a heslá sa berú z tých istých miest ako v okne. Celé použitie: `rscc --help`, `man rscc`, docs/HOWTO.md.

Návratové kódy: 0 hotovo, 1 prenos zlyhal, 2 overenie alebo kontrolné súčty našli rozdiely, 3 zlé použitie,
4 server nedostupný alebo prihlásenie zlyhalo, 130 prerušené (Ctrl+C).
"""
from __future__ import annotations

import binascii
import contextlib
import getpass
import hashlib
import json
import os
import plistlib
import queue
import re
import secrets
import shlex
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unicodedata
import zlib
from pathlib import Path, PureWindowsPath

VERSION = "3.6.1"
ON_WINDOWS = sys.platform == "win32"
ON_MAC = sys.platform == "darwin"
HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import rsc_paths  # noqa: E402  prenosná verzia (portable.txt vedľa programu): dáta v <priečinok appky>/data
# Skompilovaný Python (__pycache__) do cache používateľa, nikdy vedľa rscc: v appke na macOS by porušil jej podpis,
# v /usr/lib sa tam aj tak zapisovať nedá. Pod rootom (sudo -E s HOME používateľa) sa cache nečíta ani nepíše:
# podvrhnutý .pyc v cudzom priečinku by inak bežal ako root.
if hasattr(os, "geteuid") and os.geteuid() == 0:
    sys.dont_write_bytecode = True
elif not os.environ.get("PYTHONPYCACHEPREFIX") and not getattr(sys, "frozen", False):
    sys.pycache_prefix = str(
        rsc_paths.folder("cache") / "pycache" if rsc_paths.portable() else
        (Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local") / "Rsync Commander" / "pycache")
        if ON_WINDOWS else Path.home() / "Library" / "Caches" / "RsyncCommander" / "pycache" if ON_MAC
        else Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "rsync-commander" / "pycache")

EXIT_OK, EXIT_FAILED, EXIT_DIFFERENCES, EXIT_USAGE, EXIT_CONNECTION, EXIT_INTERRUPTED = 0, 1, 2, 3, 4, 130
# Kódy rsyncu, ktoré znamenajú problém so spojením alebo prihlásením: 255 ssh, 12 prerušený prenos dát,
# 5 chyba pri štarte protokolu, 10 chyba soketu, 35 vypršal čas pri spojení.
CONNECTION_STATUSES = {255, 12, 5, 10, 35}
# Nastavenia okna appky (na Linuxe súbor v XDG_CONFIG_HOME). RSCC_SETTINGS_DOMAIN / RSCC_SETTINGS_KEY ich presmerujú
# inam – používajú to testy, aby nesiahli na nastavenia používateľa.
MAC_DOMAIN = os.environ.get("RSCC_SETTINGS_DOMAIN") or "local.rsynccommander"
WIN_SETTINGS_KEY = os.environ.get("RSCC_SETTINGS_KEY") or r"Software\rsync-commander\rsync-commander"


# MARK: - Jazyk -----------------------------------------------------------------------------------

LANGUAGES = ("sk", "en", "fr", "es", "cs", "pl")


def _system_language() -> str:
    if ON_WINDOWS:
        try:
            import ctypes
            primary = ctypes.windll.kernel32.GetUserDefaultUILanguage() & 0x3FF
            return {0x1B: "sk", 0x05: "cs", 0x0C: "fr", 0x0A: "es", 0x15: "pl"}.get(primary, "en")
        except (OSError, AttributeError):
            pass
    if ON_MAC:
        try:
            out = subprocess.run(["defaults", "read", "-g", "AppleLanguages"], capture_output=True, text=True,  # console-ok: console app, subprocesses share its console
                                 timeout=5).stdout
            match = re.search(r'"?([a-z]{2})[-_"\n,]', out)
            if match:
                return match.group(1)
        except (OSError, subprocess.TimeoutExpired):
            pass
    return "en"


def language_code(value: str | None) -> str:
    code = (value or "").lower()[:2]
    return code if code in LANGUAGES else "en"


def choose_language() -> str:
    """RSYNCCOMMANDER_LANG, potom jazyk nastavený v appke, potom prostredie a systém (ako okno appky)."""
    forced = os.environ.get("RSYNCCOMMANDER_LANG")
    if forced:
        return language_code(forced)
    chosen = Settings.value("language")
    if isinstance(chosen, str) and chosen in LANGUAGES:
        return chosen
    for name in ("LC_ALL", "LC_MESSAGES", "LANGUAGE", "LANG"):
        value = os.environ.get(name)
        if value and value not in ("C", "POSIX") and not value.startswith("C."):
            return language_code(value)
    return language_code(_system_language())


EN = {
    "použitie": "usage",
    "Neznámy príkaz „%s“. Zoznam príkazov: rscc --help": "Unknown command “%s”. List of commands: rscc --help",
    "Neznáma voľba „%s“ pri príkaze %s. Pomoc: rscc %s --help": "Unknown option “%s” for %s. Help: rscc %s --help",
    "Voľba %s potrebuje hodnotu.": "Option %s needs a value.",
    "Chýba zdroj alebo cieľ. Pomoc: rscc %s --help": "Source or destination missing. Help: rscc %s --help",
    "Overiť sa dá len jeden zdroj voči jednému cieľu.": "Verify takes exactly one source and one destination.",
    "Zrkadliť sa dá len jeden zdroj.": "Only one source can be mirrored.",
    "%s: --bw potrebuje číslo v MB/s.": "%s: --bw needs a number in MB/s.",
    "Jadro Rsync Commandera sa nenašlo.": "The Rsync Commander engine was not found.",
    "Nainštalujte appku (https://github.com/Lacike007/rsync-commander) alebo nastavte RSYNCCOMMANDER_ENGINE na cestu k jadru.":
        "Install the app (https://github.com/Lacike007/rsync-commander) or set RSYNCCOMMANDER_ENGINE to the engine path.",
    "Obľúbená položka „%s“ neexistuje. Zoznam: rscc fav": "There is no favorite “%s”. List: rscc fav",
    "Názov „%s“ má viac obľúbených položiek: %s": "The name “%s” matches several favorites: %s",
    "Zdroj neexistuje: %s": "The source does not exist: %s",
    "Zrkadliť „%s“ do „%s“?": "Mirror “%s” to “%s”?",
    "Cieľ bude presnou kópiou zdroja: čo v cieli je a v zdroji nie, sa ZMAŽE. Najprv to môžete skúsiť s --dry-run.":
        "The destination will be an exact copy of the source: whatever is in the destination but not in the source is DELETED. You can try it first with --dry-run.",
    "Pokračovať? [a/N] ": "Continue? [y/N] ",
    "Zrkadlenie zmaže súbory v cieli a tu sa nedá opýtať. Ak to tak chcete, pridajte --yes.":
        "Mirroring deletes files in the destination and there is no way to ask here. If that is what you want, add --yes.",
    "Zrušené.": "Cancelled.",
    "Zdroj aj cieľ sú na tom istom serveri (%s).": "The source and the destination are on the same server (%s).",
    "Prerušené – prenos sa ruší…": "Interrupted – cancelling the transfer…",
    "Rozdiely (%d):": "Differences (%d):",
    "… a ďalšie, celý zoznam je v logu": "… and more, the full list is in the log",
    "Log: %s": "Log: %s",
    "Server nemá rsync. Skúste --via-ssh (prenos cez ssh a tar, bez overenia) alebo nainštalujte rsync na server.":
        "The server has no rsync. Try --via-ssh (transfer over ssh and tar, without verification) or install rsync on the server.",
    "Spojenie so serverom alebo prihlásenie zlyhalo. Skontrolujte adresu, sieť a heslo alebo kľúč (heslo sa dá uložiť v appke).":
        "The connection to the server or the login failed. Check the address, the network and the password or key (the password can be saved in the app).",
    "Zdroje sú na rôznych serveroch. Prenášať sa dá z jedného servera na iný, nie z viacerých naraz.":
        "The sources are on different servers. You can transfer from one server to another, not from several at once.",
    "Kontrolujem spojenie servera %s so serverom %s…": "Checking the connection of server %s to server %s…",
    "Server %s sa na server %s neprihlási.": "Server %s cannot log in to server %s.",
    "Cesta nesmie začínať pomlčkou: %s": "A path must not start with a hyphen: %s",
    "Na serveri %s sa vytvorí kľúč ~/.ssh/rsync-commander-… bez hesla a jeho verejná časť sa pridá na server %s do ~/.ssh/authorized_keys. Pozor: kto ovládne server %s alebo získa tento kľúč, dostane sa ním aj k vášmu účtu na serveri %s. Zrušiť sa to dá príkazom: rscc pair forget %s %s":
        "A key ~/.ssh/rsync-commander-… without a passphrase will be created on server %s and its public part added to ~/.ssh/authorized_keys on server %s. Note: anyone who takes over server %s or obtains this key can also reach your account on server %s. You can undo it with: rscc pair forget %s %s",
    "Nastaviť prístup? [a/N] ": "Set up access? [y/N] ",
    "Preniesť cez tento počítač? [a/N] ": "Transfer through this computer? [y/N] ",
    "Nastavujem prístup…": "Setting up access…",
    "Prístup je nastavený.": "Access is set up.",
    "Nastavenie prístupu nevyšlo: %s": "Setting up access failed: %s",
    "Prenos sa dá pustiť aj cez tento počítač (súbory prejdú cez neho): pridajte --via-host.":
        "The transfer can also go through this computer (the files pass through it): add --via-host.",
    "Prístup sa dá nastaviť príkazom: rscc pair setup %s %s": "Access can be set up with: rscc pair setup %s %s",
    "Kontrola spojenia medzi servermi nevrátila výsledok.": "The check of the connection between the servers returned no result.",
    "--via-host je len pre prenos z jedného servera na iný.": "--via-host is only for a transfer from one server to another.",
    "Použitie: rscc pair check|setup|forget SERVER_A[:CESTA] SERVER_B[:CESTA] [--yes]": "Usage: rscc pair check|setup|forget SERVER_A[:PATH] SERVER_B[:PATH] [--yes]",
    "Spojenie je v poriadku: server %s sa na server %s prihlási a prenos pôjde priamo.": "The connection is fine: server %s can log in to server %s and the transfer will go directly.",
    "Prístup sa zrušil (kľúč na serveri %s aj riadok na serveri %s).": "Access removed (the key on server %s and the line on server %s).",
    "Prístup sa zrušil len čiastočne:": "Access was removed only partly:",
    "Nič sa nenašlo": "Nothing found",
    "Pre dvojicu %s → %s sa nenašiel žiadny kľúč ani riadok v authorized_keys, nič sa neodstránilo. Skontrolujte, či sú servery zadané rovnako ako pri nastavení prístupu (A je zdroj, B cieľ).":
        "No key and no line in authorized_keys was found for the pair %s → %s, nothing was removed. Check that the servers are written the same way as when the access was set up (A is the source, B the destination).",
    "Zrušiť prístup servera %s k serveru %s? [a/N] ": "Remove access of server %s to server %s? [y/N] ",
    "Prístup sa nenastavil: treba potvrdenie (--yes alebo odpoveď v termináli).": "Access was not set up: confirmation is needed (--yes or an answer in the terminal).",
    "Prístup sa nezrušil: treba potvrdenie (--yes alebo odpoveď v termináli).": "Access was not removed: confirmation is needed (--yes or an answer in the terminal).",
    "Rovnaké": "Identical",
    "len vľavo": "only left", "len vpravo": "only right", "novší vľavo": "newer left", "novší vpravo": "newer right",
    "líši sa, rovnaký čas": "differs, same time",
    "Priečinky sa zhodujú.": "The folders match.",
    "Rozdielov: %d": "Differences: %d",
    "Obľúbené": "Favorites", "Žiadne obľúbené položky.": "No favorites.",
    "Súbor neexistuje: %s": "File not found: %s",
    "Súbor sa nedá otvoriť: %s": "The file cannot be opened: %s",
    "čiastočný": "partial",
    "Súbor slovníka sa medzitým zmenil na disku.": "The glossary file has changed on disk in the meantime.",
    "Slovník má priveľa riadkov: tabuľka ich zobrazí najviac %d.": "The glossary has too many rows: the table shows at most %d.",
    "Súčty sa dajú počítať len zo súborov na tomto počítači: %s": "Checksums can only be computed for files on this computer: %s",
    "%s: v poriadku": "%s: OK", "%s: LÍŠI SA": "%s: DIFFERS", "%s: chýba": "%s: missing", "nie je obyčajný súbor": "not a regular file",
    "V súbore %s sa nenašiel žiadny súčet.": "No checksum was found in %s.",
    "Zhoduje sa %d z %d.": "%d of %d match.",
    "Nedá sa prečítať %s: %s": "Cannot read %s: %s",
    "Terminálové rozhranie (dva panely) potrebuje knižnicu Textual.": "The terminal interface (two panes) needs the Textual library.",
    "Dvojpanelové rozhranie potrebuje terminál. Príkazy bez rozhrania: rscc --help":
        "The two-pane interface needs a terminal. Commands without the interface: rscc --help",
    "Chyba: %s": "Error: %s",
    "Uložené heslá k serverom pre celý počítač: %s (%s)": "Saved server passwords for the whole computer: %s (%s)",
    "povolené": "allowed",
    "zakázané": "forbidden",
    "Teraz sa nepoužijú: %s": "Not used now: %s",
    "vypnuté v Nastaveniach okna": "turned off in the window's Settings",
    "prihlásenie cez ssh": "logged in over ssh",
    "bez plochy": "no desktop",
    "Použitie: rscc policy saved-passwords on|off": "Usage: rscc policy saved-passwords on|off",
    "Nastavenie pre celý počítač môže zmeniť len správca: sudo rscc policy saved-passwords %s":
        "Only an administrator can change the setting for the whole computer: sudo rscc policy saved-passwords %s",
    "Už uložené heslá ostali v peňaženkách používateľov (nepoužijú sa); zmazať si ich musí každý sám.":
        "Passwords already saved stay in the users' wallets (they are not used); each user has to delete them.",
    "Použitie: rscc fav add CESTA [--name MENO]": "Usage: rscc fav add PATH [--name NAME]",
    "Použitie: rscc fav remove MENO|CESTA": "Usage: rscc fav remove NAME|PATH",
    "Priečinok neexistuje: %s": "The folder does not exist: %s",
    "Obľúbené sa nepodarilo uložiť: %s": "The favorites could not be saved: %s",
    "Pridané: +%s → %s": "Added: +%s → %s",
    "Už je medzi obľúbenými: +%s → %s": "Already a favorite: +%s → %s",
    "Obľúbená položka „%s“ neexistuje alebo názov nie je jednoznačný. Zoznam: rscc fav":
        "The favorite “%s” does not exist or the name is ambiguous. List: rscc fav",
    "Odobraté: %s": "Removed: %s",
    "Heslo sa nepodarilo uložiť (peňaženka je zamknutá alebo nedostupná) – nabudúce sa opýta znova.":
        "The password could not be saved (the wallet is locked or unavailable) – it will be asked again next time.",
    "Použitie: rscc ui [ĽAVÝ [PRAVÝ]]": "Usage: rscc ui [LEFT [RIGHT]]",
    "Dva panely: rscc ui · aby sa spúšťali samotným rscc: rscc ui --default":
        "Two panes: rscc ui · to open them with plain rscc: rscc ui --default",
    "Samotné rscc teraz otvorí dva panely.": "Plain rscc now opens the two panes.",
    "Má samotné rscc odteraz otvárať dva panely (ako mc)? [a/N] ":
        "Should plain rscc open the two panes (like mc) from now on? [y/N] ",
    "Dobre. Dva panely kedykoľvek: rscc ui · zapnúť neskôr: rscc ui --default":
        "OK. Two panes any time: rscc ui · turn it on later: rscc ui --default",
    "Samotné rscc teraz vypíše prehľad príkazov.": "Plain rscc now prints the overview of commands.",
    "Textual je súčasťou balíkov Rsync Commandera; pri vlastnej inštalácii: python3 -m pip install textual":
        "Textual comes with the Rsync Commander packages; for your own setup: python3 -m pip install textual",
    "Heslo pre %s: ": "Password for %s: ",
    "Uložené heslo server neprijal.": "The saved password was not accepted by the server.",
    "Uložiť heslo do peňaženky systému? [a/N] ": "Save the password in the system wallet? [y/N] ",
    "Dôverovať tomuto serveru? [a/N] ": "Trust this server? [y/N] ",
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
    "Použitie: rscc rm CESTA… [--permanent | --overwrite] [-y]": "Usage: rscc rm PATH… [--permanent | --overwrite] [-y]",
    "rm: --permanent a --overwrite naraz nejde.": "rm: --permanent and --overwrite cannot be combined.",
    "rm: len súbory na tomto počítači (%s je na serveri).": "rm: only files on this computer (%s is on a server).",
    "rm: „%s“ sa mazať nebude.": "rm: “%s” will not be deleted.",
    "%s: neexistuje": "%s: does not exist",
    "rm: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes.": "rm: cannot ask here. If you want this anyway, add --yes.",
    "Zmazať natrvalo (nedá sa vrátiť):": "Delete permanently (cannot be undone):",
    "Presunúť do Koša:": "Move to Trash:",
    "Prepísať a zmazať:": "Overwrite and delete:",
    "Zlý výsledok – nič sa nezmazalo.": "Wrong result – nothing was deleted.",
    "Prepisujem: %s / %s": "Overwriting: %s / %s",
    "Kôš: chýba jadro appky – použite --permanent": "Trash: the app core is missing – use --permanent",
    "do Koša sa nedá presunúť": "cannot be moved to the Trash",
    "Kôš: chýba príkaz gio – použite --permanent": "Trash: the gio command is missing – use --permanent",
    "priečinok sa medzitým zmenil – vynechané": "the folder changed in the meantime – skipped",
    "na tomto disku Kôš nie je – použite --permanent": "there is no Trash on this disk – use --permanent",
    "prepisovanie skončilo chybou": "overwriting ended with an error",
    "%s: súbor v cloude alebo zvláštny súbor Windows – vynechaný": "%s: cloud-only or special Windows file – skipped",
    "%s: celý disk, domovský priečinok ani systémový priečinok sa takto nemaže": "%s: a whole disk, the home folder or a system folder is not deleted this way",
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
    "Čakám na povolenie Windowsu – v jeho okne kliknite Áno („Windows PowerShell“ je krok Rsync Commandera).": "Waiting for Windows permission – click Yes in its window (“Windows PowerShell” is a step of Rsync Commander).",
    "Povolenie správcu sa neudelilo. Nič sa nezmazalo.": "Administrator permission was not granted. Nothing was erased.",
    "Na tomto Macu to treba spustiť z okna aplikácie (Nástroje → Vymazať celý USB kľúč alebo kartu…), kde sa dá zadať heslo správcu.": "On this Mac run it from the app window (Tools → Erase a Whole USB Stick or Card…), where the administrator password can be entered.",
    "Celý kľúč sa na macOS maže v okne aplikácie (Nástroje → Vymazať celý USB kľúč alebo kartu…).": "On macOS a whole stick is erased in the app window (Tools → Erase a Whole USB Stick or Card…).",
    "Zariadenie sa medzitým zmenilo alebo zmizlo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo.": "The device has changed or disappeared in the meantime (another stick, serial number or size). Nothing was erased.",
    "Hotovo": "Done",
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
    "Zavrieť": "Close",
    "Zrušiť": "Cancel",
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
    "Ctrl+C: premenovanie sa nechalo dokončiť, aby zväzok nezostal odpojený.": "Ctrl+C: the rename was left to finish so that the volume is not left unmounted.",
    "Premenovať USB kľúč, kartu alebo externý disk": "Rename USB Stick, Card or External Disk",
    "Mení sa len meno. Súbory ostanú nedotknuté.": "Only the name changes. Your files stay untouched.",
    "Zväzok:": "Volume:",
    "Meno:": "Name:",
    "Premenovať": "Rename",
    "Hľadám USB kľúče, karty a externé disky…": "Looking for USB sticks, cards and external disks…",
    "Premenovávam…": "Renaming…",
    "Premenovať USB kľúč, kartu alebo externý disk…": "Rename USB Stick, Card or External Disk…",
    "Hľadám televízory a projektory v sieti…": "Looking for TVs and projectors on the network…",
    "Medzerník pauza · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- hlasitosť · m stlmiť · n/p ďalšie/predošlé · g skok na čas · s alebo q koniec":
        "Space pause · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- volume · m mute · n/p next/previous · g jump to a time · s or q stop",
    "Na ktoré? (číslo): ": "Which one? (number): ",
    "Nenašiel som zariadenie (je zapnuté a v tej istej sieti? Firewall? VPN?).":
        "I did not find the device (is it on and on the same network? Firewall? VPN?).",
    "Nenašiel som žiadne zariadenie (je zapnuté a v tej istej sieti? Firewall? VPN?).":
        "I did not find any device (is it on and on the same network? Firewall? VPN?).",
    "Neplatná cesta k nástroju %s.": "Invalid path to the tool %s.",
    "Neplatná hodnota: %s": "Invalid value: %s",
    "Neplatný JSON.": "Invalid JSON.",
    "Neznáme zariadenie (najprv discover).": "Unknown device (run discover first).",
    "Neznámy príkaz: %s": "Unknown command: %s",
    "Nič sa neposiela.": "Nothing is being sent.",
    "Nájdených je viac zariadení – vyberte jedno cez --to NÁZOV alebo IP (zoznam: rscc cast --list).":
        "Several devices were found – choose one with --to NAME or IP (list: rscc cast --list).",
    "Použitie: rscc cast --list": "Usage: rscc cast --list",
    "Použitie: rscc cast [--to NÁZOV|IP] [--transcode] SÚBOR…": "Usage: rscc cast [--to NAME|IP] [--transcode] FILE…",
    "Použitie: rscc cast-serve": "Usage: rscc cast-serve",
    "Použitie: rscc translate-serve": "Usage: rscc translate-serve",
    "Cesta musí byť absolútna a ukazovať na bežný súbor.": "The path must be absolute and point to a regular file.",
    "Preklad už beží.": "A translation is already running.",
    "Požiadavka nemá príkaz.": "The request has no command.",
    "Preskočené (nepodporovaný druh): %s": "Skipped (unsupported kind): %s",
    "Priečinok sa nedá prečítať: %s": "The folder cannot be read: %s",
    "Príkaz zlyhal: %s": "The command failed: %s",
    "Riadok je príliš dlhý.": "The line is too long.",
    "Skok na čas (mm:ss alebo h:mm:ss, Enter): ": "Jump to time (mm:ss or h:mm:ss, Enter): ",
    "Zoznam súborov je neplatný.": "The file list is invalid.",
    "Heslo sa nikdy nezadáva ako argument príkazu (bolo by vidno v zozname procesov a v histórii shellu). Napíšte ho na výzvu, alebo ho pošlite na stdin s --password-stdin.": "A password is never given as a command argument (it would be visible in the process list and in the shell history). Type it at the prompt, or send it on stdin with --password-stdin.",
    "Heslo sa tu nedá opýtať (vstup nie je terminál). Pošlite ho na stdin s --password-stdin.": "The password cannot be asked for here (the input is not a terminal). Send it on stdin with --password-stdin.",
    "Heslo: ": "Password: ",
    "Heslo znova: ": "Password again: ",
    "Heslá sa nezhodujú.": "The passwords do not match.",
    "--password-stdin: na vstupe nie je heslo.": "--password-stdin: there is no password on the input.",
    "%s: len súbory na tomto počítači (%s je na serveri).": "%s: only files on this computer (%s is on a server).",
    "Použitie: rscc pdf info|split|pages|rotate|compress|lock|unlock SÚBOR… (pomoc: rscc pdf --help)": "Usage: rscc pdf info|split|pages|rotate|compress|lock|unlock FILE… (help: rscc pdf --help)",
    "Použitie: rscc pdf %s SÚBOR… (pomoc: rscc pdf --help)": "Usage: rscc pdf %s FILE… (help: rscc pdf --help)",
    "pdf pages: chýba --pages (napríklad --pages 1-3,7).": "pdf pages: --pages is missing (for example --pages 1-3,7).",
    "pdf rotate: chýba --angle 90, 180 alebo 270.": "pdf rotate: --angle 90, 180 or 270 is missing.",
    "pdf compress: --quality môže byť small, medium alebo print.": "pdf compress: --quality can be small, medium or print.",
    "pdf split: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes.": "pdf split: cannot ask here. If you want it that way, add --yes.",
    "zamknuté heslom": "locked with a password",
    "strán: %d": "pages: %d",
    "zlyhalo": "failed",
    "Nainštalujete ho príkazom: %s": "You can install it with: %s",
    "Použitie: rscc mkv info|keep|subs SÚBOR… (pomoc: rscc mkv --help)": "Usage: rscc mkv info|keep|subs FILE… (help: rscc mkv --help)",
    "Použitie: rscc mkv %s SÚBOR… (pomoc: rscc mkv --help)": "Usage: rscc mkv %s FILE… (help: rscc mkv --help)",
    "mkv keep: --tracks sa nedá spojiť s --audio ani --subs.": "mkv keep: --tracks cannot be combined with --audio or --subs.",
    "mkv keep: povedzte, čo ponechať (--audio, --subs alebo --tracks).": "mkv keep: say what to keep (--audio, --subs or --tracks).",
    "mkv subs: --tracks sa nedá spojiť s --lang.": "mkv subs: --tracks cannot be combined with --lang.",
    "Stopa „%s“ v súbore nie je (zoznam: rscc mkv info).": "There is no track “%s” in the file (list: rscc mkv info).",
    "V súbore nie je stopa s jazykom „%s“ (zoznam: rscc mkv info).": "There is no track in the language “%s” in the file (list: rscc mkv info).",
    "--default: predvolená stopa musí byť medzi ponechanými.": "--default: the default track must be among the kept ones.",
    "„%s“: všetky stopy sa ponechávajú, nie je čo odstrániť.": "“%s”: all tracks are kept, there is nothing to remove.",
    "„%s“: nie sú v ňom žiadne titulky na uloženie.": "“%s”: it has no subtitles to save.",
    "mkv subs: stopa %s nie je titulková.": "mkv subs: track %s is not a subtitle track.",
    "vlastná cesta: %s": "own path: %s",
    "vlastná cesta neplatí: %s": "own path is not valid: %s",
    "cesta musí byť úplná (absolútna)": "the path must be complete (absolute)",
    "súbor neexistuje": "the file does not exist",
    "nie je to obyčajný súbor (priečinok ani balík .app sa nedá použiť; vyberte program vo vnútri)": "it is not a regular file (a folder or an .app bundle cannot be used; choose the program inside it)",
    "súbor nie je spustiteľný": "the file is not executable",
    "názov súboru nezodpovedá programu": "the file name does not match the program",
    "súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)": "the file or its folder is not trusted (it must belong to you or an administrator and must not be writable by others)",
    "program na sieťovom disku sa nepoužije": "a program on a network drive is not used",
    "neznámy nástroj": "unknown tool",
    "Použitie: rscc tools path [NÁSTROJ CESTA | NÁSTROJ --reset]": "Usage: rscc tools path [TOOL PATH | TOOL --reset]",
    "Žiadna vlastná cesta nie je nastavená. Dostupné nástroje: %s": "No own path is set. Available tools: %s",
    "Neznámy nástroj „%s“. Dostupné: %s": "Unknown tool “%s”. Available: %s",
    "Cesta sa nepoužije: %s": "The path is not used: %s",
    "Nastavenie sa nepodarilo uložiť: %s": "The setting could not be saved: %s",
    "Vrátené predvolené hľadanie: %s": "Default search restored: %s",
    "Uložené: %s → %s": "Saved: %s → %s",
    "Priečinok %s je zapisovateľný pre skupinu alebo ostatných.": "Folder %s is writable by its group or by others.",
    "Súbor %s je zapisovateľný pre skupinu alebo ostatných.": "File %s is writable by its group or by others.",
    "%s nepatrí vám ani rootovi.": "%s does not belong to you or to root.",
    "cesta obsahuje nepovolené znaky": "the path contains characters that are not allowed",
    "cesta je príliš dlhá": "the path is too long",
    "program musí mať príponu .exe": "the program must have the .exe extension",
    "program musí ležať na pevnom disku tohto počítača (program na vymeniteľnom alebo sieťovom disku by sa dal podmeniť)": "the program must be on a fixed disk of this computer (a program on a removable or network disk could be swapped)",
    "Disk bez vlastníkov súborov alebo sieťový disk: program na ňom by sa dal podmeniť. Skopírujte si ho na miestny disk.": "A disk without file owners or a network disk: the program on it could be swapped. Copy it to a local disk.",
    "Do tohto priečinka môžu zapisovať aj iní používatelia tohto počítača a mohli by program vymeniť. Použiť ho aj tak?": "Other users of this computer can also write to this folder and could replace the program. Use it anyway?",
    "Potvrdíte to voľbou --accept-shared.": "Confirm it with --accept-shared.",
    "priečinok je zapisovateľný aj pre iných": "the folder is writable by others too",
    "cesta teraz vedie cez odkaz – vyberte ju znova": "the path now goes through a link – choose it again",
    "uložená skutočná cesta: %s": "the real path was saved: %s",
}

LANG_CODE = "en"


class _Reordered(str):
    """Preložený text s pozičnými zástupnými znakmi (%2$@ pred %1$@): `text % (a, b)` dosadí argumenty v poradí prekladu."""
    order: tuple = ()

    def __mod__(self, args):
        if isinstance(args, tuple) and len(args) > 0 and max(self.order, default=-1) < len(args):
            args = tuple(args[i] for i in self.order)
        return str.__mod__(self, args)


def _positional_template(template: str, specifiers: list):
    """Preklad s %n$@ → text pre %-formátovanie s poradím argumentov; None, keď je šablóna zmiešaná (%@ aj %n$@) alebo
    ukazuje na neexistujúci argument (vtedy sa použije zdrojový text)."""
    parts = re.split(r"(%\d+\$@)", template)
    order, out = [], []
    for part in parts:
        match = re.fullmatch(r"%(\d+)\$@", part)
        if match:
            index = int(match.group(1)) - 1
            if not 0 <= index < len(specifiers):
                return None
            order.append(index)
            out.append(specifiers[index])
        else:
            if "%@" in part:
                return None
            out.append(part.replace("%", "%%"))
    result = _Reordered("".join(out))
    result.order = tuple(order)
    return result


QUOTE_MARKS = {"en": "“”", "fr": "«»", "es": "«»", "pl": "„”"}


def quoted(text: str) -> str:
    """Text v úvodzovkách podľa jazyka (ako quoted() v okne; francúzske s pevnou medzerou)."""
    left, right = QUOTE_MARKS.get(LANG_CODE, "„“")
    space = "\u00a0" if LANG_CODE == "fr" else ""
    return f"{left}{space}{text}{space}{right}"


def T(text: str) -> str:
    if LANG_CODE == "sk":
        return text
    if LANG_CODE != "en":
        # Preklady fr/es/cs/pl zdieľa l10n.json s oknom appky: kľúče majú %@ namiesto %s/%d (ako T() v okne).
        template = _OTHER.get(re.sub(r"%[sd]", "%@", text))
        if template:
            specifiers = re.findall(r"%[sd]", text)
            if re.search(r"%\d+\$@", template):
                fixed = _positional_template(template, specifiers)
                if fixed is not None:
                    return fixed
            elif not specifiers:
                return template
            else:
                # Text sa ďalej formátuje cez %: iné % v preklade sa zdvoja, zástupné znaky sa vrátia v pôvodnom poradí.
                chosen = iter(specifiers)
                return re.sub(r"%@", lambda _m: next(chosen, "%s"), template.replace("%", "%%").replace("%%@", "%@"))
    return EN.get(text, text)


_OTHER: dict = {}


def load_translations() -> None:
    """Preklady fr/es/cs/pl zo spoločného súboru l10n.json (ten istý ako pre okno), ak leží vedľa."""
    global _OTHER
    for folder in (HERE, HERE / "linux"):
        path = folder / "l10n.json"
        if path.is_file():
            try:
                _OTHER = json.loads(path.read_text(encoding="utf-8")).get(LANG_CODE, {})
            except (OSError, ValueError):
                _OTHER = {}
            return


def yes(answer: str) -> bool:
    return answer.strip().lower() in ("a", "ano", "áno", "y", "yes", "o", "oui", "s", "si", "sí", "t", "tak")


# MARK: - Nastavenia appky (len čítanie) -----------------------------------------------------------

def data_dir(portable_too: bool = True) -> Path:
    """Dáta appky; prenosná verzia <priečinok appky>/data/config (rovnako ako okno). portable_too=False: bežné miesto
    v profile aj v prenosnej verzii (rscc mcp chráni obe)."""
    portable = rsc_paths.folder("config") if portable_too else None
    if portable:
        return portable
    if ON_WINDOWS:
        return Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local") / "Rsync Commander"
    if ON_MAC:
        return Path.home() / "Library" / "Application Support" / "RsyncCommander"
    return Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share") / "rsync-commander"


def _private_folder(path: str) -> bool:
    """Priečinok (nie odkaz) len pre tohto používateľa: vlastník som ja a nikto iný doň nesmie (ako okno)."""
    try:
        info = os.lstat(path)
    except OSError:
        return False
    return stat.S_ISDIR(info.st_mode) and info.st_uid == os.getuid() and not info.st_mode & 0o077


def runtime_dir() -> Path:
    """Priečinok len pre tohto používateľa: XDG_RUNTIME_DIR, inak vlastný priečinok s právami 0700 (nie spoločné /tmp,
    kde by iný používateľ mohol vopred vytvoriť súbor s rovnakým menom alebo odkaz)."""
    if ON_WINDOWS and rsc_paths.portable():
        return Path(tempfile.gettempdir())    # ako okno: prenosná verzia nič nenecháva v %LOCALAPPDATA%
    given = os.environ.get("XDG_RUNTIME_DIR", "")
    if not ON_WINDOWS and os.path.isabs(given) and _private_folder(given):
        return Path(given)
    # Nie na kľúči prenosnej verzie: na FAT/exFAT nejdú práva 0700 ani spustenie (askpass).
    folder = data_dir(False) / "run"
    try:
        folder.mkdir(parents=True, exist_ok=True)
        if not ON_WINDOWS:
            folder.chmod(0o700)
    except OSError:
        pass
    return folder


def touch_private(path: Path) -> None:
    """Prázdna značka bez nasledovania odkazu (O_NOFOLLOW), len pre vlastníka."""
    flags = os.O_WRONLY | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0)
    try:
        os.close(os.open(path, flags, 0o600))   # odkaz na mieste značky = chyba (O_NOFOLLOW), nič sa nevytvorí inde
        os.utime(path)
    except OSError:
        pass


def user_tag() -> str:
    return str(os.getuid()) if hasattr(os, "getuid") else re.sub(r"[^A-Za-z0-9]", "_", os.environ.get("USERNAME", "user"))


def qt_ini_path(portable_too: bool = True) -> Path:
    portable = rsc_paths.folder("config") if portable_too else None   # prenosná verzia: súbor INI okna (app_settings)
    if portable:
        return portable / "rsync-commander.ini"
    return Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "rsync-commander" / "rsync-commander.conf"


def qt_ini_quote(value: str) -> str:
    """Hodnota pre súbor QSettings: v úvodzovkách, \\ a \" (Qt 6 číta UTF-8; nový riadok ako \\n)."""
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "\\r") + '"'


def write_qt_ini_value(path: Path, key: str, value: str) -> None:
    """Prepíše jeden kľúč v sekcii [General]; zvyšok súboru ostane na bajt rovnaký. Zapisuje sa cez dočasný
    súbor a premenovanie (okno, ktoré práve číta, nikdy neuvidí polovičný súbor)."""
    path = Path(os.path.realpath(path))   # odkaz na súbor INI sa zapíše „cez“ do cieľa, odkaz sa nenahradí
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except FileNotFoundError:
        lines = []
    entry = f"{key}={qt_ini_quote(value)}"
    section, general_end, replaced = "", None, False
    for index, line in enumerate(lines):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if section == "General" and general_end is None:
                general_end = index
            section = stripped[1:-1]
            continue
        if section == "General" and line.split("=", 1)[0].strip() == key and not replaced:
            lines[index] = entry
            replaced = True
    if not replaced:
        if "[General]" in (l.strip() for l in lines):
            if general_end is None:
                general_end = len(lines)
            while general_end > 0 and not lines[general_end - 1].strip():
                general_end -= 1
            lines.insert(general_end, entry)
        else:
            lines = ["[General]", entry, ""] + lines
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        mode = path.stat().st_mode & 0o777
    except OSError:
        mode = 0o600
    temporary = path.with_name(path.name + f".rscc-{os.getpid()}")
    # Dočasný súbor vzniká hneď s právami 0600 (a nikdy cez cudzí odkaz: O_EXCL); pôvodné práva súboru sa nastavia až pred premenovaním.
    descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o600)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            handle.write("\n".join(lines).rstrip("\n") + "\n")
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(temporary)
        raise


def qt_ini_unescape(raw: str) -> str:
    """Hodnota z INI súboru QSettings (Linux): úvodzovky, \\\\, \\", \\n, \\t, \\xHHHH; ako QSettings v Qt 6."""
    raw = raw.strip()
    out: list[str] = []
    quoted = False
    i = 0
    while i < len(raw):
        c = raw[i]
        if c == '"':
            quoted = not quoted
            i += 1
            continue
        if c == "\\" and i + 1 < len(raw):
            n = raw[i + 1]
            if n == "x":
                j = i + 2
                while j < len(raw) and j - (i + 2) < 4 and raw[j] in "0123456789abcdefABCDEF":
                    j += 1
                if j > i + 2:
                    out.append(chr(int(raw[i + 2:j], 16)))
                    i = j
                    continue
            mapping = {"a": "\a", "b": "\b", "f": "\f", "n": "\n", "r": "\r", "t": "\t", "v": "\v",
                       "\\": "\\", '"': '"', "'": "'", "?": "?", ";": ";", ",": ",", "=": "="}
            if n in mapping:
                out.append(mapping[n])
                i += 2
                continue
            if n == "\n":
                i += 2
                continue
            if n in "01234567":
                j = i + 1
                while j < len(raw) and j - (i + 1) < 3 and raw[j] in "01234567":
                    j += 1
                out.append(chr(int(raw[i + 1:j], 8)))
                i = j
                continue
            out.append(n)
            i += 2
            continue
        if not quoted and c == ";":
            break
        out.append(c)
        i += 1
    text = "".join(out)
    if text.startswith("@@"):
        return text[1:]
    return text


class Settings:
    """Nastavenia okna appky: na Linuxe ~/.config/rsync-commander/rsync-commander.conf (QSettings), vo Windowse
    register HKCU\\Software\\rsync-commander\\rsync-commander, na macOS doména local.rsynccommander."""
    _cache: dict | None = None
    _loaded: float = 0.0   # kedy sa nastavenia načítali (0 = nastavené ručne, napr. v testoch)

    _lock = threading.Lock()

    @staticmethod
    def _read() -> tuple[dict, bool]:
        """Prečíta nastavenia zo zdroja: (hodnoty, podarilo sa). Chýbajúci zdroj (žiadny súbor/doména/kľúč) je úspešné prázdne čítanie;
        neočakávaná chyba je neúspech (pri opakovanom čítaní sa vtedy ponechajú staré hodnoty)."""
        values: dict = {}
        if ON_MAC:
            try:
                done = subprocess.run(["defaults", "export", MAC_DOMAIN, "-"], capture_output=True, timeout=10)  # console-ok: not on Windows
                if done.returncode == 0:
                    values = plistlib.loads(done.stdout)
            except (OSError, subprocess.TimeoutExpired, plistlib.InvalidFileException, ValueError):
                return {}, False
        elif ON_WINDOWS and not rsc_paths.portable():   # prenosná verzia: súbor INI ako na Linuxe
            try:
                import winreg
                with winreg.OpenKey(winreg.HKEY_CURRENT_USER, WIN_SETTINGS_KEY) as key:
                    index = 0
                    while True:
                        try:
                            name, value, _kind = winreg.EnumValue(key, index)
                        except OSError:
                            break
                        values[name] = value
                        index += 1
            except FileNotFoundError:
                values = {}
            except OSError:
                return {}, False
        else:
            path = qt_ini_path()
            try:
                section = ""
                for line in path.read_text(encoding="utf-8").splitlines():
                    stripped = line.strip()
                    if stripped.startswith("[") and stripped.endswith("]"):
                        section = stripped[1:-1]
                        continue
                    if "=" not in line or stripped.startswith(";"):
                        continue
                    key, _, raw = line.partition("=")
                    key = key.strip()
                    if section and section != "General":
                        key = f"{section}/{key}"
                    values[key] = qt_ini_unescape(raw)
            except FileNotFoundError:
                values = {}
            except (OSError, ValueError):
                return {}, False
        return values, True

    @staticmethod
    def _load() -> dict:
        cache = Settings._cache   # jedno čítanie referencie: čitatelia pracujú s lokálnou referenciou, nikdy s hodnotou, ktorú niekto práve nuluje
        if cache is not None:
            return cache
        with Settings._lock:
            cache = Settings._cache
            if cache is None:
                cache, _ok = Settings._read()   # prvé čítanie: pri chybe prázdne (ako doteraz)
                Settings._loaded = time.monotonic()
                Settings._cache = cache
            return cache

    @staticmethod
    def _refresh() -> None:
        """Opakované čítanie: nový slovník sa postaví bokom a vymení naraz; pri neúspechu ostanú staré hodnoty (nič sa nevymaže)."""
        with Settings._lock:
            if time.monotonic() - Settings._loaded <= 5:
                return   # medzitým ho obnovilo iné vlákno
            values, ok = Settings._read()
            if ok:
                Settings._cache = values
            Settings._loaded = time.monotonic()

    @staticmethod
    def value(key: str):
        # Dlho bežiace procesy (mcp, *-serve, ui) majú nastavenia z čias štartu; cestu zmenenú v okne appky uvidia najneskôr o 5 s
        # (jedno čítanie najviac raz za 5 s a len keď sa program naozaj hľadá).
        if key == "toolPaths" and Settings._loaded and Settings._cache is not None and time.monotonic() - Settings._loaded > 5:
            Settings._refresh()
        return Settings._load().get(key)

    @staticmethod
    def write_text(key: str, value: str) -> None:
        """Zapíše jeden textový kľúč tam, odkiaľ ho číta okno appky (macOS: nastavenia appky, Linux: súbor QSettings, Windows: register).
        Voláva sa len z príkazov používateľa v termináli (rscc tools path), nikdy z MCP ani zo súboru."""
        if ON_MAC:
            subprocess.run(["defaults", "write", MAC_DOMAIN, key, "-string", value], check=True, capture_output=True, timeout=10)  # console-ok: not on Windows
        elif ON_WINDOWS and not rsc_paths.portable():
            import winreg
            with winreg.CreateKey(winreg.HKEY_CURRENT_USER, WIN_SETTINGS_KEY) as handle:
                winreg.SetValueEx(handle, key, 0, winreg.REG_SZ, value)
        else:
            write_qt_ini_value(qt_ini_path(), key, value)
        with Settings._lock:
            Settings._cache = None

    @staticmethod
    def json_value(key: str, default):
        raw = Settings.value(key)
        if isinstance(raw, str):
            try:
                parsed = json.loads(raw)
            except ValueError:
                return default
            return parsed if isinstance(parsed, type(default)) else default
        return raw if isinstance(raw, type(default)) else default


rsc_paths.set_settings_reader(Settings.value)   # vlastné cesty k pomocným programom (rsc_paths.custom_tool)


def is_cloud_address(path) -> bool:
    """„cloud://MENO/cesta“ je adresa cloudového úložiska (rscc cloud, panel okna), nie server ani miestna cesta."""
    return isinstance(path, str) and path[:8].lower() == "cloud://"


def is_remote(path: str) -> bool:
    """„server:/cesta“ alebo „user@server:cesta“; „C:\\…“ vo Windowse a cesty s lomkou pred dvojbodkou nie sú server.
    „cloud://…“ nie je server (inak by sa „cloud“ pokladal za meno servera pre ssh)."""
    if is_cloud_address(path):
        return False
    if ON_WINDOWS and re.match(r"^[A-Za-z]:([\\/]|$)", path):
        return False
    colon = path.find(":")
    if colon <= 0:
        return False
    head = path[:colon]
    return "/" not in head and "\\" not in head


def remote_host(path: str) -> str:
    return path[:path.find(":")]


class Favorites:
    """Obľúbené: ten istý zoznam ako v okne appky (rscc ho číta aj mení – rscc fav add/remove, F9 v paneloch).
    Na serveri bez okna sa uloží na to isté miesto, kde by ho hľadalo okno, keď ho niekto doinštaluje."""

    @staticmethod
    def defaults() -> list[dict]:
        """Čo okno ukazuje, kým zoznam nikto nezmenil: domov, Plocha, Dokumenty, Stiahnuté (ak existujú)."""
        home = Path.home()
        places = [home / "Desktop", home / "Documents", home / "Downloads"]
        if not ON_MAC and not ON_WINDOWS:
            # Priečinky podľa nastavenia systému (v slovenskom prostredí napr. ~/Plocha).
            try:
                dirs = (Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config") / "user-dirs.dirs").read_text(encoding="utf-8")
                found = dict(re.findall(r'^XDG_(DESKTOP|DOCUMENTS|DOWNLOAD)_DIR="([^"]*)"', dirs, re.M))
                places = [Path(found[k].replace("$HOME", str(home))) if k in found else default
                          for k, default in zip(("DESKTOP", "DOCUMENTS", "DOWNLOAD"), places)]
            except OSError:
                pass
        result = [str(home)] + [str(p) for p in places if p.is_dir() and p != home]
        return [{"path": p, "name": ""} for index, p in enumerate(result) if p not in result[:index]]

    @staticmethod
    def raw() -> list[dict] | None:
        """Uložený zoznam so všetkými poľami okna (farba, ikona …); None = zoznam ešte nikto nezmenil."""
        if ON_MAC:
            paths = Settings.value("favorites")
            if not isinstance(paths, list):
                return None
            names = Settings.value("favoriteNames") or {}
            return [{"path": p, "name": names.get(p, "") if isinstance(names, dict) else ""}
                    for p in paths if isinstance(p, str)]
        if Settings.value("favorites") is None:
            return None
        items = Settings.json_value("favorites", [])
        # Prenosná verzia: <portable>/… = disk, na ktorom appka práve leží (rsc_paths.expand).
        return [dict(i, path=rsc_paths.expand(i["path"])) for i in items if isinstance(i, dict) and isinstance(i.get("path"), str)]

    @staticmethod
    def load() -> list[dict]:
        """[{path, name}] v poradí ako v appke."""
        items = Favorites.raw()
        if items is None:
            items = Favorites.defaults()
        return [{"path": i["path"], "name": i.get("name") if isinstance(i.get("name"), str) else ""} for i in items]

    @staticmethod
    def save(items: list[dict]) -> None:
        """Zapíše zoznam tam, odkiaľ ho číta okno appky (macOS: nastavenia appky, Linux: súbor QSettings,
        Windows: register). Ostatné nastavenia ostanú nedotknuté."""
        if ON_MAC:
            paths = [i["path"] for i in items]
            names = {i["path"]: i["name"] for i in items if i.get("name")}
            for key, value in (("favorites", paths), ("favoriteNames", names)):
                xml = plistlib.dumps(value, fmt=plistlib.FMT_XML).decode("utf-8")
                subprocess.run(["defaults", "write", MAC_DOMAIN, key, xml], check=True, capture_output=True, timeout=10)  # console-ok: not on Windows
        elif ON_WINDOWS and not rsc_paths.portable():
            import winreg
            with winreg.CreateKey(winreg.HKEY_CURRENT_USER, WIN_SETTINGS_KEY) as key:
                winreg.SetValueEx(key, "favorites", 0, winreg.REG_SZ, json.dumps(items))
        else:
            # Prenosná verzia: cesty na jej disku s <portable>/… (rsc_paths.contract), mimo nej sa nemenia.
            stored = [dict(i, path=rsc_paths.contract(i["path"])) for i in items]
            # ASCII ako v okne: meno mimo UTF-8 je v JSON ako \udcxx a dá sa zapísať aj prečítať.
            write_qt_ini_value(qt_ini_path(), "favorites", json.dumps(stored))
        Settings._cache = None

    @staticmethod
    def add(path: str, name: str = "") -> bool:
        items = Favorites.raw()
        items = [dict(i) for i in (items if items is not None else Favorites.defaults())]
        if any(i["path"] == path for i in items):
            return False
        items.append({"path": path, "name": name})
        Favorites.save(items)
        return True

    @staticmethod
    def remove(argument: str) -> str | None:
        """Odoberie podľa mena (ako +meno) alebo presnej cesty; vráti odobranú cestu."""
        items = Favorites.raw()
        items = [dict(i) for i in (items if items is not None else Favorites.defaults())]
        wanted = argument.lstrip("+")
        match = [i for i in items if i["path"] == argument] or \
                [i for i in items if wanted.lower() in {Favorites.title(i).lower(), (i.get("name") or "").lower()} - {""}]
        if len(match) != 1:
            return None
        items = [i for i in items if i is not match[0]]
        Favorites.save(items)
        return match[0]["path"]

    @staticmethod
    def title(item: dict) -> str:
        if item["name"]:
            return item["name"]
        path = item["path"].rstrip("/\\")
        if is_remote(path):
            # Server bez vlastného názvu: meno posledného priečinka, pri koreni meno servera.
            inner = path[path.find(":") + 1:].rstrip("/")
            return os.path.basename(inner) or remote_host(path).split("@")[-1]
        return os.path.basename(path) or path

    @staticmethod
    def resolve(argument: str) -> str:
        """„+meno“ alebo „+meno/podpriečinok“ → cesta obľúbenej položky. Meno sa porovnáva bez ohľadu na veľkosť
        písmen; najprv vlastný názov, potom názov priečinka. Iné argumenty sa vracajú bez zmeny."""
        if not argument.startswith("+") or len(argument) < 2:
            return argument
        body = argument[1:]
        items = Favorites.load()
        # Najdlhšia zhoda mena: názov môže obsahovať aj lomku.
        best: tuple[int, list[dict], str] | None = None
        for item in items:
            for name in {Favorites.title(item), item["name"]} - {""}:
                low = name.lower()
                if body.lower() == low or body.lower().startswith(low + "/"):
                    rest = body[len(name):].lstrip("/")
                    if best is None or len(name) > best[0]:
                        best = (len(name), [item], rest)
                    elif len(name) == best[0] and item not in best[1]:
                        best[1].append(item)
        if best is None:
            raise UsageError(T("Obľúbená položka „%s“ neexistuje. Zoznam: rscc fav") % body.split("/")[0])
        if len(best[1]) > 1:
            raise UsageError(T("Názov „%s“ má viac obľúbených položiek: %s")
                             % (body.split("/")[0], ", ".join(i["path"] for i in best[1])))
        base = best[1][0]["path"]
        if not best[2]:
            return base
        separator = "" if base.endswith(("/", "\\", ":")) else "/"
        return base + separator + best[2]


class Servers:
    """Porty a kľúče k serverom z appky – jadro ich na Linuxe a vo Windowse dostáva v prostredí (na macOS si ich
    číta samo)."""

    @staticmethod
    def environment() -> dict:
        if ON_MAC:
            return {}
        ports = {h: p for h, p in Settings.json_value("sshPorts", {}).items() if isinstance(p, int) and 1 <= p <= 65535}
        keys = {h: k for h, k in Settings.json_value("sshKeys", {}).items() if isinstance(k, str)}
        return {"RSC_SSH_PORTS": json.dumps(ports), "RSC_SSH_KEYS": json.dumps(keys)}


# MARK: - Heslá -----------------------------------------------------------------------------------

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


def policy_file() -> Path:
    """Nastavenie správcu pre celý počítač (patrí rootovi / správcovi, bežný používateľ ho nezmení)."""
    if ON_WINDOWS:
        return windows_program_data() / "Rsync Commander" / "policy.conf"
    return Path("/etc/rsync-commander/policy.conf")


def policy_value(key: str) -> str | None:
    """Riadok „kľúč = hodnota“ z policy.conf (# komentár). Chýbajúci súbor = žiadne pravidlo (None); súbor, ktorý
    existuje, ale nedá sa prečítať (práva, poškodený text), znamená zákaz – „off“ (nesmie zlyhať otvorene)."""
    try:
        lines = policy_file().read_text(encoding="utf-8-sig").splitlines()
    except (FileNotFoundError, NotADirectoryError):
        return None
    except (OSError, ValueError):
        return "off"
    for line in lines:
        name, sep, value = line.split("#", 1)[0].partition("=")
        if sep and name.strip().lower() == key:
            return value.strip().lower()
    return None


OFF_VALUES = ("off", "no", "false", "0", "never")


class Secrets:
    """Heslá k serverom: Linux peňaženka systému cez secret-tool, Windows Správca poverení – tie isté položky ako
    v okne appky. Na macOS heslá z Kľúčenky vydáva jadro appky samo.

    Peňaženka sa použije len pri počítači s plochou. Cez ssh, na serveri bez plochy, so zákazom správcu
    (policy.conf: saved-passwords = off) alebo s RSCC_SAVED_PASSWORDS=off sa heslo uložené nečíta ani neukladá –
    opýta sa zakaždým a hneď sa zabudne."""
    SERVICE = "Rsync Commander"

    @staticmethod
    def blocked() -> str | None:
        """Prečo sa peňaženka nepoužije (None = môže sa)."""
        if (policy_value("saved-passwords") or "") in OFF_VALUES:
            return "policy"
        if os.environ.get("RSCC_SAVED_PASSWORDS", "").strip().lower() in OFF_VALUES:
            return "env"
        personal = Settings.value("saveServerPasswords")   # Nastavenia okna: „Ukladať heslá k serverom“
        if personal is None and rsc_paths.portable():
            return "user"   # prenosná verzia: predvolene vypnuté (ako v okne)
        if personal is False or (isinstance(personal, str) and personal.strip().lower() in OFF_VALUES):
            return "user"
        if os.environ.get("SSH_CONNECTION") or os.environ.get("SSH_CLIENT") or os.environ.get("SSH_TTY"):
            return "ssh"
        if not ON_WINDOWS and not ON_MAC and not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
            return "desktop"
        return None

    @staticmethod
    def available() -> bool:
        if Secrets.blocked():
            return False
        return ON_WINDOWS or (not ON_MAC and shutil.which("secret-tool") is not None)

    @staticmethod
    def get(account: str) -> str | None:
        if ON_WINDOWS:
            return WindowsCredentials.get(account)
        try:
            done = subprocess.run(["secret-tool", "lookup", "service", Secrets.SERVICE, "account", account],  # console-ok: not on Windows
                                  capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.TimeoutExpired):
            return None
        output = done.stdout[:-1] if done.stdout.endswith("\n") else done.stdout
        return output if done.returncode == 0 and output else None

    @staticmethod
    def set(account: str, password: str) -> bool:
        if not password or "\n" in password:
            return False
        if ON_WINDOWS:
            return WindowsCredentials.set(account, password)
        try:
            return subprocess.run(["secret-tool", "store", f"--label=Rsync Commander: {account}", "service",  # console-ok: not on Windows
                                   Secrets.SERVICE, "account", account], input=password, text=True,
                                  capture_output=True, timeout=30).returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            return False


class WindowsCredentials:
    """Správca poverení Windowsu, položka „Rsync Commander: user@server“ (ako v okne appky)."""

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
        advapi.CredReadW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.POINTER(ctypes.POINTER(CREDENTIAL))]
        advapi.CredReadW.restype = wintypes.BOOL
        advapi.CredWriteW.argtypes = [ctypes.POINTER(CREDENTIAL), wintypes.DWORD]
        advapi.CredWriteW.restype = wintypes.BOOL
        advapi.CredFree.argtypes = [ctypes.c_void_p]
        return ctypes, CREDENTIAL, advapi

    @staticmethod
    def get(account: str) -> str | None:
        try:
            ctypes, CREDENTIAL, advapi = WindowsCredentials._api()
            pointer = ctypes.POINTER(CREDENTIAL)()
            if not advapi.CredReadW(f"Rsync Commander: {account}", 1, 0, ctypes.byref(pointer)):
                return None
            try:
                blob = ctypes.string_at(pointer.contents.CredentialBlob, pointer.contents.CredentialBlobSize)
                return blob.decode("utf-16-le") or None
            finally:
                advapi.CredFree(pointer)
        except (OSError, AttributeError, UnicodeDecodeError):
            return None

    @staticmethod
    def set(account: str, password: str) -> bool:
        try:
            ctypes, CREDENTIAL, advapi = WindowsCredentials._api()
            data = password.encode("utf-16-le")
            buffer = (ctypes.c_ubyte * len(data)).from_buffer_copy(data)
            credential = CREDENTIAL()
            credential.Type = 1
            credential.TargetName = f"Rsync Commander: {account}"
            credential.CredentialBlobSize = len(data)
            credential.CredentialBlob = ctypes.cast(buffer, ctypes.POINTER(ctypes.c_ubyte))
            credential.Persist = 2
            credential.UserName = account
            return bool(advapi.CredWriteW(ctypes.byref(credential), 0))
        except (OSError, AttributeError):
            return False


def askpass_account(host: str, prompt: str) -> str | None:
    """Uložené heslo sa vydá len na presnú výzvu, ktorú ssh skladá pre tento server („user@server's password:“)."""
    trimmed = prompt.strip()
    if not host:
        return None
    if "@" in host:
        return host if trimmed == f"{host}'s password:" else None
    expected = f"@{host}'s password:"
    return host if trimmed.endswith(expected) and " " not in trimmed[:-len(expected)] else None


def _tty_streams():
    """Terminál priamo (nie štandardný vstup a výstup – tie patria ssh): /dev/tty, vo Windowse CONIN$ a CONOUT$."""
    if ON_WINDOWS:
        return open("CONIN$", "r", encoding="utf-8", errors="replace"), open("CONOUT$", "w", encoding="utf-8", errors="replace")
    stream = open("/dev/tty", "r+", encoding="utf-8", errors="replace")
    return stream, stream


def askpass_main(prompt: str) -> int:
    """ssh volá rscc ako SSH_ASKPASS: uložené heslo z peňaženky, inak otázka priamo v termináli."""
    host = os.environ.get("RSC_HOST", "")
    account = askpass_account(host, prompt)
    if os.environ.get("RSCC_TUI_ASKPASS"):
        return askpass_via_interface(prompt, host, account)
    marker = runtime_dir() / f"rscc-askpass-{user_tag()}-{os.getppid()}-{hashlib.sha256((account or '').encode()).hexdigest()[:16]}"
    rejected = False
    if account and Secrets.available():
        stored = Secrets.get(account)
        try:
            recent = time.time() - marker.stat().st_mtime < 120
        except OSError:
            recent = False
        if stored is not None and not recent:
            touch_private(marker)
            print(stored)
            return 0
        rejected = stored is not None
    if os.environ.get("RSCC_NO_PROMPT"):
        return 1  # rscc mcp: terminál patrí aplikácii s AI – heslo len z peňaženky, nič sa nepýta
    try:
        reader, writer = _tty_streams()
    except OSError:
        return 1  # bez terminálu (cron): heslo nie je uložené, prihlásenie zlyhá a rscc to vysvetlí
    try:
        writer.write("\r\033[K" if not ON_WINDOWS else "\n")
        if rejected:
            writer.write(T("Uložené heslo server neprijal.") + "\n")
        if "(yes/no" in prompt:
            writer.write(safe(prompt.rstrip()) + "\n" + T("Dôverovať tomuto serveru? [a/N] "))
            writer.flush()
            print("yes" if yes(reader.readline()) else "no")
            return 0
        if account:
            writer.write(T("Heslo pre %s: ") % host)
        else:
            writer.write(safe(prompt.rstrip()) + " ")
        writer.flush()
        password = _read_hidden(reader, writer)
        if account and password and Secrets.available():
            writer.write(T("Uložiť heslo do peňaženky systému? [a/N] "))
            writer.flush()
            if yes(reader.readline()) and not Secrets.set(account, password):
                writer.write(T("Heslo sa nepodarilo uložiť (peňaženka je zamknutá alebo nedostupná) – nabudúce sa opýta znova.") + "\n")
                writer.flush()
        print(password)
        return 0 if password else 1
    finally:
        reader.close()
        if writer is not reader:
            writer.close()


def askpass_via_interface(prompt: str, host: str, account: str | None) -> int:
    """Beží dvojpanelové rozhranie: terminál patrí jemu, preto sa heslo pýta v jeho dialógu (spojenie na 127.0.0.1
    s tokenom, ktorý pozná len proces spustený z rozhrania). Uložené heslo z peňaženky sa vydá ako inokedy."""
    port, _, token = os.environ.get("RSCC_TUI_ASKPASS", "").partition(":")
    marker = runtime_dir() / f"rscc-askpass-{user_tag()}-{os.getppid()}-{hashlib.sha256((account or '').encode()).hexdigest()[:16]}"
    rejected = False
    if account and Secrets.available() and "(yes/no" not in prompt:
        stored = Secrets.get(account)
        try:
            recent = time.time() - marker.stat().st_mtime < 120
        except OSError:
            recent = False
        if stored is not None and not recent:
            touch_private(marker)
            print(stored)
            return 0
        rejected = stored is not None
    request = {"token": token, "prompt": prompt, "host": host, "rejected": rejected,
               "kind": "hostkey" if "(yes/no" in prompt else "password",
               "can_save": bool(account and Secrets.available())}
    try:
        import socket
        with socket.create_connection(("127.0.0.1", int(port)), timeout=10) as connection:
            connection.settimeout(660)
            connection.sendall((json.dumps(request) + "\n").encode("utf-8"))
            raw = b""
            while not raw.endswith(b"\n"):
                chunk = connection.recv(4096)
                if not chunk:
                    break
                raw += chunk
        reply = json.loads(raw.decode("utf-8")) if raw else {}
    except (OSError, ValueError):
        return 1
    answer = reply.get("answer") if isinstance(reply, dict) else None
    if not isinstance(answer, str) or not answer:
        return 1
    if reply.get("save") and account and request["kind"] == "password":
        Secrets.set(account, answer)
    print(answer)
    return 0


def _read_hidden(reader, writer) -> str:
    if ON_WINDOWS:
        import msvcrt
        chars: list[str] = []
        while True:
            c = msvcrt.getwch()
            if c in ("\r", "\n"):
                break
            if c == "\x03":
                raise KeyboardInterrupt
            if c == "\b":
                if chars:
                    chars.pop()
                continue
            chars.append(c)
        writer.write("\n")
        return "".join(chars)
    import termios
    fd = reader.fileno()
    old = termios.tcgetattr(fd)
    new = termios.tcgetattr(fd)
    new[3] &= ~termios.ECHO
    try:
        termios.tcsetattr(fd, termios.TCSAFLUSH, new)
        line = reader.readline()
    finally:
        termios.tcsetattr(fd, termios.TCSAFLUSH, old)
        writer.write("\n")
        writer.flush()
    return line.rstrip("\r\n")


def askpass_script() -> str | None:
    """Malý skript pre SSH_ASKPASS, ktorý spustí rscc v režime --askpass. Prenosná verzia: v súkromnom priečinku behu
    (na kľúči s exFAT by sa nedal spustiť)."""
    folder = runtime_dir() if rsc_paths.portable() else data_dir()
    path = folder / (f"rscc-askpass-portable-{rsc_paths.tag()}.sh" if rsc_paths.portable() else "rscc-askpass.sh")
    program = [sys.executable, str(Path(__file__).resolve())]
    if ON_WINDOWS:
        program = [part.replace("\\", "/") for part in program]
    script = f"#!/bin/sh\nexec {' '.join(shlex.quote(part) for part in program)} --askpass \"$1\"\n"
    try:
        folder.mkdir(parents=True, exist_ok=True)
        if not path.exists() or path.read_text(encoding="utf-8", errors="surrogateescape") != script:
            path.write_text(script, encoding="utf-8", errors="surrogateescape")
        path.chmod(0o700)
    except OSError:
        return None
    return str(path).replace("\\", "/") if ON_WINDOWS else str(path)


# MARK: - Jadro -----------------------------------------------------------------------------------

def find_engine() -> str | None:
    candidates = [os.environ.get("RSYNCCOMMANDER_ENGINE", "")]
    if ON_WINDOWS:
        candidates += [str(HERE / "engine" / "RsyncCommander.exe"), str(HERE.parent / "engine" / "RsyncCommander.exe"),
                       str(Path(sys.executable).parent / "engine" / "RsyncCommander.exe")]
    elif ON_MAC:
        # rscc v balíku appky (Contents/Resources) alebo appka v Aplikáciách.
        candidates += [str(HERE.parent / "MacOS" / "RsyncCommander")]
        for apps in (Path.home() / "Applications", Path("/Applications")):
            candidates.append(str(apps / "Rsync Commander.app" / "Contents" / "MacOS" / "RsyncCommander"))
    else:
        candidates += [str(HERE / "rsynccommander"), str(HERE.parent / "build" / "linux" / "rsynccommander"),
                       str(Path.home() / ".local" / "lib" / "rsync-commander" / "rsynccommander"),
                       "/usr/lib/rsync-commander/rsynccommander"]
    for candidate in candidates:
        if candidate and os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    # PATH až nakoniec: priečinok na disku, ktorý neodpovedá, by hľadanie zavesil, aj keď jadro leží vedľa.
    found = shutil.which("rsynccommander") if not ON_WINDOWS and not ON_MAC else None
    if found:
        return found
    # Prenosná verzia na kľúči, z ktorého sa programy nespúšťajú (FAT32, noexec): kópia jadra v súkromnom priečinku behu.
    return rsc_paths.engine_copy(HERE / "rsynccommander") or None


def engine_or_exit() -> str:
    engine = find_engine()
    if not engine:
        fail(T("Jadro Rsync Commandera sa nenašlo.") + "\n" +
             T("Nainštalujte appku (https://github.com/Lacike007/rsync-commander) alebo nastavte RSYNCCOMMANDER_ENGINE na cestu k jadru."))
        sys.exit(EXIT_FAILED)
    return engine


def engine_env() -> dict:
    env = rsc_paths.child_environment(dict(os.environ))   # prenosná verzia: jadro píše logy do <appka>/data/logs
    env.update(Servers.environment())
    # Rozhodnutie o peňaženke padne tu (nižšie sa pre askpass doplní DISPLAY, ktorý by ho zmiatol) a dostanú ho aj
    # jadro a rscc --askpass. Na macOS sa pri zákaze heslo pýta cez rscc (v termináli), nie cez okno jadra s Kľúčenkou.
    if Secrets.blocked():
        env["RSCC_SAVED_PASSWORDS"] = "off"
        if ON_MAC:
            own = askpass_script()
            if own:
                env["RSCC_ASKPASS"] = own
    if ON_WINDOWS:
        env.setdefault("HOME", str(Path.home()))
        env["MSYS"] = "noglob"
    if not ON_MAC:
        own = askpass_script()
        if own:
            env["SSH_ASKPASS"] = own
            env["SSH_ASKPASS_REQUIRE"] = "force"
            env.setdefault("DISPLAY", ":0")
    return env


# MARK: - Výstup ----------------------------------------------------------------------------------

class Out:
    """Farby a prepisovaný riadok len v termináli; v cron-e a v presmerovaní obyčajné riadky."""

    def __init__(self, quiet: bool = False):
        self.tty = is_terminal(sys.stdout)
        self.quiet = quiet
        self.color = self.tty and not os.environ.get("NO_COLOR") and os.environ.get("TERM") != "dumb"
        self.live = False
        if self.color and ON_WINDOWS:
            enable_windows_ansi()
        encoding = (getattr(sys.stdout, "encoding", "") or "").lower()
        self.unicode = "utf" in encoding

    def paint(self, text: str, style: str) -> str:
        if not self.color:
            return text
        codes = {"verify": "1;36", "ok": "1;32", "verified": "1;32", "error": "1;31", "dim": "2", "bold": "1", "warn": "1;33"}
        return f"\033[{codes.get(style, '0')}m{text}\033[0m"

    def status(self, text: str, style: str = "") -> None:
        """Riadok s priebehom: v termináli sa prepisuje na mieste."""
        if self.quiet:
            return
        if self.tty:
            width = shutil.get_terminal_size((80, 20)).columns - 1
            shown = text if len(text) <= width else text[:max(1, width - 1)] + "…"
            sys.stdout.write("\r\033[K" + self.paint(shown, style))
            self.live = True
        else:
            sys.stdout.write(text + "\n")
        sys.stdout.flush()

    def line(self, text: str = "", style: str = "") -> None:
        self.end_live()
        if not self.quiet:
            print(self.paint(text, style), flush=True)

    def end_live(self) -> None:
        """Riadok s priebehom zmizne a na jeho miesto príde výsledok."""
        if self.live:
            sys.stdout.write("\r\033[K")
            sys.stdout.flush()
            self.live = False


def enable_windows_ansi() -> None:
    try:
        import ctypes
        kernel = ctypes.windll.kernel32
        handle = kernel.GetStdHandle(-11)
        mode = ctypes.c_uint32()
        if kernel.GetConsoleMode(handle, ctypes.byref(mode)):
            kernel.SetConsoleMode(handle, mode.value | 0x0004)
    except (OSError, AttributeError):
        pass


# Riadiace znaky a znaky, ktoré menia smer textu alebo skrývajú text („faktúra‮fdp.exe“ by sa ukázalo ako
# „faktúraexe.pdf“): kategórie Unicode Cc, Cf, Cs, Zl, Zp (rozsahy napevno – kontrola vo vlastnom teste proti
# unicodedata), selektory variantov, „tag“ znaky U+E0000–E007F a neviditeľné náhrady medzery (prázdne Hangul
# výplne, braillska prázdna bunka, spojovač grafémov, kmérske neviditeľné samohlásky).
_UNSAFE_RANGES = (
    (0x0, 0x1f), (0x7f, 0x9f), (0xad, 0xad), (0x600, 0x605), (0x61c, 0x61c), (0x6dd, 0x6dd), (0x70f, 0x70f),
    (0x890, 0x891), (0x8e2, 0x8e2), (0x180b, 0x180f), (0x200b, 0x200f), (0x2028, 0x202e), (0x2060, 0x206f),
    (0xfff0, 0xfff8), (0xfffc, 0xfffc), (0xd800, 0xdfff), (0xfeff, 0xfeff), (0xfff9, 0xfffb), (0x110bd, 0x110bd), (0x110cd, 0x110cd),
    (0x13430, 0x1343f), (0x1bca0, 0x1bca3), (0x1d173, 0x1d17a), (0xe0000, 0xe007f),
    (0xfe00, 0xfe0f), (0xe0100, 0xe01ef),
    # Nepridelené, no „default ignorable“ (nezobrazia sa, ale môžu niesť skrytý text): U+E0080–E00FF, U+E01F0–E0FFF.
    (0xe0080, 0xe00ff), (0xe01f0, 0xe0fff),
    (0x115f, 0x1160), (0x034f, 0x034f), (0x17b4, 0x17b5), (0x2800, 0x2800), (0x3164, 0x3164), (0xffa0, 0xffa0))
_UNSAFE = re.compile("[" + "".join(re.escape(chr(a)) + ("-" + re.escape(chr(b)) if b != a else "") for a, b in _UNSAFE_RANGES) + "]")
_VARIATION = "︎️"
_TAGS = range(0xE0020, 0xE0080)
_FLAG_TAGS = {"".join(chr(0xE0000 + ord(c)) for c in name) + "\U000E007F" for name in ("gbeng", "gbsct", "gbwls")}
_EMOJI_PUNCT = "\u203c\u2049\u3030\u303d"


def _unsafe_char(char: str) -> bool:
    return bool(_UNSAFE.fullmatch(char))


def _emoji_kept(text: str, index: int, char: str) -> int:
    """Terminál: znaky, ktoré patria k emoji a smú ostať: selektor variantov U+FE0E/FE0F za viditeľným znakom mimo
    ASCII (❤️) alebo za číslicou, # či * pred U+20E3 (1️⃣); vlajková sekvencia z „tagov“ U+E0020–E007E za U+1F3F4
    zakončená U+E007F (🏴󠁧󠁢󠁥󠁮󠁧󠁿). Vráti počet znakov, ktoré ostanú (0 = nič)."""
    if char in _VARIATION:
        before = text[index - 1] if index else ""
        if not before or _UNSAFE.match(before):
            return 0
        if before in "0123456789#*":
            return 1 if text[index + 1:index + 2] == "⃣" else 0
        # Presentation selector len za znakom, ktorý ho naozaj berie (symboly, piktogramy), nie za písmenom
        if ord(before) > 127 and (unicodedata.category(before) in ("So", "Sk", "Sm") or before in _EMOJI_PUNCT):
            return 1
        return 0
    if ord(char) in _TAGS and index and text[index - 1] == "\U0001F3F4":
        end = index
        while end < len(text) and ord(text[end]) in _TAGS and end - index < 8:
            end += 1
        run = text[index:end]
        # Len tri skutočné vlajky podoblastí (Anglicko, Škótsko, Wales); iný „tag“ text je skrytý text
        if run in _FLAG_TAGS:
            return len(run)
    return 0


# Písma, v ktorých U+200C/U+200D nesú význam (arabské, perzské, indické, sýrske, thaana, barmské, kmérske, mongolské).
_JOINER_SCRIPTS = ((0x600, 0x6FF), (0x700, 0x77F), (0x780, 0x7BF), (0x8A0, 0x8FF), (0x900, 0xDFF), (0x1000, 0x109F),
                   (0x1780, 0x17FF), (0x1800, 0x18AF), (0xFB50, 0xFDFF), (0xFE70, 0xFEFE))


def _joiner_letter(char: str) -> bool:
    """Písmeno alebo značka písma, v ktorom sa spojovače používajú (nie latinka, azbuka ani gréčtina)."""
    code = ord(char)
    return (any(a <= code <= b for a, b in _JOINER_SCRIPTS) and unicodedata.category(char)[0] in "LM")


def _pictograph(char: str, before: str = "") -> bool:
    """Piktogram emoji (So), modifikátor odtieňa pleti, alebo selektor U+FE0F hneď za piktogramom (`before`)."""
    code = ord(char)
    if 0x1F3FB <= code <= 0x1F3FF:
        return True
    if char == "\ufe0f":
        return bool(before) and code != ord(before) and unicodedata.category(before) == "So" and ord(before) > 127
    return code > 127 and unicodedata.category(char) == "So"


def _joiner_kept(text: str, index: int, char: str) -> bool:
    """Terminál: U+200D len medzi dvoma piktogramami emoji (👩‍💻, aj s FE0F či odtieňom pred ním) a U+200C/U+200D len
    medzi písmenami písma, ktoré ich potrebuje; všade inde sa escapujú. Okolie je vždy písmeno alebo piktogram, takže
    dva spojovače za sebou neprejdú."""
    before = text[index - 1] if index else ""
    after = text[index + 1] if index + 1 < len(text) else ""
    if not before or not after:
        return False
    if _joiner_letter(before) and _joiner_letter(after):
        return True
    if char == "\u200d" and _pictograph(after):
        return _pictograph(before, text[index - 2] if index > 1 else "")
    return False


MAX_MARKS = 8   # najviac tolko kombinačných značiek (Mn, Me) za jedným základným znakom; zvyšok („zalgo“) sa escapuje


def _cap_marks(text: str, json_style: bool) -> str:
    """Za jedným znakom ostane najviac MAX_MARKS kombinačných značiek (Mn, Me), ďalšie sa zapíšu ako \\uXXXX (\\UXXXXXXXX,
    v JSON štýle pár náhradných znakov). Vietnamčina, thajčina, devanagari, hebrejčina s bodkovaním či arabské harakat
    majú značiek pár; „zalgo“ ich skladá desiatky a zaplní alebo prekryje riadky terminálu."""
    out, run, changed = [], 0, False
    for char in text:
        if ord(char) > 127 and unicodedata.category(char) in ("Mn", "Me"):
            run += 1
            if run > MAX_MARKS:
                code, changed = ord(char), True
                if code > 0xFFFF and json_style:
                    code -= 0x10000
                    out.append(f"\\u{0xD800 + (code >> 10):04x}\\u{0xDC00 + (code & 0x3FF):04x}")
                elif code > 0xFFFF:
                    out.append(f"\\U{code:08x}")
                else:
                    out.append(f"\\u{code:04x}")
                continue
        else:
            run = 0
        out.append(char)
    return "".join(out) if changed else text


def escape_unsafe(text, keep: str = "", json_style: bool = False, joiners: bool = False) -> str:
    """Pozri _escape_unsafe_core; navyše sa obmedzí počet kombinačných značiek za jedným znakom (MAX_MARKS)."""
    text = str(text)
    if not text.isascii():
        text = _cap_marks(text, json_style)
    return _escape_unsafe_core(text, keep, json_style, joiners)


def _escape_unsafe_core(text, keep: str = "", json_style: bool = False, joiners: bool = False) -> str:
    """Spoločná očista textov z názvov súborov, servera a jadra: nebezpečné znaky (pozri vyššie) sa nahradia viditeľným
    zápisom. Terminál: \\xNN, \\uXXXX, \\UXXXXXXXX; json_style (výstup MCP, platná escape sekvencia v JSON-e): vždy
    \\uXXXX, mimo BMP ako pár náhradných znakov. `keep`: znaky, ktoré ostanú (zalomenie, tabulátor);
    `joiners` (terminál): nulová šírka U+200C/D ostane len medzi dvoma emoji alebo medzi písmenami písma, ktoré ju potrebuje (perzština, indické písma). Len v termináli (nie json_style) ostanú aj
    emoji sekvencie so selektorom variantov a vlajky z „tagov“; výstup MCP je prísny."""
    text = str(text)
    if text.isascii() and text.isprintable():
        return text
    found = _UNSAFE.search(text)
    if found is None:
        return text
    out, position, skip = [], 0, -1
    for match in _UNSAFE.finditer(text, found.start()):
        index, char = match.start(), match.group()
        if index < skip or char in keep or (joiners and char in "‌‍" and _joiner_kept(text, index, char)):
            continue
        if not json_style:
            kept = _emoji_kept(text, index, char)
            if kept:
                skip = index + kept
                continue
        out.append(text[position:index])
        position = index + 1
        code = ord(char)
        if code > 0xFFFF and json_style:
            code -= 0x10000
            out.append(f"\\u{0xD800 + (code >> 10):04x}\\u{0xDC00 + (code & 0x3FF):04x}")
        elif code > 0xFFFF:
            out.append(f"\\U{code:08x}")
        elif code < 0x100 and not json_style:
            out.append(f"\\x{code:02x}")
        else:
            out.append(f"\\u{code:04x}")
    out.append(text[position:])
    return "".join(out)


def is_terminal(stream) -> bool:
    """Naozaj terminál? Vo Windowse je aj zariadenie NUL „isatty“ (napr. stdin v Plánovači úloh či presmerovaný
    vstup) – rozhodne až GetConsoleMode na konzole."""
    try:
        if not stream.isatty():
            return False
    except (AttributeError, ValueError):
        return False
    if not ON_WINDOWS:
        return True
    try:
        import ctypes
        import msvcrt
        mode = ctypes.c_ulong()
        return bool(ctypes.windll.kernel32.GetConsoleMode(msvcrt.get_osfhandle(stream.fileno()), ctypes.byref(mode)))
    except (OSError, ValueError, AttributeError):
        return False


def safe(text) -> str:
    """Názvy a texty zo servera alebo z jadra do terminálu: riadiace a neviditeľné znaky (ESC a ďalšie) ako viditeľné
    \\xNN, aby podvrhnutý názov súboru nemohol ovládať terminál (meniť farby, nadpis okna, prepisovať výstup)."""
    return escape_unsafe(text, joiners=True)


def fail(message: str) -> None:
    sys.stdout.flush()
    sys.stderr.write("rscc: " + safe(message) + "\n")
    sys.stderr.flush()


class UsageError(Exception):
    pass


# MARK: - Príkazy ---------------------------------------------------------------------------------

TRANSFER_FLAGS = {
    # voľba rscc → prepínač jadra
    "--dry-run": "--dry-run", "-n": "--dry-run", "--no-verify": "--no-verify", "--contents": "--contents",
    "--compress": "--compress", "-z": "--compress", "--checksum": "--checksum-compare", "-c": "--checksum-compare",
    "--skip-existing": "--skip-existing", "--update": "--update-only", "-u": "--update-only",
    "--via-ssh": "--via-ssh", "--xattrs": "--xattrs", "--no-partial": "--no-partial",
}


def parse(command: str, args: list[str], flags: dict, valued: tuple = ()) -> tuple[list[str], dict]:
    """Jednoduché delenie: voľby kdekoľvek, `--` ukončí voľby. Vracia (pozičné argumenty, voľby)."""
    positional: list[str] = []
    options: dict = {}
    i = 0
    only_positional = False
    while i < len(args):
        arg = args[i]
        if only_positional or not arg.startswith("-") or arg == "-":
            positional.append(arg)
        elif arg == "--":
            only_positional = True
        elif "=" in arg and arg.split("=", 1)[0] in valued:
            name, value = arg.split("=", 1)
            options.setdefault(name, []).append(value)
        elif arg in valued:
            if i + 1 >= len(args):
                raise UsageError(T("Voľba %s potrebuje hodnotu.") % arg)
            options.setdefault(arg, []).append(args[i + 1])
            i += 1
        elif arg in flags:
            options[arg] = True
        else:
            raise UsageError(T("Neznáma voľba „%s“ pri príkaze %s. Pomoc: rscc %s --help") % (arg, command, command))
        i += 1
    return positional, options


def local_path(path: str) -> str:
    """Miestna cesta na absolútnu (lomka na konci ostane – pre rsync znamená „obsah priečinka“)."""
    if is_cloud_address(path):
        raise UsageError(T("Cloudové úložisko sa tu nepoužíva (cloud://…): použite `rscc cloud` alebo okno appky."))
    if is_remote(path):
        return path
    trailing = path.endswith(("/", "\\")) and len(path) > 1
    absolute = os.path.abspath(os.path.expanduser(path))
    return absolute + (os.sep if trailing and not absolute.endswith(os.sep) else "")


# MARK: - Prenos server → server -------------------------------------------------------------------

PAIR_TIMEOUT = 120
PAIR_SETUP_TIMEOUT = 300


def pair_endpoints(sources: list[str], destination: str) -> tuple[str, str] | None:
    """Prenos medzi servermi: (zdroj A, cieľ B), inak None (jeden z koncov je tento počítač). Zdroje na rôznych
    serveroch odmietne; ten istý server na oboch stranách vyhodnotí až kontrola jadra (sameHost)."""
    if not sources or not is_remote(destination) or not all(is_remote(s) for s in sources):
        return None
    hosts = {remote_host(s) for s in sources}
    if len(hosts) > 1:
        raise UsageError(T("Zdroje sú na rôznych serveroch. Prenášať sa dá z jedného servera na iný, nie z viacerých naraz."))
    return sources[0], destination


def pair_spec(text: str) -> str:
    """Argument príkazu `rscc pair`: server:/cesta, +obľúbená, alebo len meno servera (→ „server:“)."""
    if not text.startswith("+") and re.fullmatch(r"(?!-)(?!@)[A-Za-z0-9._@-]+", text) and "@-" not in text:
        return text + ":"
    resolved = local_path(Favorites.resolve(text))
    if not is_remote(resolved):
        raise UsageError(T("Použitie: rscc pair check|setup|forget SERVER_A[:CESTA] SERVER_B[:CESTA] [--yes]"))
    if resolved.startswith("-"):
        raise UsageError(T("Cesta nesmie začínať pomlčkou: %s") % safe(resolved))
    return resolved


def pair_call(flag: str, a: str, b: str, timeout: int = PAIR_TIMEOUT, env: dict | None = None) -> dict | None:
    """Spustí --pair-check / --pair-setup / --pair-forget jadra (argumenty ako samostatné položky, nikdy cez shell)
    a vráti jeho jeden riadok JSON, alebo None, keď jadro nič použiteľné nevrátilo."""
    if a.startswith("-") or b.startswith("-"):
        return None
    engine = find_engine()
    if not engine:
        return None
    extra = {"creationflags": 0x08000000} if ON_WINDOWS else {}
    try:
        done = subprocess.run([engine, "-language", LANG_CODE, flag, a, b], stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env or engine_env(), timeout=timeout, **extra)
    except (OSError, subprocess.SubprocessError):
        return None
    for line in reversed(done.stdout.decode("utf-8", "replace").splitlines()):
        if line.startswith("{"):
            try:
                value = json.loads(line)
            except ValueError:
                continue
            if isinstance(value, dict):
                return value
    return None


def pair_setup_text(a: str, b: str) -> str:
    host_a, host_b = remote_host(a), remote_host(b)
    return T("Na serveri %s sa vytvorí kľúč ~/.ssh/rsync-commander-… bez hesla a jeho verejná časť sa pridá na server %s do ~/.ssh/authorized_keys. Pozor: kto ovládne server %s alebo získa tento kľúč, dostane sa ním aj k vášmu účtu na serveri %s. Zrušiť sa to dá príkazom: rscc pair forget %s %s") \
        % (host_a, host_b, host_a, host_b, shlex.quote(host_a), shlex.quote(host_b))


def cmd_pair(args: list[str]) -> int:
    positional, options = parse("pair", args, {"--yes", "-y", "--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("pair"))
        return EXIT_OK
    if len(positional) != 3 or positional[0] not in ("check", "setup", "forget"):
        raise UsageError(T("Použitie: rscc pair check|setup|forget SERVER_A[:CESTA] SERVER_B[:CESTA] [--yes]"))
    action, a, b = positional[0], pair_spec(positional[1]), pair_spec(positional[2])
    host_a, host_b = remote_host(a), remote_host(b)
    if host_a == host_b:
        fail(T("Zdroj aj cieľ sú na tom istom serveri (%s).") % safe(host_a))
        return EXIT_USAGE
    confirmed = bool(options.get("--yes") or options.get("-y"))
    if action == "forget":
        if not confirmed:
            if not is_terminal(sys.stdin):
                fail(T("Prístup sa nezrušil: treba potvrdenie (--yes alebo odpoveď v termináli)."))
                return EXIT_USAGE
            try:
                answer = input(T("Zrušiť prístup servera %s k serveru %s? [a/N] ") % (host_a, host_b))
            except EOFError:
                answer = ""
            if not yes(answer):
                print(T("Zrušené."))
                return EXIT_FAILED
        result = pair_call("--pair-forget", a, b, PAIR_SETUP_TIMEOUT)
        if result is None:
            fail(T("Kontrola spojenia medzi servermi nevrátila výsledok."))
            return EXIT_FAILED
        problems = [str(p) for p in result.get("problems") or []]
        if result.get("nothing") and not problems:
            fail(T("Nič sa nenašlo") + ": " + T("Pre dvojicu %s → %s sa nenašiel žiadny kľúč ani riadok v authorized_keys, nič sa neodstránilo. Skontrolujte, či sú servery zadané rovnako ako pri nastavení prístupu (A je zdroj, B cieľ).") % (host_a, host_b))
            return EXIT_FAILED
        if result.get("ok") and not problems:
            print(T("Prístup sa zrušil (kľúč na serveri %s aj riadok na serveri %s).") % (host_a, host_b))
            return EXIT_OK
        print(T("Prístup sa zrušil len čiastočne:"))
        for problem in problems:
            print("  " + safe(problem))
        return EXIT_FAILED
    if action == "setup":
        if not confirmed:
            print(pair_setup_text(a, b))
            if not is_terminal(sys.stdin):
                fail(T("Prístup sa nenastavil: treba potvrdenie (--yes alebo odpoveď v termináli)."))
                return EXIT_USAGE
            try:
                answer = input(T("Nastaviť prístup? [a/N] "))
            except EOFError:
                answer = ""
            if not yes(answer):
                print(T("Zrušené."))
                return EXIT_FAILED
        print(T("Nastavujem prístup…"), flush=True)
    result = pair_call("--pair-setup" if action == "setup" else "--pair-check", a, b,
                       PAIR_SETUP_TIMEOUT if action == "setup" else PAIR_TIMEOUT)
    if result is None:
        fail(T("Kontrola spojenia medzi servermi nevrátila výsledok."))
        return EXIT_FAILED
    if result.get("result") == "ok":
        print(T("Prístup je nastavený.") if action == "setup" else
              T("Spojenie je v poriadku: server %s sa na server %s prihlási a prenos pôjde priamo.") % (host_a, host_b))
        return EXIT_OK
    print(safe(str(result.get("detail") or result.get("result"))))
    return EXIT_CONNECTION


def pair_preflight(sources: list[str], destination: str, via_host: bool, json_mode: bool) -> tuple[list[str] | None, int]:
    """Kontrola pred prenosom server → server. Vráti (ďalšie voľby jadra, 0) alebo (None, kód ukončenia)."""
    pair = pair_endpoints(sources, destination)
    if pair is None:
        if via_host:
            raise UsageError(T("--via-host je len pre prenos z jedného servera na iný."))
        return [], 0
    if via_host:
        return ["--via-mac"], 0
    a, b = pair
    host_a, host_b = remote_host(a), remote_host(b)
    interactive = is_terminal(sys.stdin) and not json_mode

    def say(text: str, **kwargs) -> None:
        # S --json patrí na stdout len JSON: vety pre človeka idú na stderr.
        print(text, file=sys.stderr if json_mode else sys.stdout, **kwargs)

    def refused(kind: str, detail: str, code: int) -> tuple[None, int]:
        if json_mode:
            print(json.dumps({"done": True, "ok": False, "state": "failed", "pairResult": kind, "error": detail}, ensure_ascii=False), flush=True)
        return None, code
    if not json_mode:
        say(T("Kontrolujem spojenie servera %s so serverom %s…") % (host_a, host_b), flush=True)
    result = pair_call("--pair-check", a, b)
    if result is None:
        fail(T("Kontrola spojenia medzi servermi nevrátila výsledok."))
        return None, EXIT_FAILED
    kind = result.get("result")
    if kind == "ok":
        return [], 0
    if kind == "sameHost":
        fail(safe(str(result.get("detail") or "")))
        return refused("sameHost", safe(str(result.get("detail") or "")), EXIT_USAGE)
    if kind == "auth":
        say(T("Server %s sa na server %s neprihlási.") % (host_a, host_b))
        say(pair_setup_text(a, b))
        if not interactive:
            fail(T("Prístup sa dá nastaviť príkazom: rscc pair setup %s %s") % (shlex.quote(host_a), shlex.quote(host_b)))
            say(T("Prenos sa dá pustiť aj cez tento počítač (súbory prejdú cez neho): pridajte --via-host."))
            return refused("auth", safe(str(result.get("detail") or "")), EXIT_CONNECTION)
        try:
            answer = input(T("Nastaviť prístup? [a/N] "))
        except EOFError:
            answer = ""
        if yes(answer):
            say(T("Nastavujem prístup…"), flush=True)
            result = pair_call("--pair-setup", a, b, PAIR_SETUP_TIMEOUT)
            if result is not None and result.get("result") == "ok":
                return [], 0
            fail(T("Nastavenie prístupu nevyšlo: %s") % safe(str((result or {}).get("detail") or "")))
        kind = "auth"
    else:
        say(safe(str(result.get("detail") or kind)))
    # hostKey, unreachable, proxy, noRsync (a neúspešné nastavenie): jedine cez tento počítač, nikdy nie obídením overenia.
    if interactive:
        try:
            answer = input(T("Preniesť cez tento počítač? [a/N] "))
        except EOFError:
            answer = ""
        if yes(answer):
            return ["--via-mac"], 0
        say(T("Zrušené."))
        return None, EXIT_FAILED
    say(T("Prenos sa dá pustiť aj cez tento počítač (súbory prejdú cez neho): pridajte --via-host."))
    return refused(str(kind), safe(str(result.get("detail") or "")), EXIT_CONNECTION)


def run_transfer(mode: str, args: list[str]) -> int:
    flag_names = set(TRANSFER_FLAGS) | {"--yes", "-y", "--json", "--quiet", "-q", "--help", "-h", "--via-host"}
    positional, options = parse(mode, args, flag_names, valued=("--bw", "--exclude", "--rsync-args"))
    if options.get("--help") or options.get("-h"):
        print(help_text(mode))
        return EXIT_OK
    if len(positional) < 2:
        raise UsageError(T("Chýba zdroj alebo cieľ. Pomoc: rscc %s --help") % mode)
    resolved = [local_path(Favorites.resolve(p)) for p in positional]
    # Cesta, ktorá začína pomlčkou (napr. z upraveného súboru s úlohami či obľúbenými), by jadro vzalo ako voľbu.
    if any(p.startswith("-") for p in resolved):
        raise UsageError(T("Cesta nesmie začínať pomlčkou: %s") % safe(next(p for p in resolved if p.startswith("-"))))
    sources, destination = resolved[:-1], resolved[-1]
    if mode in ("mirror", "verify") and len(sources) != 1:
        raise UsageError(T("Zrkadliť sa dá len jeden zdroj.") if mode == "mirror" else
                         T("Overiť sa dá len jeden zdroj voči jednému cieľu."))
    for source in sources:
        if not is_remote(source) and not os.path.lexists(source.rstrip("/\\") or source):
            raise UsageError(T("Zdroj neexistuje: %s") % source)

    engine_args = ["--headless", mode, destination]
    contents = bool(options.get("--contents"))
    if len(sources) == 1 and sources[0].endswith(("/", "\\")) and len(sources[0]) > 1:
        contents = True
    engine_args += [s.rstrip("/\\") if contents and not is_remote(s) and len(s) > 1 else s for s in sources]
    for name, value in options.items():
        if name in TRANSFER_FLAGS and value is True:
            engine_args.append(TRANSFER_FLAGS[name])
    if contents and "--contents" not in engine_args:
        engine_args.append("--contents")
    if "--bw" in options:
        try:
            limit = float(options["--bw"][-1].replace(",", "."))
            if limit < 0:
                raise ValueError
        except ValueError:
            raise UsageError(T("%s: --bw potrebuje číslo v MB/s.") % mode) from None
        engine_args += ["--bw", f"{limit:g}"]
    if "--exclude" in options:
        engine_args += ["--excludes", "\n".join(options["--exclude"])]
    if "--rsync-args" in options:
        engine_args += ["--extra-args", " ".join(options["--rsync-args"])]

    json_mode = bool(options.get("--json"))
    out = Out(quiet=bool(options.get("--quiet") or options.get("-q")) or json_mode)

    if mode == "mirror" and not options.get("--dry-run") and not options.get("-n") \
            and not (options.get("--yes") or options.get("-y")):
        if not is_terminal(sys.stdin):
            fail(T("Zrkadlenie zmaže súbory v cieli a tu sa nedá opýtať. Ak to tak chcete, pridajte --yes."))
            return EXIT_USAGE
        print(T("Zrkadliť „%s“ do „%s“?") % (sources[0], destination))
        print(T("Cieľ bude presnou kópiou zdroja: čo v cieli je a v zdroji nie, sa ZMAŽE. Najprv to môžete skúsiť s --dry-run."))
        try:
            answer = input(T("Pokračovať? [a/N] "))
        except EOFError:
            answer = ""
        if not yes(answer):
            print(T("Zrušené."))
            return EXIT_FAILED
    # Server → server: kontrola spojenia (a prípadné nastavenie prístupu) pred prenosom.
    extra, code = pair_preflight(sources, destination, bool(options.get("--via-host")), json_mode)
    if extra is None:
        return code
    return drive_engine(engine_or_exit(), engine_args + extra, mode, out, json_mode)


_KEEP_AWAKE: list = []


def keep_awake() -> None:
    """Kým rscc beží (dlhý prenos, vymazanie kľúča), počítač nezaspí pri nečinnosti. Obrazovka zhasnúť môže, zatvorené
    veko notebooku ho uspí aj tak. Pomocný proces sám skončí s rscc; keď sa nedá, nič sa nestane."""
    if _KEEP_AWAKE:
        return
    _KEEP_AWAKE.append(True)
    try:
        if ON_WINDOWS:
            import ctypes   # platí pre vlákno, ktoré volá – hlavné vlákno žije do konca rscc
            ctypes.windll.kernel32.SetThreadExecutionState(0x80000000 | 0x00000001)
        elif ON_MAC and shutil.which("caffeinate"):
            subprocess.Popen(["caffeinate", "-i", "-w", str(os.getpid())],  # console-ok: not on Windows
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)   # Ctrl+C v termináli ho nezabije počas rušenia
        elif shutil.which("systemd-inhibit") and shutil.which("tail"):
            subprocess.Popen(["systemd-inhibit", "--what=idle:sleep", "--who=Rsync Commander", "--mode=block",  # console-ok: not on Windows
                              "--why=Rsync Commander: transfer/erase in progress",
                              "tail", "--pid=" + str(os.getpid()), "-f", "/dev/null"],
                             stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True)
    except (OSError, AttributeError):
        pass


def drive_engine(engine: str, engine_args: list[str], mode: str, out: Out, json_mode: bool) -> int:
    command = [engine, "-language", LANG_CODE, *engine_args, "--json", "--control"]
    try:
        process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=engine_env(),  # console-ok: console app, subprocesses share its console
                                   bufsize=0)
    except OSError as error:
        fail(str(error))
        return EXIT_FAILED
    keep_awake()

    interrupted = threading.Event()

    def cancel(*_):
        if interrupted.is_set():
            return
        interrupted.set()
        out.line(T("Prerušené – prenos sa ruší…"), "warn")
        try:
            process.stdin.write(b"cancel\n")
            process.stdin.flush()
        except (OSError, ValueError):
            pass

    previous = signal.signal(signal.SIGINT, cancel)
    if hasattr(signal, "SIGTERM"):
        signal.signal(signal.SIGTERM, cancel)
    result: dict = {}
    last_phase_line = ""
    verify_mark = "🛡 " if out.unicode else ""
    try:
        for raw in process.stdout:
            try:
                event = json.loads(raw)
            except ValueError:
                continue
            if json_mode:
                if "output" not in event:
                    print(json.dumps(event, ensure_ascii=False), flush=True)
                if event.get("done"):
                    result = event
                continue
            if "output" in event:
                continue
            if event.get("done"):
                result = event
                continue
            text = event.get("text", "")
            phase = event.get("phase", "")
            if event.get("state") not in ("running", "paused"):
                continue  # koniec príde v poslednej správe s výsledkom
            if out.tty:
                file = event.get("file") or ""
                if STATS_LINE.match(file):
                    file = ""
                shown = safe(text) + (f"  {safe(file)}" if file and phase == "transfer" else "")
                if phase == "verify" and event.get("state") == "running":
                    out.status(verify_mark + shown, "verify")
                else:
                    out.status(shown)
            else:
                # Do logu (cron) len začiatok každej fázy, nie každé percento.
                head = phase or text
                if head != last_phase_line and event.get("state") == "running":
                    out.status(safe(text.split(" · ")[0]))
                    last_phase_line = head
        process.wait()
    finally:
        signal.signal(signal.SIGINT, previous)

    if interrupted.is_set():
        out.line(T("Zrušené."), "warn")
        return EXIT_INTERRUPTED
    if not result:
        out.line(f"rscc: exit {process.returncode}", "error")
        return EXIT_FAILED
    differences = result.get("differences") or []
    ok = bool(result.get("ok"))
    if not json_mode:
        text = safe(result.get("text", ""))
        if ok and mode == "verify" and differences:
            out.line(text, "warn")
        elif ok:
            out.line(text, "verified" if result.get("verified") else "ok")
        else:
            out.line(text, "error")
            if result.get("error") and result["error"] != result.get("text"):
                out.line(safe(result["error"]), "error")
        if differences:
            out.line(T("Rozdiely (%d):") % len(differences), "bold")
            for line in differences[:50]:
                out.line("  " + safe(line))
            if len(differences) > 50:
                out.line("  " + T("… a ďalšie, celý zoznam je v logu"), "dim")
        if result.get("missingRsync"):
            out.line(T("Server nemá rsync. Skúste --via-ssh (prenos cez ssh a tar, bez overenia) alebo nainštalujte rsync na server."), "warn")
        elif result.get("rsyncStatus") in CONNECTION_STATUSES:
            out.line(T("Spojenie so serverom alebo prihlásenie zlyhalo. Skontrolujte adresu, sieť a heslo alebo kľúč (heslo sa dá uložiť v appke)."), "warn")
        if result.get("log") and (not ok or differences or not out.tty):
            out.line(T("Log: %s") % safe(result["log"]), "dim")
    if ok:
        return EXIT_DIFFERENCES if mode == "verify" and differences else EXIT_OK
    if differences:
        return EXIT_DIFFERENCES
    if result.get("missingRsync") or result.get("rsyncStatus") in CONNECTION_STATUSES:
        return EXIT_CONNECTION
    return EXIT_FAILED


# Riadky so štatistikou rsyncu na konci prenosu – nie sú to názvy súborov.
STATS_LINE = re.compile(r"^(Number of |Total |File list |Literal data|Matched data|sent |total size|Transfer starting)")


def human_size(size: int | None) -> str:
    if size is None:
        return ""
    value = float(size)
    for unit in ("B", "kB", "MB", "GB", "TB"):
        if value < 1000 or unit == "TB":
            return f"{value:.0f} {unit}" if unit == "B" else f"{value:.1f} {unit}"
        value /= 1000
    return str(size)


def cmd_ls(args: list[str]) -> int:
    positional, options = parse("ls", args, {"--all", "-a", "--json", "--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("ls"))
        return EXIT_OK
    targets = positional or ["."]
    status = EXIT_OK
    for target in targets:
        path = local_path(Favorites.resolve(target))
        command = [engine_or_exit(), "-language", LANG_CODE, "--list-json", path]
        if options.get("--all") or options.get("-a"):
            command.append("--hidden")
        done = subprocess.run(command, capture_output=True, text=True, env=engine_env(),  # console-ok: console app, subprocesses share its console
                              stdin=None if is_terminal(sys.stdin) else subprocess.DEVNULL)
        try:
            data = json.loads(done.stdout.strip().split("\n")[-1]) if done.stdout.strip() else {}
        except ValueError:
            data = {}
        if options.get("--json"):
            print(json.dumps(data, ensure_ascii=False))
        if "entries" not in data:
            fail(f"{path}: {data.get('error') or done.stderr.strip() or 'exit %d' % done.returncode}")
            status = EXIT_CONNECTION if is_remote(path) else EXIT_FAILED
            continue
        if options.get("--json"):
            continue
        out = Out()
        if len(targets) > 1:
            out.line(safe(path) + ":", "bold")
        entries = sorted(data["entries"], key=lambda e: (not e.get("dir"), e.get("name", "").lower()))
        for entry in entries:
            when = time.strftime("%Y-%m-%d %H:%M", time.localtime(entry["mtime"])) if entry.get("mtime") else " " * 16
            name = safe(entry.get("name", "")) + ("/" if entry.get("dir") else "")
            size = "" if entry.get("dir") else human_size(entry.get("size"))
            print(f"{size:>10}  {when}  {out.paint(name, 'bold') if entry.get('dir') else name}")
    return status


def cmd_rm(args: list[str]) -> int:
    """Zmazanie na tomto počítači: do Koša (predvolene), --permanent natrvalo, --overwrite prepísať a zmazať."""
    positional, options = parse("rm", args, {"--permanent", "--overwrite", "--yes", "-y", "--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("rm"))
        return EXIT_OK
    if not positional:
        raise UsageError(T("Použitie: rscc rm CESTA… [--permanent | --overwrite] [-y]"))
    if options.get("--permanent") and options.get("--overwrite"):
        raise UsageError(T("rm: --permanent a --overwrite naraz nejde."))
    import rsc_shred
    rsc_shred.T = T
    paths = []
    for target in positional:
        resolved = Favorites.resolve(target)
        if is_remote(resolved):
            raise UsageError(T("rm: len súbory na tomto počítači (%s je na serveri).") % target)
        # „C:\“ by sa po odrezaní lomítka zmenilo na „C:“ (= aktuálny priečinok na tom disku)
        if ON_WINDOWS and re.fullmatch(r"[A-Za-z]:[\\/]*", resolved):
            raise UsageError(T("rm: „%s“ sa mazať nebude.") % resolved)
        path = os.path.abspath(os.path.expanduser(resolved.rstrip("/\\" if ON_WINDOWS else "/") or resolved))
        # Koreň disku, pripojený disk ako celok, domovský priečinok a priečinky priamo v koreni (/etc, /Users…) nie.
        if rsc_shred.forbidden(path):
            raise UsageError(T("rm: „%s“ sa mazať nebude.") % path)
        if not os.path.lexists(path):
            fail(T("%s: neexistuje") % path)
            return EXIT_FAILED
        paths.append(path)
    assume_yes = bool(options.get("--yes") or options.get("-y"))
    interactive = is_terminal(sys.stdin)
    if not assume_yes and not interactive:
        fail(T("rm: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes."))
        return EXIT_USAGE
    listing = "\n".join("  " + safe(p) for p in paths[:8]) + ("\n  …" if len(paths) > 8 else "")

    if not options.get("--overwrite"):
        permanent = bool(options.get("--permanent"))
        if not assume_yes:
            print((T("Zmazať natrvalo (nedá sa vrátiť):") if permanent else T("Presunúť do Koša:")) + "\n" + listing)
            try:
                answer = input(T("Pokračovať? [a/N] "))
            except EOFError:
                answer = ""
            if not yes(answer):
                print(T("Zrušené."))
                return EXIT_FAILED
        errors = rsc_shred.remove_permanently(paths) if permanent else rsc_shred.move_to_trash(paths, find_engine())
        for error in errors:
            fail(safe(error))
        return EXIT_FAILED if errors else EXIT_OK

    keep_awake()
    plan = rsc_shred.plan(paths)
    problems = list(plan.problems)
    if not assume_yes:
        out = Out()
        print(T("Prepísať a zmazať:") + "\n" + listing)
        roots = list(dict.fromkeys(rsc_shred.mount_root(os.path.dirname(p)) for p in paths))
        for root in roots:
            warnings, good = rsc_shred.advice(rsc_shred.disk_info(root))
            prefix = safe(root) + ": " if len(roots) > 1 else ""
            for text in warnings:
                out.line("! " + prefix + text, "warn")
            for text in good:
                out.line("✓ " + prefix + text, "ok")
        print(T("Prepíše sa súborov: %d (%s).") % (len(plan.files), human_size(plan.total)))
        if plan.hardlinks:
            print(T("Súbory s ďalším menom (pevný odkaz): %d – neprepíšu sa, lebo by sa zničili aj pod druhým menom; zmaže sa len toto meno.") % len(plan.hardlinks))
        if plan.companions:
            print(T("Aj skryté súbory so značkami macOS (._meno): %d.") % len(plan.companions))
        for problem in plan.problems[:8]:
            fail(safe(problem))
        question, answer = rsc_shred.captcha()
        try:
            typed = input(T("Na potvrdenie napíšte výsledok:") + " " + question + " ")
        except EOFError:
            typed = ""
        if typed.strip() != str(answer):
            print(T("Zlý výsledok – nič sa nezmazalo."))
            return EXIT_FAILED
    if assume_yes:
        for problem in problems[:8]:
            fail(safe(problem))
    state = {"done": 0, "result": None, "cancel": False}
    total = plan.total
    # Čaká sa na udalosť, nie na Thread.join: ten v Pythone do 3.12 po prerušení (Ctrl+C) označí bežiace vlákno za skončené.
    finished = threading.Event()

    def work() -> None:
        try:
            state["result"] = rsc_shred.run(plan, lambda done, _p: state.__setitem__("done", done), lambda: state["cancel"])
        except BaseException as problem:  # noqa: BLE001 – pád vlákna nesmie vyzerať ako úspech
            state["crash"] = f"{type(problem).__name__}: {problem}"
        finally:
            finished.set()
    # Ctrl+C, SIGTERM, SIGHUP aj Ctrl+Break (aj opakované) len požiadajú o zrušenie; čaká sa, kým vlákno dopíše blok a povie, čo stihlo.
    # Vlastná obsluha namiesto výnimky: tá by mohla padnúť medzi riadky slučky a program by skončil uprostred prepisovania.
    before = {}
    for name in ("SIGINT", "SIGTERM", "SIGHUP", "SIGBREAK"):
        number = getattr(signal, name, None)
        if number is not None and signal.getsignal(number) != signal.SIG_IGN:
            with contextlib.suppress(ValueError, OSError):   # mimo hlavného vlákna sa obsluha nedá nastaviť
                before[number] = signal.signal(number, lambda *_: state.__setitem__("cancel", True))
    try:
        worker = threading.Thread(target=work, daemon=True)
        worker.start()
        show = is_terminal(sys.stderr) and total > 0
        while not finished.wait(0.2):
            if show:
                with contextlib.suppress(OSError, ValueError):   # zatvorený terminál nesmie prerušiť čakanie
                    sys.stderr.write("\r" + T("Prepisujem: %s / %s") % (human_size(state["done"]), human_size(total)) + "   ")
                    sys.stderr.flush()
    finally:
        for number, handler in before.items():
            signal.signal(number, handler if handler is not None else signal.SIG_DFL)
    if show:
        sys.stderr.write("\r" + " " * 60 + "\r")
    if state.get("crash") or state["result"] is None:
        fail(safe(state.get("crash") or T("prepisovanie skončilo chybou")))
        return EXIT_FAILED
    errors, damaged = state["result"]
    for error in errors:
        fail(safe(error))
    if damaged:
        fail(T("Súbor „%s“ sa stihol prepísať len čiastočne – jeho obsah je už poškodený, meno ostalo. Ostatné nezmazané položky sú nedotknuté.") % safe(damaged))
    if state["cancel"]:
        return EXIT_INTERRUPTED
    return EXIT_FAILED if (errors or problems) else EXIT_OK


HINT_MODE = "cli"   # texty o nepoužiteľnom zariadení menujú príkaz, nie menu (posiela sa výslovne, nič sa nenastavuje globálne)
SIGINT_CLOCK = None   # hodiny pre SigintRecorder (v teste sa nahrádzajú predstieranými); None = time.monotonic
STOP_WAIT_GAP = 2.0   # druhé Ctrl+C ukončí čakanie na macOS najskôr tolik sekúnd po prvom (jadro to inak nepočíta)


def wipe_sigint_action(cancel_at: float | None, waiting: bool, stop_wait_set: bool, now: float) -> str:
    """Čo urobí jedno Ctrl+C pri wipe-device (čistá funkcia): „cancel“ = prvé Ctrl+C zruší vymazanie; „stop_wait“ = ďalšie,
    aspoň STOP_WAIT_GAP s po prvom, KEĎ jadro oznámilo čakanie po zrušení, ukončí čakanie (zariadenie sa nenaformátuje);
    „ignore“ = nič (príliš skoro, nečaká sa, alebo už ukončené)."""
    if cancel_at is None:
        return "cancel"
    if waiting and not stop_wait_set and now - cancel_at >= STOP_WAIT_GAP:
        return "stop_wait"
    return "ignore"


class SigintRecorder:
    """Obsluha SIGINT, ktorá len zapíše čas (a počet): žiadna výnimka KeyboardInterrupt nepadne do náhodného miesta, takže
    prebiehajúce vymazanie alebo premenovanie sa nikdy neopustí „napoly“. Pôvodná obsluha sa vráti pri odchode z `with`.
    Mimo hlavného vlákna sa nenainštaluje (signal.signal to nedovolí) a nič nezaznamená."""

    def __init__(self, clock=None) -> None:
        self.clock = clock or SIGINT_CLOCK or time.monotonic
        self.pending: list[float] = []
        self.total = 0
        self.installed = False
        self.previous = None

    def _handler(self, _signum, _frame) -> None:
        self.pending.append(self.clock())
        self.total += 1

    def take(self) -> list[float]:
        """Časy Ctrl+C zaznamenané od posledného volania (v poradí)."""
        items: list[float] = []
        while self.pending:
            items.append(self.pending.pop(0))
        return items

    def __enter__(self) -> "SigintRecorder":
        try:
            self.previous = signal.signal(signal.SIGINT, self._handler)
            self.installed = True
        except (ValueError, OSError):
            self.installed = False
        return self

    def __exit__(self, *_exc) -> bool:
        if self.installed:
            try:
                signal.signal(signal.SIGINT, self.previous if self.previous is not None else signal.SIG_DFL)
            except (ValueError, OSError):
                pass
            self.installed = False
        return False


def wiper():
    """Spoločné jadro „Vymazať USB kľúč, kartu alebo externý disk“ (to isté v okne appky a v rscc ui), s prekladom rozhrania."""
    import rsc_wipe
    rsc_wipe.T = T
    if ON_MAC:
        rsc_wipe.ENGINE = find_engine()
    return rsc_wipe


def wipe_device_lines(device: dict) -> list[str]:
    """Čo je na zariadení – pre výpis aj pre potvrdenie."""
    wipe = wiper()
    lines = [f"{device['id']:<10} {safe(wipe.describe(device))}"]
    for part in device.get("partitions", []):
        mount = f"  {part['mountpoint']}" if part.get("mountpoint") else ""
        lines.append("           · " + safe(" ".join(x for x in (part.get("label") or T("(bez mena)"), human_size(part.get("size")),
                                                                   part.get("fstype") or "") if x)) + safe(mount))
    return lines


def wipe_expectation_mismatch(device: dict, serial: str, size: str, model: str) -> tuple[str, str] | None:
    """Čo používateľ pri --serial / --expect-size / --expect-model očakával a zariadenie nespĺňa: (voľba, hodnota)."""
    wipe = wiper()
    if serial and (not wipe.norm_id(device.get("serial")) or wipe.norm_id(serial).lower() != wipe.norm_id(device.get("serial")).lower()):
        return ("--serial", serial)
    if size and int(size) != int(device.get("size") or 0):
        return ("--expect-size", size)
    if model:
        names = {wipe.norm_id(device.get("model")).lower(),
                 wipe.norm_id(" ".join(x for x in (device.get("vendor", ""), device.get("model", "")) if x)).lower()}
        if wipe.norm_id(model).lower() not in names:
            return ("--expect-model", model)
    return None


def cmd_wipe_device(args: list[str]) -> int:
    """Vymazanie celého USB kľúča, karty alebo externého disku: prepísanie nulami (predvolene) alebo len formátovanie
    (--method format) a nový oddiel. Bez argumentu zoznam zariadení."""
    positional, options = parse("wipe-device", args, {"--yes", "-y", "--help", "-h"},
                                valued=("--fs", "--name", "--serial", "--expect-size", "--expect-model", "--method"))
    if options.get("--help") or options.get("-h"):
        print(help_text("wipe-device"))
        return EXIT_OK
    wipe = wiper()
    if len(positional) > 1:
        raise UsageError(T("Použitie: rscc wipe-device [ZARIADENIE] [--fs exfat|fat32] [--name MENO] [--method format|overwrite] [-y]"))
    expect_serial = (options.get("--serial") or [""])[-1].strip()
    expect_model = (options.get("--expect-model") or [""])[-1].strip()
    expect_size = (options.get("--expect-size") or [""])[-1].strip()
    if expect_size and not re.fullmatch(r"[0-9]+", expect_size):
        raise UsageError(T("--expect-size: treba počet bajtov (celé číslo)."))
    method = (options.get("--method") or [wipe.METHOD_OVERWRITE])[-1]
    if method not in wipe.METHODS:   # presne „format“ alebo „overwrite“ (žiadne orezanie ani zmena veľkosti písmen)
        raise UsageError(T("--method: treba format alebo overwrite."))
    out = Out()
    if not positional:
        devices = wipe.list_devices()
        if not devices:
            print(T("Nenašiel sa žiadny USB kľúč, karta ani externý disk, ktoré by sa dali vymazať."))
            return EXIT_OK
        for device in devices:
            print("\n".join(wipe_device_lines(device)))
            print("           " + safe(wipe.detail_line(device)))
            for text in device["warnings"]:
                out.line("  ! " + safe(text), "warn")
        print("\n" + T("Vymazať: rscc wipe-device ZARIADENIE [--fs exfat|fat32] [--name MENO] [--method format|overwrite]"))
        print(T("Bez otázky (--yes) treba aj --serial SÉRIOVÉ_ČÍSLO, alebo --expect-size BAJTY a --expect-model MODEL."))
        return EXIT_OK
    fs = (options.get("--fs") or ["exfat"])[-1].lower()
    try:
        label = wipe.validate_label(fs, (options.get("--name") or ["USB"])[-1])
    except wipe.WipeError as problem:
        raise UsageError(str(problem))
    assume_yes = bool(options.get("--yes") or options.get("-y"))
    if not assume_yes and not is_terminal(sys.stdin):
        fail(T("wipe-device: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes."))
        return EXIT_USAGE
    if assume_yes and not (expect_serial or (expect_size and expect_model)):
        # Bez otázky sa musí zadať, ČO sa maže: sériové číslo, alebo veľkosť aj model (z výpisu rscc wipe-device).
        fail(T("wipe-device --yes: treba povedať, ktoré zariadenie sa maže – pridajte --serial SÉRIOVÉ_ČÍSLO, alebo --expect-size BAJTY a --expect-model MODEL (hodnoty vypíše rscc wipe-device)."))
        return EXIT_USAGE
    # Zariadenia sa zisťujú až po lacných kontrolách (terminál, --yes, odtlačok) – na macOS cez jadro appky.
    listed = wipe.list_devices()
    device = wipe.find_device(listed, positional[0])
    if device is None:
        fail(T("%s: také zariadenie sa nenašlo (zoznam: rscc wipe-device)") % safe(positional[0]))
        return EXIT_FAILED
    if assume_yes and not expect_serial and sum(1 for other in listed if not wipe_expectation_mismatch(other, "", expect_size, expect_model)) > 1:
        # Bez sériového čísla by veľkosť a model nerozlíšili dva rovnaké kľúče – bez otázky sa nesmie hádať.
        fail(T("wipe-device --yes: viac zariadení má rovnakú veľkosť a model – použite --serial SÉRIOVÉ_ČÍSLO alebo to spustite bez --yes."))
        return EXIT_USAGE
    mismatch = wipe_expectation_mismatch(device, expect_serial, expect_size, expect_model)
    if mismatch:
        fail(T("Zariadenie %s nezodpovedá zadanému %s (%s) – nič sa nezmazalo.") % (safe(device["path"]), mismatch[0], safe(mismatch[1])))
        return EXIT_USAGE
    print(T("Vymaže sa CELÉ zariadenie:"))
    print("\n".join(wipe_device_lines(device)))
    print(safe(wipe.detail_line(device)))
    note = wipe.identity_note(device)
    if note:
        out.line("! " + safe(note), "warn")
    print(T("Potom: jeden oddiel %s „%s“.") % ("exFAT" if fs == "exfat" else "FAT32", safe(label)))
    for text in device["warnings"]:
        out.line("! " + safe(text), "warn")
    if not assume_yes:
        for paragraph in wipe.warning_text(method, HINT_MODE):
            out.line(paragraph, "warn")
        question, answer = rsc_shred_captcha()
        try:
            typed = input(T("Na potvrdenie napíšte výsledok:") + " " + question + " ")
        except EOFError:
            typed = ""
        if typed.strip() != str(answer):
            print(T("Zlý výsledok – nič sa nezmazalo."))
            return EXIT_FAILED
    keep_awake()
    state: dict = {"fraction": None, "text": "", "result": None, "error": None, "waiting": False}
    cancel = threading.Event()
    stop_wait = threading.Event()   # macOS: druhé Ctrl+C (aspoň 2 s po prvom), keď jadro čaká – zariadenie sa nenaformátuje

    def work() -> None:
        try:
            state["result"] = wipe.wipe(device, fs, label, lambda f, t: state.update(fraction=f, text=t), cancel, method, stop_wait,
                                        lambda waiting: state.update(waiting=bool(waiting)), HINT_MODE)
        except wipe.WipeCancelled as problem:
            state["error"] = "cancelled"
            state["cancel_text"] = wipe.cancelled_text(problem, method, HINT_MODE)
        except wipe.WipeError as problem:
            state["error"] = str(problem)
        except BaseException as problem:  # noqa: BLE001 – pád vlákna nesmie vyzerať ako úspech
            state["error"] = f"{type(problem).__name__}: {problem}"
    worker = threading.Thread(target=work, daemon=True)
    # Ctrl+C len zapíše čas: o tom, čo urobí, rozhoduje cyklus nižšie (wipe_sigint_action); výnimka nikdy nepadne do tela cyklu
    # ani do posledného výpisu, takže proces neskončí, kým motor / UDisks ešte prepisuje zariadenie bez dohľadu.
    with SigintRecorder() as recorder:
        worker.start()
        return supervise_wipe(wipe, state, cancel, stop_wait, worker, recorder, method)


def supervise_wipe(wipe, state: dict, cancel: threading.Event, stop_wait: threading.Event, worker: threading.Thread,
                   recorder: SigintRecorder, method: str) -> int:
    show = is_terminal(sys.stderr)
    first_cancel_at = None
    hinted = False
    while worker.is_alive():
        worker.join(0.2)
        for at in recorder.take():
            action = wipe_sigint_action(first_cancel_at, bool(state.get("waiting")), stop_wait.is_set(), at)
            if action == "cancel":
                cancel.set()
                first_cancel_at = at
            elif action == "stop_wait":
                stop_wait.set()   # len keď sa čaká a od prvého Ctrl+C prešli aspoň 2 s (engine to inak nepočíta)
        try:
            if cancel.is_set() and not hinted and not stop_wait.is_set() and state.get("waiting"):
                hinted = True   # jednorazová rada hneď, ako jadro oznámi čakanie na macOS
                sys.stderr.write("\r" + " " * 70 + "\r" + safe(T("Čaká sa na macOS; ďalšie Ctrl+C čakanie ukončí – zariadenie potom ostane nenaformátované.")) + "\n")
                sys.stderr.flush()
            if show:
                fraction = state["fraction"]
                percent = f"{int(fraction * 100)} % " if fraction is not None and method == wipe.METHOD_OVERWRITE else ""
                sys.stderr.write("\r" + safe(percent + state["text"]) + "          ")
                sys.stderr.flush()
        except (OSError, ValueError):   # zavretý výstup nesmie opustiť cyklus, kým beží vymazanie
            show = False
    if show:
        try:
            sys.stderr.write("\r" + " " * 70 + "\r")
        except (OSError, ValueError):
            pass
    if state["error"] == "cancelled":   # len skutočné zrušenie; iná chyba sa po Ctrl-C nesmie schovať za „zrušené“
        fail(safe(state.get("cancel_text") or wipe.cancelled_text(None, method, HINT_MODE)))
        return EXIT_INTERRUPTED
    if state["error"]:
        fail(safe(state["error"]))
        return EXIT_FAILED
    print(safe(state["result"]))
    return EXIT_OK


def labeler():
    """Spoločné jadro „Premenovať USB kľúč, kartu alebo externý disk“ (to isté v okne appky a v rscc ui), s prekladom rozhrania."""
    import rsc_label
    import rsc_wipe
    rsc_wipe.T = T
    rsc_label.T = T
    if ON_MAC:
        rsc_label.ENGINE = find_engine()
    return rsc_label


def cmd_label_device(args: list[str]) -> int:
    """Premenovanie zväzku USB kľúča, karty alebo externého disku (len meno, súbory ostanú). Bez argumentu zoznam zväzkov
    (aj tých, ktoré sa nedajú premenovať, s dôvodom). Bez potvrdzovania; kód 0 hotovo, 1 zlyhalo, 3 zlé použitie."""
    positional, options = parse("label-device", args, {"--help", "-h"}, valued=("--name",))
    if options.get("--help") or options.get("-h"):
        print(help_text("label-device"))
        return EXIT_OK
    label = labeler()
    named = (options.get("--name") or [None])[-1]
    if len(positional) > 2 or (len(positional) == 2 and named is not None) or (len(positional) == 1 and named is None):
        raise UsageError(T("Použitie: rscc label-device [ZVÄZOK] [MENO]"))
    found, refused = label.list_volumes()
    if not positional:
        blank = [item for item in refused if item.get("unformatted")]
        refused = [item for item in refused if not item.get("unformatted")]
        if not found and blank:   # zariadenie je, ale nemá žiadny zväzok
            print(T("Na zariadení sa nenašiel žiadny zväzok"))
            for item in blank:
                print("  • " + safe(item["name"]))
            print(T("Zariadenie môže byť prázdne, zašifrované alebo v tvare, ktorý tento systém nevie prečítať. Ak je prázdne, naformátujte ho príkazom Vymazať USB kľúč, kartu alebo externý disk… a zvoľte príkaz znova."))
        elif not found:
            print(T("Nenašiel sa žiadny zväzok na premenovanie"))
            print(T("Pripojte USB kľúč, kartu alebo externý disk a zvoľte príkaz znova."))
        for volume in found:
            mount = f"  {volume['mountPoint']}" if volume.get("mountPoint") else ""
            print(f"{volume['id']:<10} {safe(volume['title'])}{safe(mount)}")
        if refused:
            print("\n" + T("Pripojené, ale nedá sa premenovať:"))
            for item in refused:
                print("  • " + safe(((item["name"] + ": ") if item["name"] else "") + item["reason"]))
        if found:
            print("\n" + T("Premenovať: rscc label-device ZVÄZOK MENO"))
        return EXIT_OK
    wanted = positional[0]
    volume = label.find_volume(found, wanted)
    if volume is None:
        blocked = next((item for item in refused if item["id"] and item["id"].lower() == wanted.strip().lower()), None)
        fail(safe(blocked["reason"]) if blocked else T("%s: taký zväzok sa nenašiel (zoznam: rscc label-device)") % safe(wanted))
        return EXIT_FAILED
    raw = named if named is not None else positional[1]
    name, problem = label.check_name(raw, volume["fs"], volume["platform"])
    if name is None:
        raise UsageError(safe(problem or ""))
    # Ctrl+C len zapíše značku: premenovanie sa dokončí (a zväzok sa znova pripojí), až potom sa skončí s kódom 130.
    with SigintRecorder() as recorder:
        try:
            result = label.rename(volume, name)
            failure = ""
        except label.LabelError as problem:
            result, failure = None, str(problem)
    interrupted = bool(recorder.total)
    if result is None:
        fail(safe(failure))
    else:
        print(safe(T("Premenované na „%s“.") % result["name"]))
        if result.get("newMount") and result["newMount"] != result.get("oldMount"):
            print(T("Prípojný bod: %s") % safe(result["newMount"]))
        if result.get("note"):
            out = Out()
            out.line("! " + safe(result["note"]), "warn")
    if interrupted:
        print(T("Ctrl+C: premenovanie sa nechalo dokončiť, aby zväzok nezostal odpojený."))
        return EXIT_INTERRUPTED
    return EXIT_OK if result is not None else EXIT_FAILED


def rsc_shred_captcha() -> tuple[str, int]:
    import rsc_shred
    return rsc_shred.captcha()


def cmd_compare(args: list[str]) -> int:
    positional, options = parse("compare", args, {"--checksum", "-c", "--json", "--help", "-h"}, valued=("--exclude",))
    if options.get("--help") or options.get("-h"):
        print(help_text("compare"))
        return EXIT_OK
    if len(positional) != 2:
        raise UsageError(T("Chýba zdroj alebo cieľ. Pomoc: rscc %s --help") % "compare")
    left, right = (local_path(Favorites.resolve(p)) for p in positional)
    command = [engine_or_exit(), "-language", LANG_CODE, "--compare", left, right, "--json"]
    if options.get("--checksum") or options.get("-c"):
        command.append("--checksum")
    if "--exclude" in options:
        command += ["--excludes", "\n".join(options["--exclude"])]
    done = subprocess.run(command, capture_output=True, text=True, env=engine_env(),  # console-ok: console app, subprocesses share its console
                          stdin=None if is_terminal(sys.stdin) else subprocess.DEVNULL)
    try:
        data = json.loads(done.stdout.strip().split("\n")[-1]) if done.stdout.strip() else {}
    except ValueError:
        data = {}
    if options.get("--json"):
        print(json.dumps(data, ensure_ascii=False))
    if "items" not in data:
        fail(data.get("error") or done.stderr.strip() or f"exit {done.returncode}")
        return EXIT_CONNECTION if is_remote(left) or is_remote(right) else EXIT_FAILED
    items = data["items"]
    if not options.get("--json"):
        out = Out()
        kinds = {"onlyLeft": ("len vľavo", "←"), "onlyRight": ("len vpravo", "→"), "newerLeft": ("novší vľavo", "←"),
                 "newerRight": ("novší vpravo", "→"), "differs": ("líši sa, rovnaký čas", "≠")}
        if not items:
            out.line(T("Priečinky sa zhodujú."), "ok")
        for item in items:
            label, arrow = kinds.get(item.get("kind", ""), (safe(item.get("kind", "")), "?"))
            if not out.unicode:
                arrow = {"←": "<", "→": ">", "≠": "!"}.get(arrow, arrow)
            print(f"{arrow}  {T(label):<22}  {safe(item.get('path', ''))}")
        if items:
            out.line(T("Rozdielov: %d") % len(items), "warn")
    return EXIT_DIFFERENCES if items else EXIT_OK


HASHES = ("md5", "sha1", "sha256", "sha512", "crc32")


def _open_regular(path: str):
    """Otvorí len obyčajný súbor: FIFO, zariadenie (/dev/zero) či priečinok by čítanie zasekli alebo nikdy neskončili."""
    descriptor = os.open(path, os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0))
    if not stat.S_ISREG(os.fstat(descriptor).st_mode):
        os.close(descriptor)
        raise OSError(T("nie je obyčajný súbor"))
    return os.fdopen(descriptor, "rb")


def file_digest(path: str, algorithm: str) -> str:
    if algorithm == "crc32":
        value = 0
        with _open_regular(path) as handle:
            for block in iter(lambda: handle.read(1 << 20), b""):
                value = zlib.crc32(block, value)
        return f"{value & 0xFFFFFFFF:08x}"
    digest = hashlib.new(algorithm)
    with _open_regular(path) as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def cmd_sum(args: list[str]) -> int:
    flags = {f"--{h}" for h in HASHES} | {"--help", "-h"}
    positional, options = parse("sum", args, flags, valued=("--check",))
    if options.get("--help") or options.get("-h"):
        print(help_text("sum"))
        return EXIT_OK
    algorithm = next((h for h in HASHES if options.get(f"--{h}")), "sha256")
    out = Out()
    if "--check" in options:
        return check_sums(options["--check"][-1], algorithm if any(options.get(f"--{h}") for h in HASHES) else None, out)
    if not positional:
        raise UsageError(T("Chýba zdroj alebo cieľ. Pomoc: rscc %s --help") % "sum")
    status = EXIT_OK
    for argument in positional:
        path = Favorites.resolve(argument)
        if is_remote(path):
            fail(T("Súčty sa dajú počítať len zo súborov na tomto počítači: %s") % path)
            status = EXIT_USAGE
            continue
        try:
            digest = file_digest(path, algorithm)
            shown = argument.replace("\\", "/") if os.name == "nt" else argument   # Windows rozumie aj „/“
            if safe(shown) == shown and "\\" not in shown:
                print(f"{digest}  {shown}")
            else:
                # Ako sha256sum: riadok s „\“ na začiatku má v názve únikové sekvencie (\\, \xNN, \uXXXX),
                # takže --check vie názov s neviditeľnými znakmi presne obnoviť.
                print(f"\\{digest}  {safe(shown.replace(chr(92), chr(92) * 2))}")
        except OSError as error:
            fail(T("Nedá sa prečítať %s: %s") % (argument, error.strerror or error))
            status = EXIT_FAILED
    return status


def unescape_name(text: str) -> str:
    """Opak únikových sekvencií z `sum`: \\\\ → \\, \\n → nový riadok, \\xNN a \\uXXXX → znak."""
    def one(match: re.Match) -> str:
        body = match.group(1)
        if body == "\\":
            return "\\"
        if body == "n":
            return "\n"
        return chr(int(body[1:], 16))
    return re.sub(r"\\(\\|n|x[0-9a-fA-F]{2}|u[0-9a-fA-F]{4})", one, text)


def check_sums(listing: str, forced: str | None, out: Out) -> int:
    """Súbor so súčtami vo formáte sha256sum („súčet  názov“, „súčet *názov“) alebo BSD („SHA256 (názov) = súčet“)."""
    try:
        # Len \n: splitlines() by delil aj na U+2028/U+0085 v názve súboru.
        lines = Path(listing).read_text(encoding="utf-8", errors="replace").split("\n")
    except OSError as error:
        fail(T("Nedá sa prečítať %s: %s") % (listing, error.strerror or error))
        return EXIT_FAILED
    base = os.path.dirname(os.path.abspath(listing))
    by_length = {32: "md5", 40: "sha1", 64: "sha256", 128: "sha512", 8: "crc32"}
    checked = matched = 0
    for line in lines:
        line = line.rstrip("\r").lstrip()   # medzera na konci patrí k názvu súboru
        bsd = re.match(r"^(MD5|SHA1|SHA256|SHA512|CRC32) \((.+)\) = ([0-9a-fA-F]+)$", line)
        escaped = line.startswith("\\")
        gnu = re.match(r"^\\?([0-9a-fA-F]{8,128}) [ *](.+)$", line)
        if bsd:
            algorithm, name, expected = bsd.group(1).lower(), bsd.group(2), bsd.group(3).lower()
        elif gnu:
            expected, name = gnu.group(1).lower(), gnu.group(2)
            if escaped:
                name = unescape_name(name)
            algorithm = forced or by_length.get(len(expected))
        else:
            continue
        if not algorithm:
            continue
        # Len súbory v priečinku so súčtami alebo pod ním – nič mimo neho (ani „C:tajné“ či „\\server“ vo Windowse).
        windows = PureWindowsPath(name)
        if (os.path.isabs(name) or ".." in Path(name).parts or ".." in windows.parts or windows.drive
                or windows.root or "\0" in name):
            continue
        checked += 1
        path = os.path.join(base, name)
        try:
            actual = file_digest(path, algorithm)
        except (OSError, ValueError):
            out.line(T("%s: chýba") % safe(name), "error")
            continue
        if actual == expected:
            matched += 1
            out.line(T("%s: v poriadku") % safe(name), "ok")
        else:
            out.line(T("%s: LÍŠI SA") % safe(name), "error")
    if not checked:
        fail(T("V súbore %s sa nenašiel žiadny súčet.") % listing)
        return EXIT_FAILED
    out.line(T("Zhoduje sa %d z %d.") % (matched, checked), "ok" if matched == checked else "warn")
    return EXIT_OK if matched == checked else EXIT_DIFFERENCES


def is_admin() -> bool:
    if ON_WINDOWS:
        try:
            import ctypes
            return bool(ctypes.windll.shell32.IsUserAnAdmin())
        except (OSError, AttributeError):
            return False
    return hasattr(os, "geteuid") and os.geteuid() == 0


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


def windows_directory() -> str:
    """Adresár Windows z GetSystemWindowsDirectoryW (nie z premennej prostredia, ktorú môže niekto prepísať)."""
    import ctypes
    buffer = ctypes.create_unicode_buffer(520)
    length = ctypes.windll.kernel32.GetSystemWindowsDirectoryW(buffer, 520)
    if not 0 < length < 520 or not buffer.value:
        raise OSError("the Windows directory was not found")
    return buffer.value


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
    icacls = os.path.join(windows_directory(), "System32", "icacls.exe")   # celá cesta, nie meno z PATH (beží zvýšene)
    subprocess.run([icacls, str(folder), "/setowner", "*S-1-5-32-544", "/L"], capture_output=True, check=True, **flags)
    subprocess.run([icacls, str(folder), "/inheritance:r", "/grant:r", "*S-1-5-32-544:(OI)(CI)F",
                    "*S-1-5-18:(OI)(CI)F", "*S-1-5-32-545:(OI)(CI)RX", "/L"], capture_output=True, check=True, **flags)
    if os.path.lexists(path):
        os.remove(path)
    with open(path, "x", encoding="ascii", newline="\n") as handle:
        handle.write(f"# Rsync Commander\nsaved-passwords = {value}\n")


def cmd_policy(args: list[str]) -> int:
    """rscc policy [saved-passwords on|off]: zákaz uložených hesiel pre celý počítač (len root / správca)."""
    positional, options = parse("policy", args, {"--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("policy"))
        return EXIT_OK
    if not positional:
        allowed = (policy_value("saved-passwords") or "") not in OFF_VALUES
        print(T("Uložené heslá k serverom pre celý počítač: %s (%s)")
              % (T("povolené") if allowed else T("zakázané"), safe(policy_file())))
        reason = Secrets.blocked()
        if reason and reason != "policy":
            print(T("Teraz sa nepoužijú: %s") % {"env": "RSCC_SAVED_PASSWORDS=off", "user": T("vypnuté v Nastaveniach okna"),
                                                "ssh": T("prihlásenie cez ssh"), "desktop": T("bez plochy")}[reason])
        return EXIT_OK
    if len(positional) != 2 or positional[0] != "saved-passwords" or positional[1] not in ("on", "off"):
        raise UsageError(T("Použitie: rscc policy saved-passwords on|off"))
    if not is_admin():
        fail(T("Nastavenie pre celý počítač môže zmeniť len správca: sudo rscc policy saved-passwords %s") % positional[1])
        return EXIT_FAILED
    path = policy_file()
    try:
        if ON_WINDOWS:
            # ProgramData: priečinok, ktorý si vopred založil bežný používateľ (alebo odkaz inam), sa nepoužije.
            write_windows_policy(path, positional[1])
        else:
            path.parent.mkdir(mode=0o755, parents=True, exist_ok=True)
            os.chmod(path.parent, 0o755)   # bez ohľadu na umask: bežný používateľ ho musí vedieť čítať (inak by sa zákaz bral ako chyba)
            path.write_text(f"# Rsync Commander\nsaved-passwords = {positional[1]}\n", encoding="ascii")
            os.chmod(path, 0o644)
    except (OSError, subprocess.SubprocessError) as problem:
        fail(str(problem))
        return EXIT_FAILED
    print(T("Uložené heslá k serverom pre celý počítač: %s (%s)")
          % (T("povolené") if positional[1] == "on" else T("zakázané"), safe(path)))
    if positional[1] == "off":
        print(T("Už uložené heslá ostali v peňaženkách používateľov (nepoužijú sa); zmazať si ich musí každý sám."))
    return EXIT_OK


def cmd_tools(args: list[str]) -> int:
    """rscc tools path [--json] | path NÁSTROJ CESTA [--accept-shared] | path NÁSTROJ --reset: vlastná cesta k pomocnému programu
    (spoločná s oknom appky). Mení nastavenie len tento príkaz a okno; nikdy MCP, súbor ani odpoveď AI."""
    positional, options = parse("tools", args, {"--json", "--reset", "--accept-shared", "--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("tools"))
        return EXIT_OK
    if positional[:1] != ["path"] or len(positional) > 3:
        raise UsageError(T("Použitie: rscc tools path [NÁSTROJ CESTA | NÁSTROJ --reset]"))
    known = ", ".join(sorted(rsc_paths.TOOL_NAMES))
    if len(positional) == 1:
        rows = []
        for tool in sorted(rsc_paths.TOOL_NAMES):
            chosen = rsc_paths.tool_paths().get(tool)
            used, reason = rsc_paths.custom_status(tool)
            rows.append({"tool": tool, "path": chosen, "valid": bool(used),
                         "problem": rsc_paths.render(reason, T) if reason else None, "shared": rsc_paths.custom_shared(tool)})
        if options.get("--json"):
            print(json.dumps(rows, ensure_ascii=True))
            return EXIT_OK
        shown = [r for r in rows if r["path"]]
        if not shown:
            print(T("Žiadna vlastná cesta nie je nastavená. Dostupné nástroje: %s") % known)
        for row in shown:
            print(safe(f"{row['tool']:<12} " + (T("vlastná cesta: %s") % row["path"] if row["valid"]
                                                 else T("vlastná cesta neplatí: %s") % row["problem"] + f" ({row['path']})")
                       + (" · " + T("priečinok je zapisovateľný aj pre iných") if row["shared"] else "")))
        return EXIT_OK
    tool = positional[1]
    if tool not in rsc_paths.TOOL_NAMES:
        raise UsageError(T("Neznámy nástroj „%s“. Dostupné: %s") % (safe(tool), known))
    if options.get("--reset"):
        if len(positional) != 2:
            raise UsageError(T("Použitie: rscc tools path [NÁSTROJ CESTA | NÁSTROJ --reset]"))
        packed, reason = rsc_paths.changed_tool_paths(tool, None)
    else:
        if len(positional) != 3:
            raise UsageError(T("Použitie: rscc tools path [NÁSTROJ CESTA | NÁSTROJ --reset]"))
        packed, reason = rsc_paths.changed_tool_paths(tool, positional[2], accept_shared=bool(options.get("--accept-shared")))
    if reason or packed is None:
        text = rsc_paths.render(reason or rsc_paths.problem_of(rsc_paths.R_UNKNOWN), T)
        fail(T("Cesta sa nepoužije: %s") % safe(text))
        if reason == rsc_paths.R_SHARED:
            fail(T("Potvrdíte to voľbou --accept-shared."))
        return EXIT_FAILED
    try:
        Settings.write_text(rsc_paths.SETTING_KEY, packed)
    except (OSError, subprocess.SubprocessError) as problem:
        fail(T("Nastavenie sa nepodarilo uložiť: %s") % safe(problem))
        return EXIT_FAILED
    print(T("Vrátené predvolené hľadanie: %s") % tool if options.get("--reset") else T("Uložené: %s → %s") % (tool, safe(positional[2])))
    if not options.get("--reset"):
        shown = rsc_paths.stored_path(packed, tool)
        if shown and os.path.normcase(shown) != os.path.normcase(positional[2]):
            print(T("uložená skutočná cesta: %s") % safe(shown))
    return EXIT_OK


def cmd_fav(args: list[str]) -> int:
    positional, options = parse("fav", args, {"--json", "--help", "-h"}, valued=("--name",))
    if options.get("--help") or options.get("-h"):
        print(help_text("fav"))
        return EXIT_OK
    if positional[:1] == ["add"]:
        if len(positional) != 2:
            raise UsageError(T("Použitie: rscc fav add CESTA [--name MENO]"))
        path = positional[1]
        if not is_remote(path):
            path = str(Path(path).expanduser().resolve())
            if not os.path.isdir(path):
                raise UsageError(T("Priečinok neexistuje: %s") % safe(path))
        name = (options.get("--name") or [""])[-1].strip()
        try:
            added = Favorites.add(path, name)
        except (OSError, subprocess.SubprocessError) as problem:
            fail(T("Obľúbené sa nepodarilo uložiť: %s") % safe(problem))
            return EXIT_FAILED
        print((T("Pridané: +%s → %s") if added else T("Už je medzi obľúbenými: +%s → %s"))
              % (safe(Favorites.title({"path": path, "name": name})), safe(path)))
        return EXIT_OK
    if positional[:1] in (["remove"], ["rm"]):
        if len(positional) != 2:
            raise UsageError(T("Použitie: rscc fav remove MENO|CESTA"))
        try:
            removed = Favorites.remove(positional[1])
        except (OSError, subprocess.SubprocessError) as problem:
            fail(T("Obľúbené sa nepodarilo uložiť: %s") % safe(problem))
            return EXIT_FAILED
        if removed is None:
            raise UsageError(T("Obľúbená položka „%s“ neexistuje alebo názov nie je jednoznačný. Zoznam: rscc fav")
                             % safe(positional[1]))
        print(T("Odobraté: %s") % safe(removed))
        return EXIT_OK
    if positional:
        raise UsageError(T("Neznámy príkaz „%s“. Zoznam príkazov: rscc --help") % safe(positional[0]))
    items = Favorites.load()
    if options.get("--json"):
        print(json.dumps([{"name": Favorites.title(i), "path": i["path"]} for i in items], ensure_ascii=False))
        return EXIT_OK
    if not items:
        print(T("Žiadne obľúbené položky."))
        return EXIT_OK
    width = min(30, max(len(Favorites.title(i)) for i in items) + 1)
    out = Out()
    for item in items:
        print(f"{out.paint(('+' + safe(Favorites.title(item))).ljust(width + 1), 'bold')}  {safe(item['path'])}")
    return EXIT_OK


# MARK: - PDF a videá MKV (rsc_pdf.py, rsc_mkv.py) -------------------------------------------------
# To isté ako v okne appky: rscc pdf split|pages|rotate|compress|lock|unlock|info, rscc mkv info|keep|subs. Originál sa nikdy
# neprepíše (výsledok vzniká vedľa neho). Heslo sa nikdy neberie z príkazového riadku (bolo by vidno v `ps` a v histórii shellu):
# pýta sa na výzvu bez ozveny (pri zamknutí dvakrát), alebo sa číta z prvého riadku stdin s --password-stdin.

PDF_ACTIONS = ("info", "split", "pages", "rotate", "compress", "lock", "unlock")
PDF_ANGLES = ("90", "180", "270")
PDF_QUALITIES = ("small", "medium", "print")
PASSWORD_OPTIONS = {"--password", "--passwd", "--pass", "--pw", "--heslo", "-p"}


def pdf_engine():
    import rsc_pdf
    rsc_pdf.T = T
    rsc_pdf.quoted = quoted
    rsc_pdf.human_size = human_size
    EN.update(rsc_pdf.EN_TEXTS)
    return rsc_pdf


def refuse_password_arguments(args: list[str]) -> None:
    """Heslo ako argument príkazu sa odmietne vždy (aj `--password=…`): v zozname procesov by ho videl každý používateľ."""
    for arg in args:
        if arg == "--":
            return
        if arg.split("=", 1)[0] in PASSWORD_OPTIONS:
            raise UsageError(T("Heslo sa nikdy nezadáva ako argument príkazu (bolo by vidno v zozname procesov a v histórii shellu). "
                               "Napíšte ho na výzvu, alebo ho pošlite na stdin s --password-stdin."))


def read_password(from_stdin: bool, confirm: bool) -> str:
    """Z prvého riadku stdin (--password-stdin), inak na výzvu bez ozveny (pri `confirm` dvakrát, hesla sa musia zhodovať)."""
    if from_stdin:
        line = sys.stdin.readline()
        if not line:
            raise UsageError(T("--password-stdin: na vstupe nie je heslo."))
        return line.rstrip("\r\n")
    if not is_terminal(sys.stdin):
        raise UsageError(T("Heslo sa tu nedá opýtať (vstup nie je terminál). Pošlite ho na stdin s --password-stdin."))
    try:
        first = getpass.getpass(T("Heslo: "))
        if confirm and getpass.getpass(T("Heslo znova: ")) != first:
            raise UsageError(T("Heslá sa nezhodujú."))
    except (EOFError, KeyboardInterrupt) as stop:
        if isinstance(stop, KeyboardInterrupt):
            raise
        raise UsageError(T("--password-stdin: na vstupe nie je heslo.")) from stop
    return first


def local_file(command: str, target: str) -> str:
    """Súbor z príkazu: len na tomto počítači (nie server:/cesta); +obľúbená sa rozbalí; absolútna cesta."""
    resolved = Favorites.resolve(target)
    if is_remote(resolved):
        raise UsageError(T("%s: len súbory na tomto počítači (%s je na serveri).") % (command, target))
    return os.path.abspath(os.path.expanduser(resolved))


def result_lines(command: str, results: list[dict], as_json: bool) -> int:
    """Výsledky po súboroch: vytvorené cesty na stdout (jedna na riadok), chyby na stderr; --json jeden objekt."""
    failed = [r for r in results if not r.get("ok")]
    if as_json:
        print(json.dumps({"command": command, "results": results}, ensure_ascii=False))
    for item in results:
        if item.get("ok"):
            if not as_json:
                for path in item.get("created", []):
                    print(safe(path))
                if item.get("note"):
                    Out().line("! " + safe(item["note"]), "warn")
        else:
            fail(safe(item.get("error") or T("zlyhalo")))
    return EXIT_FAILED if failed else EXIT_OK


def cmd_pdf(args: list[str]) -> int:
    old = terminate_as_interrupt()   # SIGTERM a SIGHUP ako Ctrl+C: nástroj sa zabije, pracovné priečinky a súbor s heslom sa zmažú
    try:
        return cmd_pdf_main(args)
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    finally:
        restore_signals(old)


def cmd_pdf_main(args: list[str]) -> int:
    refuse_password_arguments(args)
    if args[:1] in (["--help"], ["-h"], ["help"]) or (args and args[0] in PDF_ACTIONS and {"--help", "-h"} & set(args[1:])):
        print(help_text("pdf"))
        return EXIT_OK
    if not args or args[0] not in PDF_ACTIONS:
        raise UsageError(T("Použitie: rscc pdf info|split|pages|rotate|compress|lock|unlock SÚBOR… (pomoc: rscc pdf --help)"))
    action = args[0]
    valued = {"pages": ("--pages",), "rotate": ("--angle", "--pages"), "compress": ("--quality",)}.get(action, ())
    flags = {"--json", "--help", "-h"} | ({"--yes", "-y"} if action == "split" else set()) \
        | ({"--password-stdin"} if action in ("lock", "unlock") else set())
    positional, options = parse("pdf " + action, args[1:], flags, valued=valued)
    if not positional:
        raise UsageError(T("Použitie: rscc pdf %s SÚBOR… (pomoc: rscc pdf --help)") % action)
    pages = (options.get("--pages") or [""])[-1]
    angle = (options.get("--angle") or [""])[-1]
    quality = (options.get("--quality") or ["medium"])[-1]
    if action == "pages" and not pages.strip():
        raise UsageError(T("pdf pages: chýba --pages (napríklad --pages 1-3,7)."))
    if action == "rotate" and angle not in PDF_ANGLES:
        raise UsageError(T("pdf rotate: chýba --angle 90, 180 alebo 270."))
    if action == "compress" and quality not in PDF_QUALITIES:
        raise UsageError(T("pdf compress: --quality môže byť small, medium alebo print."))
    paths = [local_file("pdf", p) for p in positional]
    engine = pdf_engine()
    missing = next((p for p in paths if not os.path.isfile(p)), None)
    if missing is not None:
        fail(T("%s: neexistuje") % missing)
        return EXIT_FAILED
    problem = engine.pdf_tools_problem()
    if problem:
        fail(problem)
        return EXIT_FAILED
    as_json = bool(options.get("--json"))
    password = ""
    if action in ("lock", "unlock"):
        password = read_password(bool(options.get("--password-stdin")), confirm=action == "lock")
    if action == "split":
        lines = engine.pdf_split_warnings(paths)
        if lines and not (options.get("--yes") or options.get("-y")):
            if not is_terminal(sys.stdin):
                fail(T("pdf split: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes."))
                return EXIT_USAGE
            print("\n".join(safe(line) for line in lines))
            try:
                answer = input(T("Pokračovať? [a/N] "))
            except EOFError:
                answer = ""
            if not yes(answer):
                print(T("Zrušené."))
                return EXIT_FAILED
    results: list[dict] = []
    for path in paths:
        try:
            if action == "info":
                results.append({"file": path, "ok": True, **engine.pdf_info(path)})
                continue
            if action == "split":
                made = engine.pdf_split([path])
            elif action == "pages":
                made = engine.pdf_extract([path], pages)
            elif action == "rotate":
                made = engine.pdf_rotate([path], int(angle), pages)
            elif action == "compress":
                made = engine.pdf_compress([path], quality)
            elif action == "lock":
                made = engine.pdf_lock([path], password)
            else:
                made = engine.pdf_unlock([path], password)
        except (RuntimeError, OSError) as error:
            results.append({"file": path, "ok": False, "error": str(error)})
            continue
        except Exception:   # noqa: BLE001 – text cudzej výnimky (aj argv, heslo) sa nikdy nezobrazí
            results.append({"file": path, "ok": False, "error": engine._pdf_error_text(path)})
            continue
        item = {"file": path, "ok": True, "created": made}
        if action == "compress" and engine.ghostscript_tool():
            item["note"] = engine.ghostscript_note(engine.ghostscript_tool())
        results.append(item)
    if action == "info":
        if as_json:
            print(json.dumps({"command": "pdf info", "results": results}, ensure_ascii=False))
            return EXIT_OK
        for item in results:
            if item["ok"]:
                state = T("zamknuté heslom") if item["encrypted"] else T("strán: %d") % item["pages"]
                print(f"{safe(os.path.basename(item['file']))}  {state}  {human_size(item['size'])}")
        return result_lines("pdf info", [r for r in results if not r["ok"]], False)
    return result_lines("pdf " + action, results, as_json)


MKV_EN = {
    "Nepodarilo sa nájsť voľné meno súboru.": "Could not find a free file name.",
    "Ponechajte aspoň jednu stopu.": "Keep at least one track.",
    "Zaškrtnite aspoň jedny titulky.": "Tick at least one subtitle track.",
    "mkvmerge nevie prečítať tento súbor.": "mkvmerge cannot read this file.",
    "Súbor nie je Matroska ani WebM.": "The file is not Matroska or WebM.",
    "Súbor má priveľa stôp.": "The file has too many tracks.",
    "V súbore nie je žiadna stopa.": "The file has no tracks.",
    "Hotový súbor sa nepodarilo uložiť: %s. Ostal v priečinku „%s“.": "The finished file could not be saved: %s. It was left in the folder “%s”.",
    "Súbor nie je video, ktoré mkvmerge pozná.": "The file is not a video mkvmerge recognises.",
    "Hotový súbor sa nepodarilo uložiť: %s. Ostal ako „%s“.": "The finished file could not be saved: %s. It was kept as “%s”.",
    "mkvmerge skončil s chybou %d": "mkvmerge ended with error %d",
    "mkvextract skončil s chybou %d": "mkvextract ended with error %d",
    "Na úpravu zvukových stôp a titulkov v súboroch MKV treba MKVToolNix.": "Editing audio tracks and subtitles in MKV files needs MKVToolNix.",
    "MKVToolNix (licencia GPL) appka nepribaľuje, len ho spúšťa.": "The app does not bundle MKVToolNix (GPL licence), it only runs it.",
    "Na disku nie je dosť voľného miesta na uloženie upraveného súboru (treba aspoň %s, voľné je %s).": "There is not enough free space on the disk to save the edited file (at least %s needed, %s free).",
    "Na disku došlo voľné miesto, úprava sa zastavila a čiastočný súbor sa zmazal.": "The disk ran out of free space, the edit was stopped and the partial file was deleted.",
    "by neostala žiadna zvuková stopa": "no audio track would be left", "nič by neostalo": "nothing would be left",
    "nič sa neodstráni": "nothing would be removed",
    "Video": "Video", "Zvuk": "Audio", "Titulky": "Subtitles", "Predvolená": "Default", "vynútená": "forced",
}


def mkv_engine():
    import rsc_mkv
    rsc_mkv.T = T
    rsc_mkv.human_size = human_size
    EN.update(MKV_EN)
    return rsc_mkv


def mkv_tool(name: str) -> str | None:
    """mkvmerge / mkvextract z PATH (vo Windowse len z položiek s plnou cestou) a zo známych miest inštalácie."""
    import rsc_pdf
    forced = os.environ.get("RSC_MKVTOOLNIX")   # len pre testy: hľadá sa výhradne v tomto priečinku
    if forced is not None:
        candidate = os.path.join(forced, name)
        return candidate if os.path.isfile(candidate) and os.access(candidate, os.X_OK) else None
    found = rsc_pdf.which_safe(name)
    if found:
        return found
    if ON_WINDOWS:
        dirs = [os.path.join(os.environ.get(v, ""), *rest) for v, rest in
                (("ProgramFiles", ("MKVToolNix",)), ("ProgramFiles(x86)", ("MKVToolNix",)), ("LOCALAPPDATA", ("Programs", "MKVToolNix")))
                if os.environ.get(v)]
    else:
        dirs = ["/usr/local/bin", "/usr/bin", "/opt/homebrew/bin", "/snap/bin"]
    for folder in dirs:
        candidate = os.path.join(folder, name + (".exe" if ON_WINDOWS else ""))
        if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
            return candidate
    return None


def mkv_missing() -> str:
    command = ("winget install -e --id MoritzBunkus.MKVToolNix" if ON_WINDOWS
               else "brew install mkvtoolnix" if ON_MAC else "sudo apt install mkvtoolnix")
    return (T("Na úpravu zvukových stôp a titulkov v súboroch MKV treba MKVToolNix.") + " "
            + T("MKVToolNix (licencia GPL) appka nepribaľuje, len ho spúšťa.") + "\n"
            + T("Nainštalujete ho príkazom: %s") % command)


def track_ids(text: str, tracks: list[dict]) -> set[int]:
    """„0,2,3“ → čísla stôp; číslo, ktoré v súbore nie je, je chyba."""
    known = {t["id"] for t in tracks}
    chosen: set[int] = set()
    for part in text.split(","):
        part = part.strip()
        if not part.isascii() or not part.isdigit() or int(part) not in known:
            raise RuntimeError(T("Stopa „%s“ v súbore nie je (zoznam: rscc mkv info).") % part)
        chosen.add(int(part))
    return chosen


def tracks_by_language(text: str, kind: str, tracks: list[dict], codes: dict) -> set[int]:
    """„sk,en“ / „all“ / „none“ → čísla stôp daného druhu. Jazyk, ktorý v súbore nie je, je chyba (nikdy ticho nezahodí všetko)."""
    of_kind = [t for t in tracks if t["type"] == kind]
    words = [w.strip().lower() for w in text.split(",") if w.strip()]
    if words == ["all"]:
        return {t["id"] for t in of_kind}
    if words == ["none"] or not words:
        return set()
    chosen: set[int] = set()
    for word in words:
        code = codes.get(word, word)
        found = [t["id"] for t in of_kind if t["lang"] == code]
        if not found:
            raise RuntimeError(T("V súbore nie je stopa s jazykom „%s“ (zoznam: rscc mkv info).") % word)
        chosen.update(found)
    return chosen


def mkv_run(function):
    """Beh v pozadí s priebehom; Ctrl+C zruší prácu mkvmerge a počká, kým sa upracú čiastočné súbory."""
    import rsc_mkv
    cancel = rsc_mkv.Cancel()
    box: dict = {}
    out = Out()
    # Čaká sa na udalosť, nie na Thread.join: ten v Pythone do 3.12 po prerušení (Ctrl+C, SIGTERM) označí bežiace vlákno za
    # skončené, takže by proces skončil skôr, než sa zastaví mkvmerge a zmaže pracovný priečinok.
    finished = threading.Event()

    def progress(percent: int) -> None:
        if out.tty:
            out.status(f"{percent} %")

    def work() -> None:
        try:
            box["result"] = function(progress, cancel)
        except BaseException as error:  # noqa: BLE001 – ohlási sa ako chyba súboru
            box["error"] = error
        finally:
            finished.set()
    worker = threading.Thread(target=work, daemon=True)
    try:
        worker.start()
        while not finished.wait(0.2):
            pass
    except KeyboardInterrupt:   # Ctrl+C, SIGTERM, SIGHUP (terminate_as_interrupt)
        cancel.set()
        for limit in (15, 10, 10):
            try:   # ďalší signál počas upratovania: nástroj sa zabije hneď (celá skupina), pracovný priečinok sa aj tak zmaže
                finished.wait(limit)
                break
            except KeyboardInterrupt:
                cancel.kill()
        out.end_live()
        raise
    out.end_live()
    if "error" in box:
        raise box["error"]
    return box["result"]


def cmd_mkv(args: list[str]) -> int:
    old = terminate_as_interrupt()   # SIGTERM a SIGHUP ako Ctrl+C: mkvmerge (vlastná skupina procesov) sa zastaví, čiastočné súbory sa zmažú
    try:
        return cmd_mkv_main(args)
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    finally:
        restore_signals(old)


def cmd_mkv_main(args: list[str]) -> int:
    if args[:1] in (["--help"], ["-h"], ["help"]) or (args and args[0] in ("info", "keep", "subs") and {"--help", "-h"} & set(args[1:])):
        print(help_text("mkv"))
        return EXIT_OK
    if not args or args[0] not in ("info", "keep", "subs"):
        raise UsageError(T("Použitie: rscc mkv info|keep|subs SÚBOR… (pomoc: rscc mkv --help)"))
    action = args[0]
    valued = {"keep": ("--audio", "--subs", "--tracks", "--default"), "subs": ("--lang", "--tracks")}.get(action, ())
    positional, options = parse("mkv " + action, args[1:], {"--json", "--help", "-h"}, valued=valued)
    if not positional:
        raise UsageError(T("Použitie: rscc mkv %s SÚBOR… (pomoc: rscc mkv --help)") % action)
    last = lambda name: (options.get(name) or [None])[-1]  # noqa: E731
    if action == "keep":
        if last("--tracks") is not None and (last("--audio") is not None or last("--subs") is not None):
            raise UsageError(T("mkv keep: --tracks sa nedá spojiť s --audio ani --subs."))
        if last("--tracks") is None and last("--audio") is None and last("--subs") is None:
            raise UsageError(T("mkv keep: povedzte, čo ponechať (--audio, --subs alebo --tracks)."))
    if action == "subs" and last("--tracks") is not None and last("--lang") is not None:
        raise UsageError(T("mkv subs: --tracks sa nedá spojiť s --lang."))
    paths = [local_file("mkv", p) for p in positional]
    mkv = mkv_engine()
    missing = next((p for p in paths if not os.path.isfile(p)), None)
    if missing is not None:
        fail(T("%s: neexistuje") % missing)
        return EXIT_FAILED
    merge = mkv_tool("mkvmerge")
    extract = mkv_tool("mkvextract") if action == "subs" else None
    if not merge or (action == "subs" and not extract):
        fail(mkv_missing())
        return EXIT_FAILED
    as_json = bool(options.get("--json"))
    results: list[dict] = []
    for path in paths:
        try:
            tracks = mkv.load_tracks(merge, path)
            if action == "info":
                results.append({"file": path, "ok": True, "tracks": tracks})
                continue
            if action == "keep":
                if last("--tracks") is not None:
                    keep = track_ids(last("--tracks"), tracks)
                else:
                    keep = {t["id"] for t in tracks if t["type"] == "video"}
                    keep |= tracks_by_language(last("--audio") or "all", "audio", tracks, mkv.CODE2) if last("--audio") is not None \
                        else {t["id"] for t in tracks if t["type"] == "audio"}
                    keep |= tracks_by_language(last("--subs") or "all", "subtitles", tracks, mkv.CODE2) if last("--subs") is not None \
                        else {t["id"] for t in tracks if t["type"] == "subtitles"}
                if keep >= {t["id"] for t in tracks}:
                    raise RuntimeError(T("„%s“: všetky stopy sa ponechávajú, nie je čo odstrániť.") % os.path.basename(path))
                defaults = track_ids(last("--default"), tracks) & keep if last("--default") is not None \
                    else {t["id"] for t in tracks if t["default"] and t["id"] in keep}
                if last("--default") is not None and track_ids(last("--default"), tracks) - keep:
                    raise RuntimeError(T("--default: predvolená stopa musí byť medzi ponechanými."))
                done = mkv_run(lambda progress, cancel: mkv.remux(merge, path, tracks, keep, defaults, progress, cancel))
            else:
                if last("--tracks") is not None:
                    chosen = {i for i in track_ids(last("--tracks"), tracks)}
                    if any(t["type"] != "subtitles" for t in tracks if t["id"] in chosen):
                        raise RuntimeError(T("mkv subs: stopa %s nie je titulková.") % ",".join(
                            str(t["id"]) for t in tracks if t["id"] in chosen and t["type"] != "subtitles"))
                elif last("--lang") is not None:
                    chosen = tracks_by_language(last("--lang"), "subtitles", tracks, mkv.CODE2)
                else:
                    chosen = {t["id"] for t in tracks if t["type"] == "subtitles"}
                if not chosen:
                    raise RuntimeError(T("„%s“: nie sú v ňom žiadne titulky na uloženie.") % os.path.basename(path))
                done = mkv_run(lambda progress, cancel: mkv.extract(extract, path, tracks, chosen, progress, cancel))
        except (RuntimeError, OSError, mkv.MkvError) as error:
            results.append({"file": path, "ok": False, "error": str(error)})
            continue
        if done.get("cancelled"):
            results.append({"file": path, "ok": False, "error": T("Zrušené.")})
        elif done.get("ok"):
            results.append({"file": path, "ok": True, "created": done.get("paths", []), "warnings": done.get("warnings", [])})
        else:
            results.append({"file": path, "ok": False, "error": done.get("error") or T("zlyhalo")})
    if action == "info" and not as_json:
        out = Out()
        for item in results:
            if not item["ok"]:
                continue
            if len(results) > 1:
                out.line(safe(os.path.basename(item["file"])) + ":", "bold")
            for t in item["tracks"]:
                kind = {"video": T("Video"), "audio": T("Zvuk"), "subtitles": T("Titulky")}.get(t["type"], t["type"])
                extras = " ".join(x for x in (t["detail"], quoted(t["name"]) if t["name"] else "",
                                              T("Predvolená") if t["default"] else "", T("vynútená") if t["forced"] else "") if x)
                print(safe(f"{t['id']:>3}  {kind:<9} {t['lang']:<4} {t['codec']}" + (f"  {extras}" if extras else "")))
        return result_lines("mkv info", [r for r in results if not r["ok"]], False)
    if not as_json:
        for item in results:
            for warning in item.get("warnings", []):
                Out().line("! " + safe(warning), "warn")
    return result_lines("mkv " + action, results, as_json)


# MARK: - Pomoc -----------------------------------------------------------------------------------

HELP = {
    "sk": {
        "main": """rscc {version} – Rsync Commander v termináli

Použitie:
  rscc copy   ZDROJ… CIEĽ    kopírovať; po prenose overí obsah kontrolnými súčtami
  rscc move   ZDROJ… CIEĽ    presunúť; zdroj sa zmaže až po úspešnom overení
  rscc mirror ZDROJ CIEĽ     zrkadliť: cieľ bude presnou kópiou (čo v zdroji nie je, sa v cieli zmaže)
  rscc verify ZDROJ CIEĽ     len porovnať kontrolnými súčtami, nič nemení
  rscc compare A B           rozdiely medzi dvoma priečinkami
  rscc ls [CESTA…]           výpis priečinka (aj server:/cesta)
  rscc sum SÚBOR…            kontrolné súčty (--sha256, --md5, --sha1, --sha512, --crc32, --check SÚBOR)
  rscc fav                   obľúbené položky z appky
  rscc rm CESTA…             zmazať: do Koša, --permanent natrvalo, --overwrite prepísať a zmazať
  rscc wipe-device …         vymazať USB kľúč, kartu alebo externý disk (prepísať nulami a naformátovať, alebo len naformátovať)
  rscc label-device …        premenovať USB kľúč, kartu alebo externý disk (len meno, súbory ostanú)
  rscc pdf …                 úpravy PDF: rozdeliť, vybrať strany, otočiť, zmenšiť, zamknúť, odomknúť: rscc pdf --help
  rscc mkv …                 zvukové stopy a titulky vo videách MKV: rscc mkv --help
  rscc translate …           preklad súborov offline cez lokálnu Ollamu: rscc translate --help
  rscc cloud …               cloudové úložiská cez rclone (S3, OneDrive, Dropbox, Google Drive, Proton Drive): rscc cloud --help
  rscc tools …               vlastná cesta k pomocnému programu (ffmpeg, qpdf…): rscc tools --help
  rscc transcribe …          prepis reči na text offline cez whisper.cpp: rscc transcribe --help
  rscc cast [--to X] SÚBOR…  poslať video, fotky alebo prezentáciu na TV či projektor (DLNA, Chromecast): rscc cast --help
  rscc pair …                prístup medzi dvoma servermi (prenos server → server): check, setup, forget
  rscc mcp                   nástroje pre aplikácie s AI (Claude …): rscc mcp --help
  rscc ui [ĽAVÝ [PRAVÝ]]     dva panely ako v mc (F5 kopírovať, F6 presunúť, F10 koniec)
  rscc policy                uložené heslá pre celý počítač (zmeniť: sudo rscc policy saved-passwords on|off)

Cesty:
  /miestna/cesta  ~/Foto  C:\\Data      súbory na tomto počítači
  server:/cesta  user@server:/cesta    server cez ssh (port a kľúč sa berú z appky)
  +meno  +meno/podpriečinok             obľúbená položka podľa mena (zoznam: rscc fav)
  ZDROJ s lomkou na konci (Foto/)       prenesie sa obsah priečinka, nie priečinok

Kopíruje sa DO cieľa: rscc copy ~/Foto +zaloha  →  zaloha/Foto

Návratové kódy: 0 hotovo, 1 chyba, 2 našli sa rozdiely, 3 zlé použitie, 4 server nedostupný
alebo prihlásenie zlyhalo, 130 prerušené.
Pomoc k príkazu: rscc PRÍKAZ --help · návod: man rscc""",
        "transfer": """rscc {mode} {sources} CIEĽ [voľby]
{what}

Voľby:
  -n, --dry-run        nanečisto: ukáže, čo by sa stalo, nič nemení
      --no-verify      bez overenia kontrolnými súčtami po prenose
      --contents       preniesť obsah priečinka (ako lomka na konci zdroja)
      --bw MB          limit rýchlosti v MB/s (napr. --bw 10)
      --exclude VZOR   vynechať súbory podľa vzoru (dá sa opakovať), napr. --exclude '*.tmp'
  -u, --update         prepísať v cieli len staršie súbory
      --skip-existing  súbory, ktoré v cieli už sú, nechať tak
  -c, --checksum       porovnávať súbory podľa obsahu, nie podľa veľkosti a času
  -z, --compress       komprimovať pri prenose (pomalá sieť)
      --via-ssh        server bez rsyncu: prenos cez ssh a tar (bez overenia)
      --via-host       server → server: prenos cez tento počítač (nie priamo zo servera na server)
      --rsync-args 'A' ďalšie parametre pre rsync
  -y, --yes            bez otázky (zrkadlenie v skripte alebo v cron-e)
  -q, --quiet          vypísať len chyby
      --json           priebeh po riadkoch v JSON (pre skripty)""",
        "copy": "Skopíruje ZDROJ do priečinka CIEĽ. Zmenené súbory sa prenesú znova, rovnaké sa preskočia.",
        "move": "Presunie ZDROJ do priečinka CIEĽ. Zdroj sa zmaže až po prenose a úspešnom overení.",
        "mirror": "CIEĽ/meno-zdroja bude presnou kópiou ZDROJA: čo tam navyše, sa zmaže. Pýta sa na potvrdenie (v skripte --yes).",
        "verify": "Porovná ZDROJ s CIEĽ/meno-zdroja kontrolnými súčtami. Nič nemení; pri rozdieloch vráti kód 2.",
        "ls": """rscc ls [CESTA…] [-a] [--json]
Vypíše priečinok na tomto počítači alebo na serveri (server:/cesta, +obľúbená).
  -a, --all   aj skryté súbory      --json   výstup v JSON""",
        "compare": """rscc compare A B [-c] [--exclude VZOR] [--json]
Porovná dva priečinky (aj na serveri) a vypíše, čo je len na jednej strane alebo novšie.
  -c, --checksum   porovnať aj obsah rovnako veľkých súborov
Kód 0 = zhodujú sa, 2 = našli sa rozdiely.""",
        "sum": """rscc sum SÚBOR… [--sha256 | --md5 | --sha1 | --sha512 | --crc32]
rscc sum --check SHA256SUMS
Vypíše kontrolné súčty (predvolene SHA-256) vo formáte sha256sum, alebo overí súbory podľa
súboru so súčtami (formát sha256sum aj BSD). Pri nezhode vráti kód 2.""",
        "wipe-device": """rscc wipe-device [ZARIADENIE] [--fs exfat|fat32] [--name MENO] [--method format|overwrite] [-y]
Vymaže CELÝ USB kľúč, pamäťovú kartu alebo externý disk: predvolene prepíše každý sektor nulami (aj voľné miesto
a staré zmazané súbory) a vytvorí jeden oddiel. Bez argumentu vypíše zariadenia, ktoré sa dajú vymazať (USB kľúče,
karty a externé USB disky, nikdy interný disk, systémový disk ani oddiel; na Linuxe a vo Windowse najviac 2 TiB).
      --method M        overwrite (predvolené): prepísať celé zariadenie nulami a naformátovať (pomalé);
                        format: len naformátovať (rýchle; staré dáta sa obnovovacími nástrojmi dajú získať späť)
      --fs exfat|fat32  systém súborov nového oddielu (predvolene exfat; FAT32 vo Windowse len do 32 GB)
      --name MENO       meno oddielu (exFAT najviac 11 znakov, FAT32 11 veľkými písmenami)
  -y, --yes             bez otázky – vtedy sa len vypíše, čo sa maže; bez terminálu je --yes nutné
      --serial SN       pri -y: sériové číslo zariadenia (vypíše ho rscc wipe-device)
      --expect-size B   pri -y namiesto --serial: veľkosť v bajtoch (spolu s --expect-model)
      --expect-model M  pri -y namiesto --serial: model zariadenia (spolu s --expect-size)
Tesne pred zápisom sa overí, že je to stále to isté zariadenie (sériové číslo, veľkosť, model). Ctrl+C zruší,
zariadenie potom ostane nepoužiteľné, kým sa znova nenaformátuje (rscc wipe-device ZARIADENIE --method format).
Na macOS, keď po zrušení čaká na systém, druhé Ctrl+C (o aspoň 2 s neskôr) čakanie ukončí; zariadenie potom ostane nenaformátované.
Bez otázky (-y) treba povedať, ČO sa maže: --serial, alebo --expect-size a --expect-model; inak odmietne (kód 3).
Pred otázkou vypíše celý riadok o zariadení (cesta, sériové číslo, veľkosť, model, oddiely). Ctrl+C pred začiatkom zápisu nič nezmaže.
Poctivo (overwrite): kľúče a karty majú vlastný radič, ktorý časť pamäte skrýva; prepísanie zabráni obnove bežnými
nástrojmi (PhotoRec, Recuva…), nie laboratórnemu čítaniu čipov. Pre citlivé dáta šifrovaný kľúč.
Linux: treba UDisks2 (udisks2, gdbus). Windows: potvrdenie správcu (UAC). macOS: v okne aplikácie.""",
        "label-device": """rscc label-device [ZVÄZOK] [MENO]
Premenuje zväzok USB kľúča, pamäťovej karty alebo externého USB disku. Mení sa LEN meno: žiadne formátovanie, žiadne zmeny
oddielov, súbory ostanú nedotknuté. Bez argumentu vypíše zväzky, ktoré sa dajú premenovať (rovnaké zariadenia ako pri
vymazaní: USB, SD a externé disky, nikdy interný ani systémový disk), a tie, ktoré sa nedajú, s dôvodom.
      --name MENO       nové meno (namiesto druhého argumentu)
ZVÄZOK je id (sdb1, E:, disk4s1), cesta (/dev/sdb1), písmeno jednotky alebo meno zväzku, ak je jednoznačné.
Pravidlá mena: FAT najviac 11 znakov bez diakritiky, veľkými písmenami; exFAT 11 znakov (na macOS 11 bajtov); NTFS 32;
ext2/3/4 16 bajtov; btrfs 255 bajtov; XFS 12 bajtov bez medzier. Meno nikdy nezačína „-“ a nemá lomítka ani riadiace znaky.
Na Linuxe sa zväzok FAT, exFAT, NTFS a XFS na chvíľu odpojí a znova pripojí (prípojný bod sa podľa nového mena zmení);
ak ho niečo používa, premenovanie sa odmietne a nič sa nezmení. Chýbajúci nástroj (dosfstools, exfatprogs, ntfs-3g) sa vypíše.
Vo Windowse sa písmeno jednotky nemení; ak Windows žiada práva správcu, spustite program ako správca.
Tesne pred zápisom sa overí, že je to stále ten istý zväzok. Bez potvrdzovania. Kód 0 = hotovo, 1 = zlyhalo, 3 = zlé použitie, 130 = prerušené (Ctrl+C: premenovanie sa nechá dokončiť, aby zväzok nezostal odpojený).""",
        "translate": """rscc translate SÚBOR… --to JAZYK [voľby]
rscc translate --tracks VIDEO… [--json]
rscc translate --status [--json]
rscc translate --models [--json]
rscc translate --pull MODEL [--yes]
rscc translate --remove MODEL [--yes]
Preklad súborov úplne offline cez Ollamu na tomto počítači (127.0.0.1; text nikam neodíde, modely „v cloude“ sa odmietnu).
Ollamu ani modely appka sama neinštaluje ani nesťahuje: --status povie, či Ollama beží, či je model a čo nainštalovať;
model z katalógu stiahne --pull a zmaže --remove, oboje až po potvrdení. Formáty:
srt, vtt (čísla a časy sa nemenia), txt, md, docx, odt, epub (formátovanie ostáva). Výsledok je nový súbor vedľa originálu
(„zmluva (en).docx“, obsadené meno dostane číslo), originál sa nikdy neprepíše.
Video MKV (mkv, mks, webm): preloží sa jedna TEXTOVÁ stopa titulkov (SRT, ASS/SSA, WebVTT; obrazové PGS a VobSub nie) a výsledok je
„Video.sk.srt“ vedľa videa, ktorý prehrávače načítajú samy (ASS/SSA sa prevedie na SRT: časy a text ostanú, štýly sa zahodia). Video sa len
číta; treba MKVToolNix (mkvmerge, mkvextract). Bez --track sa vezme prvá textová stopa v jazyku --from (inak prvá textová).
PDF a obrázky (png, jpg, tif): preloží sa text dokumentu (textová vrstva cez pypdf alebo pdftotext, sken a obrázok cez tesseract) a výsledok
je TEXTOVÝ súbor „zmluva (en).txt“ so stranami oddelenými riadkom „--- N ---“, nikdy preložené PDF.
  --to JAZYK        cieľový jazyk: kód (sk, en, de, pt-br…) alebo anglický názov (povinné)
  --from JAZYK      zdrojový jazyk (inak sa určí sám)
  --tone formal|informal   oslovenie
  --glossary SÚBOR  slovník výrazov (UTF-8, riadky „zdroj = cieľ“ alebo dva stĺpce s tabulátorom, aj .csv; # komentár, najviac 200 položiek po 100 znakov); posielajú sa len výrazy, ktoré sa v úseku nachádzajú
  --model NÁZOV     model Ollamy (inak najlepší nainštalovaný z odporúčaných: Hy-MT3 1.8B, TranslateGemma 4B, 12B, 27B)
  --track ČÍSLO     video: číslo stopy s titulkami (zoznam: --tracks); inak predvolená
  --tracks          vypíše titulkové stopy videí (textové sa dajú preložiť, obrazové s dôvodom) a skončí
  --status          stav Ollamy a modelov, odporúčanie podľa pamäte RAM a grafickej karty a poznámka ku každému modelu
  --models          modely katalógu: stav (nainštalovaný alebo nie), veľkosť a voľné miesto na disku
  --pull MODEL      stiahne model z katalógu cez lokálnu Ollamu (napr. translategemma:12b); najprv ukáže veľkosť, voľné miesto a podmienky
                    modelu a spýta sa (bez terminálu treba --yes); Ctrl+C sťahovanie preruší
  --remove MODEL    zmaže nainštalovaný model (opýta sa; prídu oň aj iné programy, ktoré používajú Ollamu); kým Ollamu niekto používa, odmietne
  --yes             neopýtať sa (--pull, --remove)
  --no-start-ollama Ollamu nespúšťať ani nezastavovať (predvolene ju appka spustí na čas prekladu a potom zastaví, ak ju nespustil niekto iný)
  --resume          pokračovať v rozpracovanom preklade toho istého súboru do toho istého jazyka (video: tej istej stopy)
  --save-partial    nepreloží nič nové: doterajší preklad uloží ako súbor „zmluva (en, čiastočný).docx“ (slovo „čiastočný“ je v jazyku rozhrania; nepreložené úseky ostanú
                    v pôvodnom jazyku); uložený stav ostáva, takže --resume ďalej funguje
  --json            jeden objekt JSON (pre skripty)
Preklad sa ukladá priebežne (po každej hotovej požiadavke do súkromného priečinka appky), takže po páde či prerušení sa stratí najviac
rozpracovaná požiadavka.
Kód 0 = hotovo, 1 = zlyhalo (aj chýbajúci model), 3 = zlé použitie, 4 = Ollama nebeží, 130 = prerušené (Ctrl+C: nedokončený súbor sa zmaže, rozpracovaný preklad ostane uložený).""",
        "transcribe": """rscc transcribe SÚBOR… [voľby]
rscc transcribe --models [--json]
Prepis reči zo zvuku a videa na text úplne offline cez whisper.cpp (whisper-cli) na tomto počítači; nič sa neposiela na internet.
whisper.cpp ani model appka cez túto príkazovú riadku neinštaluje (modely sa spravujú v Nastavenia → AI → Prepis reči). Iné formáty než
WAV sa prevedú cez ffmpeg. Výsledok je nový súbor vedľa originálu („reč.txt“, obsadené meno dostane číslo), originál sa nikdy neprepíše.
  --model NÁZOV     model: celá cesta k ggml-*.bin alebo skratka nainštalovaného (tiny, small, large-v3-turbo-q5_0…); inak RSC_WHISPER_MODEL,
                    model z Nastavení, alebo najlepší nainštalovaný
  --language KÓD    jazyk reči (sk, en, de…; predvolene auto = rozpoznať)
  --translate       preložiť do angličtiny (vstavaný preklad whisperu, len viacjazyčné modely)
  --format F        výstup: txt (predvolene), srt alebo vtt (titulky s časmi); dá sa opakovať alebo zapísať „txt,srt“
  --resume          pokračovať v rozpracovanom prepise toho istého súboru, modelu a jazyka od konca posledného hotového segmentu
  --save-partial    nič nové neprepisuje: doterajší prepis uloží ako „reč (čiastočný).txt“; uložený stav ostáva, --resume ďalej funguje
  --models          zoznam nainštalovaných modelov a stav whisper-cli, ffmpeg a ffprobe
  --json            jeden objekt JSON (pre skripty)
Prepis sa ukladá priebežne (každý hotový segment do súkromného priečinka appky), takže po páde či prerušení (Ctrl+C) sa stratí najviac
segment, ktorý sa práve rozpoznával; zmena zdrojového súboru uložený prepis zneplatní.
Kód 0 = hotovo, 1 = zlyhalo (aj chýbajúci whisper alebo model), 3 = zlé použitie, 130 = prerušené (rozpracovaný prepis ostane uložený).""",
        "pdf": """rscc pdf info|split|pages|rotate|compress|lock|unlock SÚBOR… [voľby]
Úpravy PDF na tomto počítači, tie isté ako v okne appky. Originál sa nikdy neprepíše: výsledok vznikne vedľa neho
(„zmluva (strany 1-3).pdf“, pri obsadenom mene s číslom). Každý súbor sa spracuje zvlášť; nové súbory sa vypíšu po jednom na riadok.
  info       strany, zamknuté heslom, veľkosť (nič nezapisuje)
  split      každá strana do súboru v novom priečinku „zmluva – strany“ (nad 200 strán alebo pri tesnom mieste sa pýta; v skripte -y)
  pages      vybrané strany do nového PDF: --pages 1-3,7
  rotate     otočiť o --angle 90|180|270 v smere hodín; len vybrané strany s --pages (inak všetky)
  compress   zmenšiť cez Ghostscript: --quality small|medium|print (predvolene medium); keď by výsledok nebol menší, nevznikne nič
  lock       nastaviť heslo na otvorenie (AES-256) → „… (zamknuté).pdf“
  unlock     odomknúť známym heslom → „… (odomknuté).pdf“
      --json   jeden objekt JSON so všetkými výsledkami (pre skripty)
  -y, --yes    split: bez otázky
Heslo sa nikdy nezadáva v príkazovom riadku (bolo by vidno v ps ani v histórii): pri lock sa pýta dvakrát bez ozveny, pri unlock raz;
--password-stdin ho prečíta z prvého riadku stdin (rscc pdf lock --password-stdin f.pdf < heslo.txt).
Zmenšenie treba Ghostscript 10.03.1 alebo novší (Linux: z balíka distribúcie stačí 9.55); ostatné pypdf alebo qpdf.
Kód 0 = všetko hotovo, 1 = niektorý súbor zlyhal, 3 = zlé použitie, 130 = prerušené (Ctrl+C).""",
        "mkv": """rscc mkv info|keep|subs SÚBOR… [voľby]
Zvukové stopy a titulky v súboroch MKV (aj MKA, MKS, WebM) na tomto počítači; treba MKVToolNix (mkvmerge, mkvextract).
Originál sa nikdy neprepíše: nový súbor vznikne vedľa neho („video (upravené).mkv“); po chybe alebo Ctrl+C sa čiastočné súbory zmažú.
  info   zoznam stôp: číslo, druh, jazyk, kodek, názov, predvolená, vynútená (--json: celý zoznam)
  keep   uložiť NOVÝ súbor len s vybranými stopami; video ostáva vždy (okrem výberu cez --tracks)
           --audio sk,en|all|none   ponechať zvuk s týmito jazykmi (bez voľby všetok)
           --subs cs,en|all|none    ponechať titulky s týmito jazykmi (bez voľby všetky)
           --tracks 0,1,4           presný výber čísel stôp (nedá sa spojiť s --audio a --subs)
           --default 1,4            predvolené stopy (inak ostanú tie, čo boli predvolené)
  subs   uložiť titulky zvlášť (.srt, .ass, .sup…): --lang sk,en alebo --tracks 3,4 (bez voľby všetky)
Jazyk sa zadáva 2- alebo 3-písmenovým kódom (sk, slo, en, eng, und…). Jazyk, ktorý v súbore nie je, je chyba – ticho sa nikdy nezahodia všetky stopy.
Kód 0 = hotovo, 1 = súbor zlyhal alebo chýba MKVToolNix, 3 = zlé použitie, 130 = prerušené (Ctrl+C).""",
        "rm": """rscc rm CESTA… [--permanent | --overwrite] [-y]
Zmaže položky na tomto počítači (nie na serveri). Predvolene ich presunie do Koša.
      --permanent   zmazať natrvalo (nedá sa vrátiť)
      --overwrite   prepísať náhodnými dátami a zmazať – bežné záchranné programy súbor neobnovia;
                    spoľahlivé na USB kľúči, karte a pevnom disku, nie na SSD ani sieťovom disku.
                    Odkazy sa nesledujú, súbor s ďalším menom (pevný odkaz) sa neprepíše. Ctrl+C zruší.
  -y, --yes         bez otázky (inak sa pýta; pri --overwrite treba vypočítať malý súčet)""",
        "tools": """rscc tools path [NÁSTROJ CESTA [--accept-shared] | NÁSTROJ --reset] [--json]
Vlastná cesta k pomocnému programu (rovnaká ako „Vybrať cestu…“ v Pomocných nástrojoch appky). Bez nej sa programy hľadajú ako doteraz.
  rscc tools path                    zoznam nastavených ciest (a či platia)
  rscc tools path ffmpeg /opt/x/ffmpeg   použiť tento program (musí mať správne meno, patriť vám alebo správcovi a nesmie byť
                                     zapisovateľný pre iných; neplatná cesta sa neuloží)
  rscc tools path ffmpeg --reset     vrátiť predvolené hľadanie
Nástroje: ffmpeg, ffprobe, mkvmerge, mkvextract, qpdf, gs, pdftotext, pdftoppm, pdfinfo, pdfunite, tesseract, whisper-cli, rclone,
ollama, git, soffice, 7z, bsdtar. Windows: program v priečinku zapisovateľnom aj pre iných (napr. D:\\tools) sa prijme len s --accept-shared.\nNástroj z vlastnej cesty appka neaktualizuje; ak cesta prestane platiť, hľadá sa ako doteraz.""",
        "fav": """rscc fav [--json]
rscc fav add CESTA [--name MENO]
rscc fav remove MENO|CESTA
Obľúbené priečinky a servery – ten istý zoznam ako v okne appky. V príkazoch sa dajú použiť ako +meno.
Na serveri bez okna sa zoznam uloží tam, kde ho okno nájde, keď ho niekto doinštaluje. Heslá sa do obľúbených
nikdy neukladajú.""",
        "cast": """rscc cast [--to NÁZOV|IP] [--transcode] SÚBOR…
rscc cast --list
Pošle video, hudbu, fotky alebo prezentáciu (PDF; PPTX, ODP cez LibreOffice) na televízor alebo projektor v tej istej sieti
(DLNA aj Chromecast), bez kábla. Priečinok sa rozbalí na svoje súbory s médiami (jedna úroveň, podľa mena).
Ovládanie z klávesnice: medzerník pauza · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- hlasitosť · m stlmiť · n/p ďalšie/predošlé
· g skok na čas · s alebo q koniec.
      --list        len vypíše nájdené zariadenia (meno, druh, model, adresa)
      --to X        zariadenie podľa časti mena alebo adresy (inak sa vyberie jediné nájdené, alebo sa opýta)
      --transcode   previesť pre TV (ffmpeg), keď televízor súbor nevie prehrať; inak sa to skúsi samo, ak ho odmietne
Počítač ostane hore, kým sa vysiela; po konci sa server zavrie. Firewall môže pýtať povolenie prichádzajúcich spojení.
Kód 0 = hotovo, 1 = zariadenie sa nenašlo alebo zlyhalo, 3 = zlé použitie, 130 = prerušené (Ctrl+C).""",
        "cast-serve": """rscc cast-serve
Pre appku na macOS: JSON riadky na stdin (požiadavky) a stdout (udalosti). Nepoužíva sa ručne.""",
        "translate-serve": """rscc translate-serve
Pre appku na macOS: JSON riadky na stdin (požiadavky) a stdout (udalosti). Nepoužíva sa ručne.""",
        "cloud-serve": """rscc cloud-serve
Pre appku na macOS: JSON riadky na stdin (požiadavky) a stdout (udalosti). Nepoužíva sa ručne.""",
        "cloud": """rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about
Cloudové úložiská cez rclone (voliteľný nástroj, appka ho nebalí: rclone.org). Appka má vlastnú zašifrovanú konfiguráciu
(heslo k nej je v kľúčenke systému), oddelenú od vášho rclone.conf. Zdroj sa píše MENO:cesta alebo cloud://MENO/cesta
(MENO = zdroj z `rscc cloud list`).
  rscc cloud list [--json]                 nastavené zdroje
  rscc cloud status                        nájdený rclone a jeho verzia
  rscc cloud add s3 MENO --provider AWS|Minio|Wasabi|Cloudflare|DigitalOcean|Ceph|Other --access-key KĽÚČ
                  [--endpoint URL] [--region R] [--secret-stdin]      tajný kľúč sa pýta na výzvu (alebo z stdin)
  rscc cloud add onedrive|dropbox|drive MENO [--client-id X] [--secret-stdin]
                                           client_secret sa potom opýta bez zobrazenia (bez terminálu ho pošlite jedným riadkom na stdin s --secret-stdin); --client-secret Y funguje, ale vidno ho v zozname procesov
                                           prihlásenie v prehliadači (heslo nevidíme; client-id aj secret idú cez rozhranie rclone, nie cez argumenty)
  rscc cloud add protondrive MENO --user ÚČET [--2fa KÓD] [--secret-stdin]     EXPERIMENTÁLNE (rclone ho má v beta verzii)
  rscc cloud remove MENO [--yes]           odstráni zdroj z appky (súbory v cloude ostanú)
  rscc cloud ls MENO:cesta [--json]        výpis priečinka
  rscc cloud copy ZDROJ CIEĽ [--overwrite] [--no-verify] [--json]
                                           jedna strana MENO:cesta (cieľový PRIEČINOK, alebo zdroj), druhá miestna cesta;
                                           po kopírovaní sa porovnajú kontrolné súčty (kde ich služba má; inak len veľkosť, a povie sa to)
  rscc cloud mkdir MENO:cesta | rename MENO:cesta NOVÉ_MENO | delete MENO:cesta [--yes] | about MENO
Google Drive: cez rclone nemusí fungovať (rozhoduje Google a rclone). Na macOS a Windows odporúčame appku Google Drive
(https://www.google.com/drive/download/). Cez rclone použite vlastný client_id a client_secret z Google Cloud Console
(--client-id, secret na výzvu; postup: docs/HOWTO.sk.md). Bez nich sa použije spoločný kľúč rclone, ktorý Google môže odmietnuť.
Heslá sa nikdy nezadávajú ako argument príkazu. Kód 0 = hotovo, 1 = zlyhalo, 2 = po kopírovaní sa súbory nezhodujú, 3 = zlé použitie.""",
        "transcribe-serve": """rscc transcribe-serve
Pre appku na macOS: JSON riadky na stdin (požiadavky) a stdout (udalosti). Nepoužíva sa ručne.""",
        "policy": """rscc policy
rscc policy saved-passwords on|off
Uložené heslá k serverom pre celý počítač. Zmeniť môže len root alebo správca (sudo, vo Windowse terminál
„ako správca“); zapíše sa do /etc/rsync-commander/policy.conf (Windows: %ProgramData%\\Rsync Commander\\policy.conf).
Zakázané: žiadny používateľ si heslo neuloží ani ho nepoužije z peňaženky – pýta sa zakaždým. Už uložené heslá
ostanú v peňaženkách používateľov (nepoužijú sa); zmazať si ich musí každý sám. Cez ssh a bez plochy sa peňaženka
nepoužije nikdy.""",
        "ui": """rscc ui [ĽAVÝ [PRAVÝ]]
Dva panely ako v mc. Bez ciest sa otvoria priečinky z minula. Cesty: miestne, server:/cesta, +meno.
Tab panel, Enter otvoriť, F5 kopírovať, F6 presunúť, F7 nový priečinok, F8 zmazať, F9 ponuka,
F10 koniec, F1 všetky klávesy. Keď terminál F-klávesy neposiela: Esc a číslica (Esc 5 = F5).
rscc ui --default     samotné rscc odteraz otvorí dva panely (v skriptoch a v crone nie;
                      prvé samotné rscc v termináli sa na to raz opýta)
rscc ui --no-default  samotné rscc znova vypíše prehľad príkazov""",
    },
    "en": {
        "main": """rscc {version} – Rsync Commander in the terminal

Usage:
  rscc copy   SOURCE… DEST   copy; verifies the contents with checksums after the transfer
  rscc move   SOURCE… DEST   move; the source is deleted only after a successful verification
  rscc mirror SOURCE DEST    mirror: the destination becomes an exact copy (extra files are deleted)
  rscc verify SOURCE DEST    only compare with checksums, changes nothing
  rscc compare A B           differences between two folders
  rscc ls [PATH…]            list a folder (also server:/path)
  rscc sum FILE…             checksums (--sha256, --md5, --sha1, --sha512, --crc32, --check FILE)
  rscc fav                   favorites from the app
  rscc rm PATH…              delete: to the Trash, --permanent for good, --overwrite overwrite and delete
  rscc wipe-device …         erase a USB stick, card or external disk (overwrite with zeros and format, or just format)
  rscc label-device …        rename a USB stick, card or external disk (name only, files stay)
  rscc pdf …                 PDF edits: split, pick pages, rotate, shrink, lock, unlock: rscc pdf --help
  rscc mkv …                 audio tracks and subtitles in MKV videos: rscc mkv --help
  rscc translate …           translate files offline through local Ollama: rscc translate --help
  rscc cloud …               cloud storage through rclone (S3, OneDrive, Dropbox, Google Drive, Proton Drive): rscc cloud --help
  rscc tools …               own path to a helper program (ffmpeg, qpdf…): rscc tools --help
  rscc transcribe …          speech to text offline through whisper.cpp: rscc transcribe --help
  rscc cast [--to X] FILE…   send a video, photos or a presentation to a TV or projector (DLNA, Chromecast): rscc cast --help
  rscc pair …                access between two servers (server → server transfers): check, setup, forget
  rscc mcp                   tools for AI applications (Claude …): rscc mcp --help
  rscc ui [LEFT [RIGHT]]     two panes like mc (F5 copy, F6 move, F10 quit)
  rscc policy                saved passwords for the whole computer (change: sudo rscc policy saved-passwords on|off)

Paths:
  /local/path  ~/Photos  C:\\Data         files on this computer
  server:/path  user@server:/path      a server over ssh (port and key come from the app)
  +name  +name/subfolder                a favorite by name (list: rscc fav)
  SOURCE with a trailing slash (Photos/) transfers the folder's contents, not the folder

Copies INTO the destination: rscc copy ~/Photos +backup  →  backup/Photos

Exit codes: 0 done, 1 error, 2 differences found, 3 wrong usage, 4 server unreachable or
login failed, 130 interrupted.
Help for a command: rscc COMMAND --help · manual: man rscc""",
        "transfer": """rscc {mode} {sources} DEST [options]
{what}

Options:
  -n, --dry-run        dry run: shows what would happen, changes nothing
      --no-verify      no checksum verification after the transfer
      --contents       transfer the folder's contents (like a trailing slash on the source)
      --bw MB          speed limit in MB/s (e.g. --bw 10)
      --exclude PATTERN skip files matching the pattern (repeatable), e.g. --exclude '*.tmp'
  -u, --update         overwrite only older files in the destination
      --skip-existing  leave files that already exist in the destination alone
  -c, --checksum       compare files by content, not by size and time
  -z, --compress       compress during the transfer (slow network)
      --via-ssh        server without rsync: transfer over ssh and tar (no verification)
      --via-host       server → server: transfer through this computer (not directly from server to server)
      --rsync-args 'A' extra parameters for rsync
  -y, --yes            do not ask (mirroring in a script or cron)
  -q, --quiet          print only errors
      --json           progress as JSON lines (for scripts)""",
        "copy": "Copies SOURCE into the folder DEST. Changed files are transferred again, identical ones are skipped.",
        "move": "Moves SOURCE into the folder DEST. The source is deleted only after the transfer and a successful verification.",
        "mirror": "DEST/source-name becomes an exact copy of SOURCE: anything extra there is deleted. Asks for confirmation (--yes in scripts).",
        "verify": "Compares SOURCE with DEST/source-name using checksums. Changes nothing; returns 2 when there are differences.",
        "ls": """rscc ls [PATH…] [-a] [--json]
Lists a folder on this computer or on a server (server:/path, +favorite).
  -a, --all   include hidden files      --json   JSON output""",
        "compare": """rscc compare A B [-c] [--exclude PATTERN] [--json]
Compares two folders (also on a server) and lists what is only on one side or newer.
  -c, --checksum   also compare the contents of files with the same size
Exit code 0 = they match, 2 = differences found.""",
        "sum": """rscc sum FILE… [--sha256 | --md5 | --sha1 | --sha512 | --crc32]
rscc sum --check SHA256SUMS
Prints checksums (SHA-256 by default) in sha256sum format, or verifies files against a
checksum file (sha256sum or BSD format). Returns 2 when something does not match.""",
        "wipe-device": """rscc wipe-device [DEVICE] [--fs exfat|fat32] [--name NAME] [--method format|overwrite] [-y]
Erases a WHOLE USB stick, memory card or external disk: by default every sector is overwritten with zeros (free
space and old deleted files too) and one partition is created. Without an argument it lists the devices that can
be erased (USB sticks, cards and external USB disks, never an internal disk, a system disk or a partition; on Linux
and Windows at most 2 TiB).
      --method M        overwrite (default): overwrite the whole device with zeros and format (slow);
                        format: only format (fast; old data can be recovered with recovery tools)
      --fs exfat|fat32  file system of the new partition (default exfat; FAT32 on Windows only up to 32 GB)
      --name NAME       partition name (exFAT at most 11 characters, FAT32 11 capital letters)
  -y, --yes             no question – it then only prints what is erased; without a terminal --yes is required
      --serial SN       with -y: serial number of the device (rscc wipe-device prints it)
      --expect-size B   with -y instead of --serial: size in bytes (together with --expect-model)
      --expect-model M  with -y instead of --serial: model of the device (together with --expect-size)
Right before writing it checks that it is still the same device (serial number, size, model). Ctrl+C cancels;
the device then stays unusable until it is formatted again (rscc wipe-device DEVICE --method format).
On macOS, while it waits for the system after a cancel, a second Ctrl+C (at least 2 s later) stops the waiting; the device then stays unformatted.
Without a question (-y) you must say WHAT is erased: --serial, or --expect-size and --expect-model; otherwise it refuses (exit code 3).
Before asking it prints the whole device line (path, serial number, size, model, partitions). Ctrl+C before writing has started erases nothing.
Honestly: sticks and cards have their own controller that hides part of the memory; overwriting stops recovery
with ordinary tools (PhotoRec, Recuva…), not reading the chips in a laboratory. For sensitive data use an encrypted stick.
Linux: needs UDisks2 (udisks2, gdbus). Windows: administrator prompt (UAC). macOS: in the app window.""",
        "label-device": """rscc label-device [VOLUME] [NAME]
Renames the volume of a USB stick, memory card or external USB disk. Only the NAME changes: no formatting, no partition
changes, the files stay untouched. Without an argument it lists the volumes that can be renamed (the same devices as for
erasing: USB, SD and external disks, never an internal or system disk) and the ones that cannot, with the reason.
      --name NAME       the new name (instead of the second argument)
VOLUME is an id (sdb1, E:, disk4s1), a path (/dev/sdb1), a drive letter or the name of the volume if it is unambiguous.
Name rules: FAT at most 11 characters without accents, upper case; exFAT 11 characters (11 bytes on macOS); NTFS 32;
ext2/3/4 16 bytes; btrfs 255 bytes; XFS 12 bytes without spaces. A name never starts with "-" and has no slashes or control characters.
On Linux a FAT, exFAT, NTFS or XFS volume is unmounted for a moment and mounted again (the mount point follows the new name);
if something is using it the rename is refused and nothing changes. A missing tool (dosfstools, exfatprogs, ntfs-3g) is named.
On Windows the drive letter stays; if Windows asks for administrator rights, run the program as administrator.
Right before writing it checks that it is still the same volume. No confirmation. Code 0 = done, 1 = failed, 3 = bad usage, 130 = interrupted (Ctrl+C: the rename is allowed to finish so the volume is not left unmounted).""",
        "translate": """rscc translate FILE… --to LANGUAGE [options]
rscc translate --tracks VIDEO… [--json]
rscc translate --status [--json]
rscc translate --models [--json]
rscc translate --pull MODEL [--yes]
rscc translate --remove MODEL [--yes]
Translates files fully offline through Ollama on this computer (127.0.0.1; the text never leaves it, models "in the cloud" are refused).
The app never installs Ollama or downloads a model by itself: --status tells whether Ollama runs, whether a model is there and what to
install; --pull downloads a model of the catalog and --remove deletes one, both only after you confirm. Formats: srt, vtt (numbers and timings are not changed), txt, md, docx, odt, epub (formatting is kept). The result is a new
file next to the original ("contract (en).docx", a taken name gets a number); the original is never overwritten.
MKV videos (mkv, mks, webm): one TEXT subtitle track is translated (SRT, ASS/SSA, WebVTT; picture subtitles PGS and VobSub are not) and the
result is "Video.sk.srt" next to the video, which players load by themselves (ASS/SSA is converted to SRT: timings and text stay, styles are
dropped). The video is only read; MKVToolNix (mkvmerge, mkvextract) is needed. Without --track the first text track in the --from language
(otherwise the first text track) is taken.
PDFs and images (png, jpg, tif): the text of the document is translated (text layer through pypdf or pdftotext, scans and images through
tesseract) and the result is a TEXT file "contract (en).txt" with the pages separated by a line "--- N ---", never a translated PDF.
  --to LANGUAGE     target language: a code (sk, en, de, pt-br…) or the English name (required)
  --from LANGUAGE   source language (detected automatically otherwise)
  --tone formal|informal   register
  --glossary FILE   glossary of terms (UTF-8, lines “source = target” or two tab-separated columns, or a .csv file; # comments, at most 200 entries of 100 characters); only terms found in a segment are sent
  --model NAME      Ollama model (otherwise the best installed of the recommended: Hy-MT3 1.8B, TranslateGemma 4B, 12B, 27B)
  --track NUMBER    video: the number of the subtitle track (list: --tracks); otherwise the default one
  --tracks          lists the subtitle tracks of videos (text ones can be translated, picture ones with the reason) and exits
  --status          state of Ollama and the models, recommendation by memory (RAM) and graphics card, and a note on each model
  --models          the models of the catalog: state (installed or not), size and free disk space
  --pull MODEL      downloads a catalog model through the local Ollama (e.g. translategemma:12b); first shows the size, the free space and
                    the model's terms and asks (without a terminal --yes is required); Ctrl+C stops the download
  --remove MODEL    deletes an installed model (asks; other programs that use Ollama lose it too); refused while Ollama is in use
  --yes             do not ask (--pull, --remove)
  --no-start-ollama do not start or stop Ollama (by default the app starts it for the time of the translation and stops it afterwards, unless somebody else started it)
  --resume          continue the partial translation of the same file into the same language (video: of the same track)
  --save-partial    translates nothing new: saves what has been translated so far as a file "contract (en, partial).docx" (the word "partial" is in the interface language)
                    (segments not translated yet stay in the original language);
                    the saved state stays, so --resume still works
  --json            one JSON object (for scripts)
The translation is saved continuously (after every finished request, in a private folder of the app), so a crash or an interruption
loses at most the request in flight.
Code 0 = done, 1 = failed (also a missing model), 3 = bad usage, 4 = Ollama is not running, 130 = interrupted (Ctrl+C: the unfinished file is deleted, the partial translation stays saved).""",
        "transcribe": """rscc transcribe FILE… [options]
rscc transcribe --models [--json]
Speech to text from audio and video fully offline through whisper.cpp (whisper-cli) on this computer; nothing is sent to the internet.
This command line neither installs whisper.cpp nor downloads a model (models are managed in Settings → AI → Speech to Text). Formats other
than WAV are converted with ffmpeg. The result is a new file next to the original ("speech.txt", a taken name gets a number); the original is never overwritten.
  --model NAME      model: the full path of a ggml-*.bin or a short name of an installed one (tiny, small, large-v3-turbo-q5_0…); otherwise RSC_WHISPER_MODEL,
                    the model from Settings, or the best installed one
  --language CODE   language of the speech (sk, en, de…; default auto = detect)
  --translate       translate into English (whisper's built-in translation, multilingual models only)
  --format F        output: txt (default), srt or vtt (subtitles with timestamps); repeatable or written as "txt,srt"
  --resume          continue the unfinished transcript of the same file, model and language from the end of the last finished segment
  --save-partial    transcribes nothing new: saves what exists so far as "speech (čiastočný).txt" (the name uses the Slovak word for "partial");
                    the saved state stays, so --resume still works
  --models          list the installed models and the state of whisper-cli, ffmpeg and ffprobe
  --json            one JSON object (for scripts)
The transcript is saved continuously (every finished segment into a private folder of the app), so a crash or an interruption (Ctrl+C)
loses at most the segment being recognized; changing the source file invalidates the saved transcript.
Code 0 = done, 1 = failed (also a missing whisper or model), 3 = bad usage, 130 = interrupted (the unfinished transcript stays saved).""",
        "pdf": """rscc pdf info|split|pages|rotate|compress|lock|unlock FILE… [options]
PDF edits on this computer, the same as in the app window. The original is never overwritten: the result is created next to
it (“contract (pages 1-3).pdf”, with a number when the name is taken). Each file is processed separately; new files are printed one per line.
  info       pages, locked with a password, size (writes nothing)
  split      every page into a file in a new folder “contract – pages” (asks above 200 pages or when space is tight; in a script use -y)
  pages      the chosen pages into a new PDF: --pages 1-3,7
  rotate     rotate clockwise by --angle 90|180|270; only the chosen pages with --pages (otherwise all)
  compress   shrink with Ghostscript: --quality small|medium|print (default medium); nothing is created when the result would not be smaller
  lock       set a password to open (AES-256) → “… (locked).pdf”
  unlock     unlock with the known password → “… (unlocked).pdf”
      --json   one JSON object with all results (for scripts)
  -y, --yes    split: no question
The password is never given on the command line (it would show in ps and in the history): lock asks twice without echo, unlock once;
--password-stdin reads it from the first line of stdin (rscc pdf lock --password-stdin f.pdf < password.txt).
Shrinking needs Ghostscript 10.03.1 or newer (Linux: 9.55 from the distribution package is enough); the rest needs pypdf or qpdf.
Exit code 0 = all done, 1 = some file failed, 3 = bad usage, 130 = interrupted (Ctrl+C).""",
        "mkv": """rscc mkv info|keep|subs FILE… [options]
Audio tracks and subtitles in MKV files (also MKA, MKS, WebM) on this computer; needs MKVToolNix (mkvmerge, mkvextract).
The original is never overwritten: a new file is created next to it (“video (edited).mkv”); after an error or Ctrl+C partial files are deleted.
  info   list of tracks: number, kind, language, codec, name, default, forced (--json: the whole list)
  keep   save a NEW file with only the chosen tracks; video always stays (except with a --tracks choice)
           --audio sk,en|all|none   keep audio in these languages (without the option all)
           --subs cs,en|all|none    keep subtitles in these languages (without the option all)
           --tracks 0,1,4           exact choice of track numbers (cannot be combined with --audio and --subs)
           --default 1,4            default tracks (otherwise the ones that were default stay default)
  subs   save the subtitles separately (.srt, .ass, .sup…): --lang sk,en or --tracks 3,4 (without the option all)
A language is given as a 2- or 3-letter code (sk, slo, en, eng, und…). A language that is not in the file is an error – all tracks are never dropped silently.
Exit code 0 = done, 1 = a file failed or MKVToolNix is missing, 3 = bad usage, 130 = interrupted (Ctrl+C).""",
        "rm": """rscc rm PATH… [--permanent | --overwrite] [-y]
Deletes items on this computer (not on a server). By default they go to the Trash.
      --permanent   delete for good (cannot be undone)
      --overwrite   overwrite with random data and delete – ordinary recovery programs cannot restore the file;
                    reliable on a USB stick, card and hard disk, not on an SSD or a network disk.
                    Links are not followed, a file with another name (hard link) is not overwritten. Ctrl+C cancels.
  -y, --yes         no question (otherwise it asks; --overwrite needs a small sum to be solved)""",
        "tools": """rscc tools path [TOOL PATH [--accept-shared] | TOOL --reset] [--json]
Own path to a helper program (the same as "Choose path…" in the app's Helper Tools). Without it programs are found as before.
  rscc tools path                    list the saved paths (and whether they are valid)
  rscc tools path ffmpeg /opt/x/ffmpeg   use this program (it must have the right name, belong to you or an administrator and
                                     not be writable by others; an invalid path is not saved)
  rscc tools path ffmpeg --reset     back to the default search
Tools: ffmpeg, ffprobe, mkvmerge, mkvextract, qpdf, gs, pdftotext, pdftoppm, pdfinfo, pdfunite, tesseract, whisper-cli, rclone,
ollama, git, soffice, 7z, bsdtar. Windows: a program in a folder that others can write to (e.g. D:\\tools) is accepted only with --accept-shared.\nA tool from an own path is not updated by the app; if the path stops being valid, the normal search is used.""",
        "fav": """rscc fav [--json]
rscc fav add PATH [--name NAME]
rscc fav remove NAME|PATH
Favorite folders and servers – the same list as in the app window. Use them in commands as +name.
On a server without the window the list is stored where the window finds it if it is installed later.
Passwords are never stored in favorites.""",
        "cast": """rscc cast [--to NAME|IP] [--transcode] FILE…
rscc cast --list
Sends a video, music, photos or a presentation (PDF; PPTX, ODP through LibreOffice) to a TV or projector on the same
network (DLNA and Chromecast), without a cable. A folder expands to its media files (one level, sorted by name).
Keys: space pause · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- volume · m mute · n/p next/previous · g jump to a time · s or q stop.
      --list        only list the devices found (name, kind, model, address)
      --to X        the device by part of its name or its address (otherwise the only one found, or it asks)
      --transcode   convert for the TV (ffmpeg) when it cannot play the file; otherwise this is tried once if it refuses it
The computer stays awake while sending; the server closes at the end. The firewall may ask to allow incoming connections.
Code 0 = done, 1 = no device found or it failed, 3 = bad usage, 130 = interrupted (Ctrl+C).""",
        "cast-serve": """rscc cast-serve
For the macOS app: JSON lines on stdin (requests) and stdout (events). Not meant to be run by hand.""",
        "translate-serve": """rscc translate-serve
For the macOS app: JSON lines on stdin (requests) and stdout (events). Not meant to be run by hand.""",
        "cloud-serve": """rscc cloud-serve
For the macOS app: JSON lines on stdin (requests) and stdout (events). Not meant to be run by hand.""",
        "cloud": """rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about
Cloud storage through rclone (an optional tool the app does not bundle: rclone.org). The app has its own encrypted
configuration (its password is in the system keychain), separate from your rclone.conf. A storage is written NAME:path
or cloud://NAME/path (NAME = a storage from `rscc cloud list`).
  rscc cloud list [--json]                 configured storages
  rscc cloud status                        the rclone found and its version
  rscc cloud add s3 NAME --provider AWS|Minio|Wasabi|Cloudflare|DigitalOcean|Ceph|Other --access-key KEY
                  [--endpoint URL] [--region R] [--secret-stdin]      the secret key is asked at the prompt (or read from stdin)
  rscc cloud add onedrive|dropbox|drive NAME [--client-id X] [--secret-stdin]
                                           client_secret is then asked for without echo (without a terminal send it as one line on stdin with --secret-stdin); --client-secret Y works but shows in the process list
                                           browser sign-in (we never see your password; client id and secret go through rclone's interface, not arguments)
  rscc cloud add protondrive NAME --user ACCOUNT [--2fa CODE] [--secret-stdin]     EXPERIMENTAL (rclone has it in beta)
  rscc cloud remove NAME [--yes]           removes the storage from the app (the files in the cloud stay)
  rscc cloud ls NAME:path [--json]         list a folder
  rscc cloud copy SOURCE DEST [--overwrite] [--no-verify] [--json]
                                           one side NAME:path (the destination FOLDER, or the source), the other a local path;
                                           afterwards checksums are compared (where the service has them; otherwise only the size, and it says so)
  rscc cloud mkdir NAME:path | rename NAME:path NEW_NAME | delete NAME:path [--yes] | about NAME
Google Drive: through rclone it may not work (Google and rclone decide). On macOS and Windows we recommend the Google Drive app
(https://www.google.com/drive/download/). With rclone use your own client_id and client_secret from the Google Cloud Console
(--client-id, the secret at the prompt; step by step: docs/HOWTO.md). Without them rclone's shared key is used, which Google may refuse.
Passwords are never given as a command argument. Code 0 = done, 1 = failed, 2 = the files differ after copying, 3 = bad usage.""",
        "transcribe-serve": """rscc transcribe-serve
For the macOS app: JSON lines on stdin (requests) and stdout (events). Not meant to be run by hand.""",
        "policy": """rscc policy
rscc policy saved-passwords on|off
Saved server passwords for the whole computer. Only root or an administrator can change it (sudo, on Windows a
terminal "as administrator"); it is written to /etc/rsync-commander/policy.conf (Windows: %ProgramData%\\Rsync
Commander\\policy.conf). Forbidden: no user saves a password or uses one from a wallet – it is asked every time.
Passwords already saved stay in the users' wallets (not used); each user has to delete them. Over ssh and
without a desktop the wallet is never used.""",
        "ui": """rscc ui [LEFT [RIGHT]]
Two panes like mc. Without paths the folders from last time open. Paths: local, server:/path, +name.
Tab pane, Enter open, F5 copy, F6 move, F7 new folder, F8 delete, F9 menu, F10 quit, F1 all keys.
When the terminal does not send F keys: Esc and a digit (Esc 5 = F5).
rscc ui --default     plain rscc opens the two panes from now on (not in scripts or cron;
                      the first plain rscc in a terminal asks once)
rscc ui --no-default  plain rscc prints the overview of commands again""",
    },
    "fr": {
        "main": """rscc {version} – Rsync Commander dans le terminal

Utilisation :
  rscc copy   SOURCE… DEST   copier ; vérifie le contenu par sommes de contrôle après le transfert
  rscc move   SOURCE… DEST   déplacer ; la source n’est supprimée qu’après une vérification réussie
  rscc mirror SOURCE DEST    miroir : la destination devient une copie exacte (le surplus est supprimé)
  rscc verify SOURCE DEST    comparer seulement par sommes de contrôle, ne modifie rien
  rscc compare A B           différences entre deux dossiers
  rscc ls [CHEMIN…]          lister un dossier (aussi server:/chemin)
  rscc sum FICHIER…          sommes de contrôle (--sha256, --md5, --sha1, --sha512, --crc32, --check FICHIER)
  rscc fav                   favoris de l’app
  rscc rm CHEMIN…            supprimer : vers la Corbeille, --permanent définitivement, --overwrite écraser et supprimer
  rscc wipe-device …         effacer une clé USB, carte mémoire ou un disque externe (écraser avec des zéros et formater, ou seulement formater)
  rscc label-device …        renommer une clé USB, carte mémoire ou un disque externe (seulement le nom, les fichiers restent)
  rscc pdf …                 modifier un PDF : diviser, extraire des pages, pivoter, réduire, verrouiller, déverrouiller : rscc pdf --help
  rscc mkv …                 pistes audio et sous-titres des vidéos MKV : rscc mkv --help
  rscc cloud …               stockage cloud via rclone (S3, OneDrive, Dropbox, Google Drive, Proton Drive) : rscc cloud --help
  rscc tools …               chemin personnalisé d’un programme auxiliaire (ffmpeg, qpdf…) : rscc tools --help
  rscc cast [--to X] FICHIER…  envoyer une vidéo, des photos ou une présentation vers une TV ou un projecteur (DLNA, Chromecast) : rscc cast --help
  rscc mcp                   outils pour les applications d’IA (Claude …) : rscc mcp --help
  rscc ui [GAUCHE [DROIT]]   deux panneaux comme dans mc (F5 copier, F6 déplacer, F10 quitter)
  rscc policy                mots de passe enregistrés pour tout l’ordinateur (modifier : sudo rscc policy saved-passwords on|off)

Chemins :
  /chemin/local  ~/Photos  C:\\Data      fichiers de cet ordinateur
  server:/chemin  user@server:/chemin  un serveur via ssh (port et clé viennent de l’app)
  +nom  +nom/sous-dossier              un favori par son nom (liste : rscc fav)
  SOURCE avec une barre finale (Photos/) transfère le contenu du dossier, pas le dossier

La copie se fait DANS la destination : rscc copy ~/Photos +zaloha  →  zaloha/Photos

Codes de retour : 0 terminé, 1 erreur, 2 différences trouvées, 3 mauvaise utilisation, 4 serveur
inaccessible ou authentification échouée, 130 interrompu.
Aide d’une commande : rscc COMMANDE --help · manuel : man rscc""",
        "transfer": """rscc {mode} {sources} DEST [options]
{what}

Options :
  -n, --dry-run        essai : montre ce qui se passerait, ne modifie rien
      --no-verify      sans vérification par sommes de contrôle après le transfert
      --contents       transférer le contenu du dossier (comme une barre finale sur la source)
      --bw MB          limite de vitesse en Mo/s (p. ex. --bw 10)
      --exclude MOTIF  ignorer les fichiers selon un motif (répétable), p. ex. --exclude '*.tmp'
  -u, --update         écraser dans la destination seulement les fichiers plus anciens
      --skip-existing  laisser tels quels les fichiers déjà présents dans la destination
  -c, --checksum       comparer les fichiers par contenu, pas par taille et date
  -z, --compress       compresser pendant le transfert (réseau lent)
      --via-ssh        serveur sans rsync : transfert via ssh et tar (sans vérification)
      --rsync-args 'A' paramètres supplémentaires pour rsync
  -y, --yes            sans question (miroir dans un script ou cron)
  -q, --quiet          n’afficher que les erreurs
      --json           progression en lignes JSON (pour les scripts)""",
        "copy": "Copie SOURCE dans le dossier DEST. Les fichiers modifiés sont transférés à nouveau, les identiques ignorés.",
        "move": "Déplace SOURCE dans le dossier DEST. La source n’est supprimée qu’après le transfert et une vérification réussie.",
        "mirror": "DEST/nom-de-la-source devient une copie exacte de SOURCE : tout surplus y est supprimé. Demande confirmation (--yes dans un script).",
        "verify": "Compare SOURCE avec DEST/nom-de-la-source par sommes de contrôle. Ne modifie rien ; renvoie le code 2 en cas de différences.",
        "ls": """rscc ls [CHEMIN…] [-a] [--json]
Liste un dossier de cet ordinateur ou d’un serveur (server:/chemin, +favori).
  -a, --all   y compris les fichiers masqués      --json   sortie JSON""",
        "compare": """rscc compare A B [-c] [--exclude MOTIF] [--json]
Compare deux dossiers (aussi sur un serveur) et liste ce qui n’est que d’un côté ou plus récent.
  -c, --checksum   comparer aussi le contenu des fichiers de même taille
Code 0 = identiques, 2 = différences trouvées.""",
        "sum": """rscc sum FICHIER… [--sha256 | --md5 | --sha1 | --sha512 | --crc32]
rscc sum --check SHA256SUMS
Affiche les sommes de contrôle (SHA-256 par défaut) au format sha256sum, ou vérifie des fichiers
d’après un fichier de sommes (format sha256sum ou BSD). Renvoie le code 2 en cas de différence.""",
        "pdf": """rscc pdf info|split|pages|rotate|compress|lock|unlock FICHIER… [options]
Modifications de PDF sur cet ordinateur, les mêmes que dans la fenêtre de l’appli. L’original n’est jamais écrasé : le résultat est créé à côté
(« contrat (pages 1-3).pdf », avec un numéro si le nom est pris). Chaque fichier est traité séparément ; les nouveaux fichiers sont affichés un par ligne.
  info       pages, verrouillé par mot de passe, taille (n’écrit rien)
  split      chaque page dans un fichier d’un nouveau dossier « contrat – pages » (demande au-delà de 200 pages ou si la place est juste ; dans un script -y)
  pages      les pages choisies dans un nouveau PDF : --pages 1-3,7
  rotate     pivoter dans le sens horaire de --angle 90|180|270 ; seulement les pages choisies avec --pages (sinon toutes)
  compress   réduire avec Ghostscript : --quality small|medium|print (medium par défaut) ; rien n’est créé si le résultat n’est pas plus petit
  lock       définir un mot de passe d’ouverture (AES-256) → « … (verrouillé).pdf »
  unlock     déverrouiller avec le mot de passe connu → « … (déverrouillé).pdf »
      --json   un objet JSON avec tous les résultats (pour les scripts)
  -y, --yes    split : sans question
Le mot de passe n’est jamais donné en ligne de commande (il serait visible dans ps et dans l’historique) : lock le demande deux fois sans écho, unlock une fois ;
--password-stdin le lit sur la première ligne de stdin (rscc pdf lock --password-stdin f.pdf < mdp.txt).
La réduction exige Ghostscript 10.03.1 ou plus récent (Linux : 9.55 du paquet de la distribution suffit) ; le reste pypdf ou qpdf.
Code 0 = tout est fait, 1 = un fichier a échoué, 3 = mauvaise utilisation, 130 = interrompu (Ctrl+C).""",
        "mkv": """rscc mkv info|keep|subs FICHIER… [options]
Pistes audio et sous-titres des fichiers MKV (aussi MKA, MKS, WebM) sur cet ordinateur ; nécessite MKVToolNix (mkvmerge, mkvextract).
L’original n’est jamais écrasé : un nouveau fichier est créé à côté (« vidéo (modifié).mkv ») ; après une erreur ou Ctrl+C les fichiers partiels sont supprimés.
  info   liste des pistes : numéro, type, langue, codec, nom, par défaut, forcée (--json : toute la liste)
  keep   enregistrer un NOUVEAU fichier avec seulement les pistes choisies ; la vidéo reste toujours (sauf avec --tracks)
           --audio sk,en|all|none   garder l’audio dans ces langues (sans l’option tout)
           --subs cs,en|all|none    garder les sous-titres dans ces langues (sans l’option tous)
           --tracks 0,1,4           choix exact des numéros de pistes (non combinable avec --audio et --subs)
           --default 1,4            pistes par défaut (sinon celles qui l’étaient le restent)
  subs   enregistrer les sous-titres à part (.srt, .ass, .sup…) : --lang sk,en ou --tracks 3,4 (sans l’option tous)
La langue s’indique par un code de 2 ou 3 lettres (sk, slo, en, eng, und…). Une langue absente du fichier est une erreur – toutes les pistes ne sont jamais supprimées en silence.
Code 0 = fait, 1 = un fichier a échoué ou MKVToolNix manque, 3 = mauvaise utilisation, 130 = interrompu (Ctrl+C).""",
        "rm": """rscc rm CHEMIN… [--permanent | --overwrite] [-y]
Supprime des éléments sur cet ordinateur (pas sur un serveur). Par défaut, ils vont à la Corbeille.
      --permanent   supprimer définitivement (irréversible)
      --overwrite   écraser avec des données aléatoires puis supprimer – les logiciels de récupération courants
                    ne restaurent plus le fichier ; fiable sur clé USB, carte et disque dur, pas sur SSD ni disque réseau.
                    Les liens ne sont pas suivis, un fichier ayant un autre nom (lien physique) n’est pas écrasé. Ctrl+C annule.
  -y, --yes         sans question (sinon elle est posée ; --overwrite demande de calculer une petite somme)""",
        "wipe-device": """rscc wipe-device [APPAREIL] [--fs exfat|fat32] [--name NOM] [--method format|overwrite] [-y]
Efface TOUTE une clé USB, une carte mémoire ou un disque externe : par défaut chaque secteur est écrasé avec des zéros
(l’espace libre et les anciens fichiers supprimés aussi) et une seule partition est créée. Sans argument, liste les
appareils qui peuvent être effacés (clés USB, cartes et disques USB externes, jamais un disque interne, un disque
système ou une partition ; sous Linux et Windows 2 Tio au maximum).
      --method M        overwrite (par défaut) : écraser tout l’appareil avec des zéros et formater (lent) ;
                        format : seulement formater (rapide ; les anciennes données restent récupérables avec des outils de récupération)
      --fs exfat|fat32  système de fichiers de la nouvelle partition (exfat par défaut ; FAT32 sous Windows jusqu’à 32 Go seulement)
      --name NOM        nom de la partition (exFAT 11 caractères au maximum, FAT32 11 majuscules)
  -y, --yes             sans question – affiche alors seulement ce qui est effacé ; sans terminal, --yes est obligatoire
      --serial SN       avec -y : numéro de série de l’appareil (affiché par rscc wipe-device)
      --expect-size B   avec -y à la place de --serial : taille en octets (avec --expect-model)
      --expect-model M  avec -y à la place de --serial : modèle de l’appareil (avec --expect-size)
Juste avant l’écriture, il est vérifié que c’est toujours le même appareil (numéro de série, taille, modèle). Ctrl+C annule ;
l’appareil reste alors inutilisable jusqu’à un nouveau formatage (rscc wipe-device APPAREIL --method format).
Sous macOS, pendant l’attente du système après une annulation, un second Ctrl+C (au moins 2 s plus tard) arrête l’attente ; l’appareil reste alors non formaté.
Sans question (-y), il faut dire CE QUI est effacé : --serial, ou --expect-size et --expect-model ; sinon refus (code 3).
Avant de demander, la ligne complète de l’appareil est affichée (chemin, numéro de série, taille, modèle, partitions). Ctrl+C avant le début de l’écriture n’efface rien.
En toute honnêteté : les clés et les cartes ont leur propre contrôleur qui masque une partie de la mémoire ; l’écrasement empêche
la récupération avec les outils courants (PhotoRec, Recuva…), pas la lecture des puces en laboratoire. Pour des données sensibles, utilisez une clé chiffrée.
Linux : UDisks2 requis (udisks2, gdbus). Windows : autorisation de l’administrateur (UAC). macOS : dans la fenêtre de l’app.""",
        "label-device": """rscc label-device [VOLUME] [NOM]
Renomme le volume d’une clé USB, d’une carte mémoire ou d’un disque USB externe. Seul le NOM change : pas de formatage, pas de
changement de partitions, les fichiers restent intacts. Sans argument, liste les volumes qui peuvent être renommés (les mêmes
appareils que pour l’effacement : USB, SD et disques externes, jamais un disque interne ou système) et ceux qui ne le peuvent pas, avec la raison.
      --name NOM        le nouveau nom (au lieu du deuxième argument)
VOLUME est un identifiant (sdb1, E:, disk4s1), un chemin (/dev/sdb1), une lettre de lecteur ou le nom du volume s’il est unique.
Règles : FAT 11 caractères au maximum sans accents, en majuscules ; exFAT 11 caractères (11 octets sur macOS) ; NTFS 32 ;
ext2/3/4 16 octets ; btrfs 255 octets ; XFS 12 octets sans espaces. Un nom ne commence jamais par « - » et n’a ni barre oblique ni caractère de contrôle.
Sous Linux, un volume FAT, exFAT, NTFS ou XFS est démonté un instant puis remonté (le point de montage suit le nouveau nom) ;
s’il est utilisé, le renommage est refusé et rien ne change. Un outil manquant (dosfstools, exfatprogs, ntfs-3g) est nommé.
Sous Windows la lettre de lecteur reste ; si Windows demande les droits d’administrateur, lancez le programme en administrateur.
Juste avant l’écriture, il vérifie que c’est toujours le même volume. Sans confirmation. Code 0 = fait, 1 = échec, 3 = mauvais usage, 130 = interrompu (Ctrl+C : le renommage est mené à terme pour que le volume ne reste pas démonté).""",
        "fav": """rscc fav [--json]
rscc fav add CHEMIN [--name NOM]
rscc fav remove NOM|CHEMIN
Dossiers et serveurs favoris – la même liste que dans la fenêtre de l’app. Dans les commandes, on les utilise avec +nom.
Sur un serveur sans fenêtre, la liste est enregistrée là où la fenêtre la trouvera si elle est installée plus tard. Les mots
de passe ne sont jamais enregistrés dans les favoris.""",
        "cast": """rscc cast [--to NOM|IP] [--transcode] FICHIER…
rscc cast --list
Envoie une vidéo, de la musique, des photos ou une présentation (PDF ; PPTX, ODP via LibreOffice) vers un téléviseur ou un
projecteur du même réseau (DLNA et Chromecast), sans câble. Un dossier est remplacé par ses fichiers multimédias (un seul
niveau, triés par nom).
Touches : espace pause · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- volume · m muet · n/p suivant/précédent · g aller à un instant · s ou q arrêt.
      --list        affiche seulement les appareils trouvés (nom, type, modèle, adresse)
      --to X        l’appareil d’après une partie de son nom ou son adresse (sinon le seul trouvé, ou une question est posée)
      --transcode   convertir pour la TV (ffmpeg) quand elle ne peut pas lire le fichier ; sinon c’est tenté une fois si elle le refuse
L’ordinateur reste éveillé pendant l’envoi ; le serveur se ferme à la fin. Le pare-feu peut demander d’autoriser les connexions entrantes.
Code 0 = fait, 1 = aucun appareil trouvé ou échec, 3 = mauvais usage, 130 = interrompu (Ctrl+C).""",
        "cast-serve": """rscc cast-serve
Pour l’app macOS : lignes JSON sur stdin (requêtes) et stdout (événements). Ne s’utilise pas à la main.""",
        "translate-serve": """rscc translate-serve
Pour l’app macOS : lignes JSON sur stdin (requêtes) et stdout (événements). Ne s’utilise pas à la main.""",
        "cloud": """rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about
Stockage cloud via rclone (outil facultatif que l’app n’embarque pas : rclone.org). L’app a sa propre configuration chiffrée
(son mot de passe est dans le trousseau du système), séparée de votre rclone.conf. Un stockage s’écrit NOM:chemin ou
cloud://NOM/chemin (NOM = un stockage de `rscc cloud list`).
  rscc cloud list [--json]                 stockages configurés
  rscc cloud status                        rclone trouvé et sa version
  rscc cloud add s3 NOM --provider AWS|Minio|Wasabi|Cloudflare|DigitalOcean|Ceph|Other --access-key CLÉ
                  [--endpoint URL] [--region R] [--secret-stdin]      la clé secrète est demandée (ou lue sur stdin)
  rscc cloud add onedrive|dropbox|drive NOM [--client-id X] [--secret-stdin]
                                           client_secret est alors demandé sans écho (sans terminal, envoyez-le sur une ligne via stdin avec --secret-stdin) ; --client-secret Y marche mais se voit dans la liste des processus
                                           connexion dans le navigateur (nous ne voyons jamais votre mot de passe ; client id et secret
                                           passent par l’interface de rclone, pas par les arguments)
  rscc cloud add protondrive NOM --user COMPTE [--2fa CODE] [--secret-stdin]     EXPÉRIMENTAL (rclone l’a en version bêta)
  rscc cloud remove NOM [--yes]            retire le stockage de l’app (les fichiers dans le cloud restent)
  rscc cloud ls NOM:chemin [--json]        liste un dossier
  rscc cloud copy SOURCE DEST [--overwrite] [--no-verify] [--json]
                                           un côté NOM:chemin (le DOSSIER de destination, ou la source), l’autre un chemin local ;
                                           ensuite les sommes de contrôle sont comparées (si le service en a ; sinon seulement la taille, et c’est dit)
  rscc cloud mkdir NOM:chemin | rename NOM:chemin NOUVEAU_NOM | delete NOM:chemin [--yes] | about NOM
Google Drive : via rclone, cela peut ne pas fonctionner (Google et rclone décident). Sous macOS et Windows nous recommandons
l’application Google Drive (https://www.google.com/drive/download/). Avec rclone, utilisez vos propres client_id et client_secret
(--client-id, le secret à l’invite ; voir docs/HOWTO.md). Sans eux, la clé commune de rclone est utilisée et Google peut la refuser.
Les mots de passe ne sont jamais donnés en argument. Code 0 = terminé, 1 = échec, 2 = les fichiers diffèrent après la copie, 3 = mauvaise utilisation.""",
        "transcribe-serve": """rscc transcribe-serve
Pour l’app macOS : lignes JSON sur stdin (requêtes) et stdout (événements). Ne s’utilise pas à la main.""",
        "policy": """rscc policy
rscc policy saved-passwords on|off
Mots de passe de serveur enregistrés pour tout l’ordinateur. Seul root ou un administrateur peut le modifier (sudo, sous
Windows un terminal « en tant qu’administrateur ») ; c’est écrit dans /etc/rsync-commander/policy.conf (Windows :
%ProgramData%\\Rsync Commander\\policy.conf). Interdit : aucun utilisateur n’enregistre de mot de passe ni n’en utilise un
depuis un portefeuille – il est demandé à chaque fois. Les mots de passe déjà enregistrés restent dans les portefeuilles
des utilisateurs (non utilisés) ; chacun doit les supprimer lui-même. Via ssh et sans bureau, le portefeuille n’est jamais
utilisé.""",
        "ui": """rscc ui [GAUCHE [DROIT]]
Deux panneaux comme dans mc. Sans chemins, les dossiers de la dernière fois s’ouvrent.
Chemins : local, server:/chemin, +nom.
Tab panneau, Enter ouvrir, F5 copier, F6 déplacer, F7 nouveau dossier, F8 supprimer, F9 menu,
F10 quitter, F1 toutes les touches. Si le terminal n’envoie pas les touches F : Esc et un chiffre (Esc 5 = F5).
rscc ui --default     rscc seul ouvre désormais les deux panneaux (pas dans les scripts ni cron ;
                      le premier rscc seul dans un terminal pose la question une fois)
rscc ui --no-default  rscc seul affiche de nouveau la liste des commandes""",
    },
    "es": {
        "main": """rscc {version} – Rsync Commander en el terminal

Uso:
  rscc copy   ORIGEN… DESTINO   copiar; verifica el contenido con sumas de comprobación tras la transferencia
  rscc move   ORIGEN… DESTINO   mover; el origen se elimina solo tras una verificación correcta
  rscc mirror ORIGEN DESTINO    reflejar: el destino pasa a ser una copia exacta (lo que sobra se elimina)
  rscc verify ORIGEN DESTINO    solo comparar con sumas de comprobación, no cambia nada
  rscc compare A B              diferencias entre dos carpetas
  rscc ls [RUTA…]               listar una carpeta (también server:/ruta)
  rscc sum ARCHIVO…             sumas de comprobación (--sha256, --md5, --sha1, --sha512, --crc32, --check ARCHIVO)
  rscc fav                      favoritos de la app
  rscc rm RUTA…                 eliminar: a la Papelera, --permanent para siempre, --overwrite sobrescribir y eliminar
  rscc wipe-device …         borrar una memoria USB, tarjeta o disco externo (sobrescribir con ceros y formatear, o solo formatear)
  rscc label-device …        renombrar una memoria USB, tarjeta o disco externo (solo el nombre, los archivos se quedan)
  rscc pdf …                 editar PDF: dividir, extraer páginas, girar, reducir, proteger, desbloquear: rscc pdf --help
  rscc mkv …                 pistas de audio y subtítulos de vídeos MKV: rscc mkv --help
  rscc cloud …               almacenamiento en la nube con rclone (S3, OneDrive, Dropbox, Google Drive, Proton Drive): rscc cloud --help
  rscc tools …               ruta propia de un programa auxiliar (ffmpeg, qpdf…): rscc tools --help
  rscc cast [--to X] ARCHIVO…  enviar un vídeo, fotos o una presentación a una TV o un proyector (DLNA, Chromecast): rscc cast --help
  rscc mcp                      herramientas para aplicaciones de IA (Claude …): rscc mcp --help
  rscc ui [IZQUIERDO [DERECHO]] dos paneles como en mc (F5 copiar, F6 mover, F10 salir)
  rscc policy                   contraseñas guardadas para todo el equipo (cambiar: sudo rscc policy saved-passwords on|off)

Rutas:
  /ruta/local  ~/Fotos  C:\\Data         archivos de este equipo
  server:/ruta  user@server:/ruta      un servidor por ssh (el puerto y la clave vienen de la app)
  +nombre  +nombre/subcarpeta          un favorito por nombre (lista: rscc fav)
  ORIGEN con barra final (Fotos/)      se transfiere el contenido de la carpeta, no la carpeta

Se copia DENTRO del destino: rscc copy ~/Fotos +zaloha  →  zaloha/Fotos

Códigos de salida: 0 hecho, 1 error, 2 se encontraron diferencias, 3 uso incorrecto, 4 servidor
inaccesible o fallo de inicio de sesión, 130 interrumpido.
Ayuda de un comando: rscc COMANDO --help · manual: man rscc""",
        "transfer": """rscc {mode} {sources} DESTINO [opciones]
{what}

Opciones:
  -n, --dry-run        en seco: muestra lo que pasaría, no cambia nada
      --no-verify      sin verificación con sumas de comprobación tras la transferencia
      --contents       transferir el contenido de la carpeta (como una barra final en el origen)
      --bw MB          límite de velocidad en MB/s (p. ej. --bw 10)
      --exclude PATRÓN omitir los archivos que coincidan con el patrón (repetible), p. ej. --exclude '*.tmp'
  -u, --update         sobrescribir en el destino solo los archivos más antiguos
      --skip-existing  dejar tal cual los archivos que ya están en el destino
  -c, --checksum       comparar los archivos por contenido, no por tamaño y fecha
  -z, --compress       comprimir durante la transferencia (red lenta)
      --via-ssh        servidor sin rsync: transferencia por ssh y tar (sin verificación)
      --rsync-args 'A' parámetros adicionales para rsync
  -y, --yes            sin preguntar (reflejar en un script o cron)
  -q, --quiet          mostrar solo los errores
      --json           progreso en líneas JSON (para scripts)""",
        "copy": "Copia ORIGEN en la carpeta DESTINO. Los archivos modificados se transfieren de nuevo; los idénticos se omiten.",
        "move": "Mueve ORIGEN a la carpeta DESTINO. El origen se elimina solo tras la transferencia y una verificación correcta.",
        "mirror": "DESTINO/nombre-del-origen pasa a ser una copia exacta de ORIGEN: lo que sobre allí se elimina. Pide confirmación (--yes en scripts).",
        "verify": "Compara ORIGEN con DESTINO/nombre-del-origen mediante sumas de comprobación. No cambia nada; devuelve el código 2 si hay diferencias.",
        "ls": """rscc ls [RUTA…] [-a] [--json]
Lista una carpeta de este equipo o de un servidor (server:/ruta, +favorito).
  -a, --all   incluir archivos ocultos      --json   salida JSON""",
        "compare": """rscc compare A B [-c] [--exclude PATRÓN] [--json]
Compara dos carpetas (también en un servidor) y lista lo que solo está en un lado o es más reciente.
  -c, --checksum   comparar también el contenido de los archivos del mismo tamaño
Código 0 = coinciden, 2 = se encontraron diferencias.""",
        "sum": """rscc sum ARCHIVO… [--sha256 | --md5 | --sha1 | --sha512 | --crc32]
rscc sum --check SHA256SUMS
Muestra las sumas de comprobación (por defecto SHA-256) en formato sha256sum, o verifica archivos
según un archivo de sumas (formato sha256sum o BSD). Si algo no coincide, devuelve el código 2.""",
        "pdf": """rscc pdf info|split|pages|rotate|compress|lock|unlock ARCHIVO… [opciones]
Ediciones de PDF en este equipo, las mismas que en la ventana de la aplicación. El original nunca se sobrescribe: el resultado se crea a su lado
(«contrato (páginas 1-3).pdf», con un número si el nombre está ocupado). Cada archivo se procesa por separado; los archivos nuevos se imprimen uno por línea.
  info       páginas, protegido con contraseña, tamaño (no escribe nada)
  split      cada página en un archivo de una carpeta nueva «contrato – páginas» (pregunta con más de 200 páginas o poco espacio; en un script -y)
  pages      las páginas elegidas en un PDF nuevo: --pages 1-3,7
  rotate     girar en sentido horario --angle 90|180|270; solo las páginas elegidas con --pages (si no, todas)
  compress   reducir con Ghostscript: --quality small|medium|print (por defecto medium); no se crea nada si el resultado no es menor
  lock       poner contraseña de apertura (AES-256) → «… (protegido).pdf»
  unlock     desbloquear con la contraseña conocida → «… (desbloqueado).pdf»
      --json   un objeto JSON con todos los resultados (para scripts)
  -y, --yes    split: sin pregunta
La contraseña nunca se da en la línea de órdenes (se vería en ps y en el historial): lock la pide dos veces sin eco, unlock una vez;
--password-stdin la lee de la primera línea de stdin (rscc pdf lock --password-stdin f.pdf < clave.txt).
Reducir requiere Ghostscript 10.03.1 o posterior (Linux: basta el 9.55 del paquete de la distribución); lo demás pypdf o qpdf.
Código 0 = todo hecho, 1 = algún archivo falló, 3 = uso incorrecto, 130 = interrumpido (Ctrl+C).""",
        "mkv": """rscc mkv info|keep|subs ARCHIVO… [opciones]
Pistas de audio y subtítulos de archivos MKV (también MKA, MKS, WebM) en este equipo; requiere MKVToolNix (mkvmerge, mkvextract).
El original nunca se sobrescribe: se crea un archivo nuevo a su lado («vídeo (editado).mkv»); tras un error o Ctrl+C se borran los archivos parciales.
  info   lista de pistas: número, tipo, idioma, códec, nombre, predeterminada, forzada (--json: la lista completa)
  keep   guardar un archivo NUEVO solo con las pistas elegidas; el vídeo siempre se queda (salvo con --tracks)
           --audio sk,en|all|none   conservar el audio en estos idiomas (sin la opción todo)
           --subs cs,en|all|none    conservar los subtítulos en estos idiomas (sin la opción todos)
           --tracks 0,1,4           elección exacta de números de pista (no se combina con --audio ni --subs)
           --default 1,4            pistas predeterminadas (si no, siguen las que ya lo eran)
  subs   guardar los subtítulos aparte (.srt, .ass, .sup…): --lang sk,en o --tracks 3,4 (sin la opción todos)
El idioma se da con un código de 2 o 3 letras (sk, slo, en, eng, und…). Un idioma que no está en el archivo es un error: nunca se descartan todas las pistas en silencio.
Código 0 = hecho, 1 = un archivo falló o falta MKVToolNix, 3 = uso incorrecto, 130 = interrumpido (Ctrl+C).""",
        "rm": """rscc rm RUTA… [--permanent | --overwrite] [-y]
Elimina elementos en este equipo (no en un servidor). Por defecto van a la Papelera.
      --permanent   eliminar para siempre (no se puede deshacer)
      --overwrite   sobrescribir con datos aleatorios y eliminar: los programas de recuperación habituales no restauran
                    el archivo; fiable en memoria USB, tarjeta y disco duro, no en SSD ni en disco de red.
                    No se siguen los enlaces; un archivo con otro nombre (enlace duro) no se sobrescribe. Ctrl+C cancela.
  -y, --yes         sin pregunta (si no, pregunta; --overwrite pide resolver una pequeña suma)""",
        "wipe-device": """rscc wipe-device [DISPOSITIVO] [--fs exfat|fat32] [--name NOMBRE] [--method format|overwrite] [-y]
Borra TODA una memoria USB, tarjeta de memoria o disco externo: por defecto cada sector se sobrescribe con ceros
(también el espacio libre y los archivos borrados antes) y se crea una única partición. Sin argumento, lista los
dispositivos que se pueden borrar (memorias USB, tarjetas y discos USB externos, nunca un disco interno, un disco del
sistema ni una partición; en Linux y Windows como máximo 2 TiB).
      --method M        overwrite (por defecto): sobrescribir todo el dispositivo con ceros y formatear (lento);
                        format: solo formatear (rápido; los datos antiguos se pueden recuperar con herramientas de recuperación)
      --fs exfat|fat32  sistema de archivos de la nueva partición (por defecto exfat; FAT32 en Windows solo hasta 32 GB)
      --name NOMBRE     nombre de la partición (exFAT como máximo 11 caracteres, FAT32 11 mayúsculas)
  -y, --yes             sin pregunta: entonces solo muestra lo que se borra; sin terminal, --yes es obligatorio
      --serial SN       con -y: número de serie del dispositivo (lo muestra rscc wipe-device)
      --expect-size B   con -y en lugar de --serial: tamaño en bytes (junto con --expect-model)
      --expect-model M  con -y en lugar de --serial: modelo del dispositivo (junto con --expect-size)
Justo antes de escribir se comprueba que sigue siendo el mismo dispositivo (número de serie, tamaño, modelo). Ctrl+C cancela;
el dispositivo queda entonces inutilizable hasta que se vuelva a formatear (rscc wipe-device DISPOSITIVO --method format).
En macOS, mientras espera al sistema tras cancelar, un segundo Ctrl+C (al menos 2 s después) detiene la espera; el dispositivo queda entonces sin formatear.
Sin pregunta (-y) hay que indicar QUÉ se borra: --serial, o --expect-size y --expect-model; si no, se rechaza (código 3).
Antes de preguntar muestra la línea completa del dispositivo (ruta, número de serie, tamaño, modelo, particiones). Ctrl+C antes de empezar a escribir no borra nada.
Con honestidad: las memorias y tarjetas tienen su propio controlador, que oculta parte de la memoria; sobrescribir impide la
recuperación con herramientas habituales (PhotoRec, Recuva…), no la lectura de los chips en un laboratorio. Para datos sensibles, use una memoria cifrada.
Linux: hace falta UDisks2 (udisks2, gdbus). Windows: permiso de administrador (UAC). macOS: en la ventana de la aplicación.""",
        "label-device": """rscc label-device [VOLUMEN] [NOMBRE]
Renombra el volumen de una memoria USB, tarjeta de memoria o disco USB externo. Solo cambia el NOMBRE: sin formatear, sin
cambios en las particiones, los archivos quedan intactos. Sin argumento lista los volúmenes que se pueden renombrar (los mismos
dispositivos que para borrar: USB, SD y discos externos, nunca un disco interno o del sistema) y los que no, con el motivo.
      --name NOMBRE    el nuevo nombre (en lugar del segundo argumento)
VOLUMEN es un id (sdb1, E:, disk4s1), una ruta (/dev/sdb1), una letra de unidad o el nombre del volumen si es único.
Reglas: FAT 11 caracteres como máximo sin acentos, en mayúsculas; exFAT 11 caracteres (11 bytes en macOS); NTFS 32;
ext2/3/4 16 bytes; btrfs 255 bytes; XFS 12 bytes sin espacios. Un nombre nunca empieza por «-» y no tiene barras ni caracteres de control.
En Linux un volumen FAT, exFAT, NTFS o XFS se desmonta un momento y se vuelve a montar (el punto de montaje sigue al nuevo nombre);
si algo lo usa, se rechaza el cambio y no cambia nada. Si falta una herramienta (dosfstools, exfatprogs, ntfs-3g) se nombra.
En Windows la letra de unidad no cambia; si Windows pide derechos de administrador, ejecute el programa como administrador.
Justo antes de escribir comprueba que sigue siendo el mismo volumen. Sin confirmación. Código 0 = hecho, 1 = falló, 3 = uso incorrecto, 130 = interrumpido (Ctrl+C: el cambio se deja terminar para que el volumen no quede desmontado).""",
        "fav": """rscc fav [--json]
rscc fav add RUTA [--name NOMBRE]
rscc fav remove NOMBRE|RUTA
Carpetas y servidores favoritos – la misma lista que en la ventana de la app. En los comandos se usan como +nombre.
En un servidor sin ventana la lista se guarda donde la ventana la encuentre si se instala más tarde. Las contraseñas
nunca se guardan en favoritos.""",
        "cast": """rscc cast [--to NOMBRE|IP] [--transcode] ARCHIVO…
rscc cast --list
Envía un vídeo, música, fotos o una presentación (PDF; PPTX, ODP mediante LibreOffice) a un televisor o proyector de la
misma red (DLNA y Chromecast), sin cable. Una carpeta se sustituye por sus archivos multimedia (un solo nivel, por nombre).
Teclas: espacio pausa · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- volumen · m silenciar · n/p siguiente/anterior · g ir a un momento · s o q salir.
      --list        solo muestra los dispositivos encontrados (nombre, tipo, modelo, dirección)
      --to X        el dispositivo según parte de su nombre o su dirección (si no, el único encontrado, o se pregunta)
      --transcode   convertir para la TV (ffmpeg) cuando no puede reproducir el archivo; si no, se intenta una vez si lo rechaza
El ordenador permanece activo mientras se envía; el servidor se cierra al final. El cortafuegos puede pedir permitir las conexiones entrantes.
Código 0 = hecho, 1 = no se encontró dispositivo o falló, 3 = mal uso, 130 = interrumpido (Ctrl+C).""",
        "cast-serve": """rscc cast-serve
Para la app de macOS: líneas JSON en stdin (solicitudes) y stdout (eventos). No se usa a mano.""",
        "translate-serve": """rscc translate-serve
Para la app de macOS: líneas JSON en stdin (solicitudes) y stdout (eventos). No se usa a mano.""",
        "cloud": """rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about
Almacenamiento en la nube con rclone (herramienta opcional que la app no incluye: rclone.org). La app tiene su propia configuración
cifrada (su contraseña está en el llavero del sistema), separada de su rclone.conf. Un almacenamiento se escribe NOMBRE:ruta o
cloud://NOMBRE/ruta (NOMBRE = un almacenamiento de `rscc cloud list`).
  rscc cloud list [--json]                 almacenamientos configurados
  rscc cloud status                        rclone encontrado y su versión
  rscc cloud add s3 NOMBRE --provider AWS|Minio|Wasabi|Cloudflare|DigitalOcean|Ceph|Other --access-key CLAVE
                  [--endpoint URL] [--region R] [--secret-stdin]      la clave secreta se pide (o se lee de stdin)
  rscc cloud add onedrive|dropbox|drive NOMBRE [--client-id X] [--secret-stdin]
                                           client_secret se pide después sin mostrarlo (sin terminal, envíelo en una línea por stdin con --secret-stdin); --client-secret Y funciona, pero se ve en la lista de procesos
                                           inicio de sesión en el navegador (nunca vemos su contraseña; client id y secret
                                           pasan por la interfaz de rclone, no por argumentos)
  rscc cloud add protondrive NOMBRE --user CUENTA [--2fa CÓDIGO] [--secret-stdin]     EXPERIMENTAL (rclone lo tiene en beta)
  rscc cloud remove NOMBRE [--yes]         quita el almacenamiento de la app (los archivos en la nube se conservan)
  rscc cloud ls NOMBRE:ruta [--json]       lista una carpeta
  rscc cloud copy ORIGEN DESTINO [--overwrite] [--no-verify] [--json]
                                           un lado NOMBRE:ruta (la CARPETA de destino, o el origen), el otro una ruta local;
                                           después se comparan las sumas de verificación (si el servicio las tiene; si no, solo el tamaño, y se dice)
  rscc cloud mkdir NOMBRE:ruta | rename NOMBRE:ruta NUEVO_NOMBRE | delete NOMBRE:ruta [--yes] | about NOMBRE
Google Drive: mediante rclone puede no funcionar (lo deciden Google y rclone). En macOS y Windows recomendamos la aplicación
Google Drive (https://www.google.com/drive/download/). Con rclone use su propio client_id y client_secret
(--client-id, el secreto en la pregunta; guía: docs/HOWTO.md). Sin ellos se usa la clave común de rclone, que Google puede rechazar.
Las contraseñas nunca se dan como argumento. Código 0 = hecho, 1 = falló, 2 = los archivos difieren tras copiar, 3 = uso incorrecto.""",
        "transcribe-serve": """rscc transcribe-serve
Para la app de macOS: líneas JSON en stdin (solicitudes) y stdout (eventos). No se usa a mano.""",
        "policy": """rscc policy
rscc policy saved-passwords on|off
Contraseñas de servidor guardadas para todo el equipo. Solo root o un administrador puede cambiarlo (sudo, en Windows un
terminal «como administrador»); se escribe en /etc/rsync-commander/policy.conf (Windows: %ProgramData%\\Rsync
Commander\\policy.conf). Prohibido: ningún usuario guarda una contraseña ni usa una desde un monedero: se pide cada vez.
Las contraseñas ya guardadas permanecen en los monederos de los usuarios (no se usan); cada uno debe eliminarlas él
mismo. Por ssh y sin escritorio, el monedero no se usa nunca.""",
        "ui": """rscc ui [IZQUIERDO [DERECHO]]
Dos paneles como en mc. Sin rutas se abren las carpetas de la vez anterior. Rutas: locales, server:/ruta, +nombre.
Tab panel, Enter abrir, F5 copiar, F6 mover, F7 nueva carpeta, F8 eliminar, F9 menú,
F10 salir, F1 todas las teclas. Si el terminal no envía las teclas F: Esc y un dígito (Esc 5 = F5).
rscc ui --default     rscc solo abre a partir de ahora los dos paneles (no en scripts ni en cron;
                      el primer rscc solo en un terminal lo pregunta una vez)
rscc ui --no-default  rscc solo vuelve a mostrar el resumen de comandos""",
    },
    "cs": {
        "main": """rscc {version} – Rsync Commander v terminálu

Použití:
  rscc copy   ZDROJ… CÍL     kopírovat; po přenosu ověří obsah kontrolními součty
  rscc move   ZDROJ… CÍL     přesunout; zdroj se smaže až po úspěšném ověření
  rscc mirror ZDROJ CÍL      zrcadlit: cíl bude přesnou kopií (co ve zdroji není, se v cíli smaže)
  rscc verify ZDROJ CÍL      jen porovnat kontrolními součty, nic nemění
  rscc compare A B           rozdíly mezi dvěma složkami
  rscc ls [CESTA…]           výpis složky (i server:/cesta)
  rscc sum SOUBOR…           kontrolní součty (--sha256, --md5, --sha1, --sha512, --crc32, --check SOUBOR)
  rscc fav                   oblíbené položky z aplikace
  rscc rm CESTA…             smazat: do Koše, --permanent natrvalo, --overwrite přepsat a smazat
  rscc wipe-device …         vymazat USB flash disk, paměťovou kartu nebo externí disk (přepsat nulami a naformátovat, nebo jen naformátovat)
  rscc label-device …        přejmenovat USB flash disk, paměťovou kartu nebo externí disk (jen název, soubory zůstanou)
  rscc pdf …                 úpravy PDF: rozdělit, vybrat strany, otočit, zmenšit, zamknout, odemknout: rscc pdf --help
  rscc mkv …                 zvukové stopy a titulky ve videích MKV: rscc mkv --help
  rscc cloud …               cloudová úložiště přes rclone (S3, OneDrive, Dropbox, Google Drive, Proton Drive): rscc cloud --help
  rscc tools …               vlastní cesta k pomocnému programu (ffmpeg, qpdf…): rscc tools --help
  rscc cast [--to X] SOUBOR…  poslat video, fotky nebo prezentaci na TV či projektor (DLNA, Chromecast): rscc cast --help
  rscc mcp                   nástroje pro aplikace s AI (Claude …): rscc mcp --help
  rscc ui [LEVÝ [PRAVÝ]]     dva panely jako v mc (F5 kopírovat, F6 přesunout, F10 konec)
  rscc policy                uložená hesla pro celý počítač (změna: sudo rscc policy saved-passwords on|off)

Cesty:
  /místní/cesta  ~/Foto  C:\\Data        soubory na tomto počítači
  server:/cesta  user@server:/cesta    server přes ssh (port a klíč se berou z aplikace)
  +jméno  +jméno/podsložka             oblíbená položka podle jména (seznam: rscc fav)
  ZDROJ s lomítkem na konci (Foto/)    přenese se obsah složky, ne složka

Kopíruje se DO cíle: rscc copy ~/Foto +zaloha  →  zaloha/Foto

Návratové kódy: 0 hotovo, 1 chyba, 2 nalezeny rozdíly, 3 špatné použití, 4 server nedostupný
nebo přihlášení selhalo, 130 přerušeno.
Nápověda k příkazu: rscc PŘÍKAZ --help · návod: man rscc""",
        "transfer": """rscc {mode} {sources} CÍL [volby]
{what}

Volby:
  -n, --dry-run        nanečisto: ukáže, co by se stalo, nic nemění
      --no-verify      bez ověření kontrolními součty po přenosu
      --contents       přenést obsah složky (jako lomítko na konci zdroje)
      --bw MB          limit rychlosti v MB/s (např. --bw 10)
      --exclude VZOR   vynechat soubory podle vzoru (lze opakovat), např. --exclude '*.tmp'
  -u, --update         v cíli přepsat jen starší soubory
      --skip-existing  soubory, které v cíli už jsou, nechat být
  -c, --checksum       porovnávat soubory podle obsahu, ne podle velikosti a času
  -z, --compress       komprimovat při přenosu (pomalá síť)
      --via-ssh        server bez rsyncu: přenos přes ssh a tar (bez ověření)
      --rsync-args 'A' další parametry pro rsync
  -y, --yes            bez dotazu (zrcadlení ve skriptu nebo v cronu)
  -q, --quiet          vypsat jen chyby
      --json           průběh po řádcích v JSON (pro skripty)""",
        "copy": "Zkopíruje ZDROJ do složky CÍL. Změněné soubory se přenesou znovu, stejné se přeskočí.",
        "move": "Přesune ZDROJ do složky CÍL. Zdroj se smaže až po přenosu a úspěšném ověření.",
        "mirror": "CÍL/jméno-zdroje bude přesnou kopií ZDROJE: co tam navíc je, se smaže. Ptá se na potvrzení (ve skriptu --yes).",
        "verify": "Porovná ZDROJ s CÍL/jméno-zdroje kontrolními součty. Nic nemění; při rozdílech vrátí kód 2.",
        "ls": """rscc ls [CESTA…] [-a] [--json]
Vypíše složku na tomto počítači nebo na serveru (server:/cesta, +oblíbená).
  -a, --all   i skryté soubory      --json   výstup v JSON""",
        "compare": """rscc compare A B [-c] [--exclude VZOR] [--json]
Porovná dvě složky (i na serveru) a vypíše, co je jen na jedné straně nebo novější.
  -c, --checksum   porovnat i obsah stejně velkých souborů
Kód 0 = shodují se, 2 = nalezeny rozdíly.""",
        "sum": """rscc sum SOUBOR… [--sha256 | --md5 | --sha1 | --sha512 | --crc32]
rscc sum --check SHA256SUMS
Vypíše kontrolní součty (výchozí je SHA-256) ve formátu sha256sum, nebo ověří soubory podle
souboru se součty (formát sha256sum i BSD). Při neshodě vrátí kód 2.""",
        "pdf": """rscc pdf info|split|pages|rotate|compress|lock|unlock SOUBOR… [volby]
Úpravy PDF na tomto počítači, stejné jako v okně aplikace. Originál se nikdy nepřepíše: výsledek vznikne vedle něj
(„smlouva (strany 1-3).pdf“, při obsazeném názvu s číslem). Každý soubor se zpracuje zvlášť; nové soubory se vypíšou po jednom na řádek.
  info       strany, zamčeno heslem, velikost (nic nezapisuje)
  split      každá strana do souboru v nové složce „smlouva – strany“ (nad 200 stran nebo při těsném místě se ptá; ve skriptu -y)
  pages      vybrané strany do nového PDF: --pages 1-3,7
  rotate     otočit o --angle 90|180|270 po směru hodin; jen vybrané strany s --pages (jinak všechny)
  compress   zmenšit přes Ghostscript: --quality small|medium|print (výchozí medium); když by výsledek nebyl menší, nevznikne nic
  lock       nastavit heslo k otevření (AES-256) → „… (zamčeno).pdf“
  unlock     odemknout známým heslem → „… (odemčeno).pdf“
      --json   jeden objekt JSON se všemi výsledky (pro skripty)
  -y, --yes    split: bez otázky
Heslo se nikdy nezadává v příkazové řádce (bylo by vidět v ps i v historii): lock se ptá dvakrát bez ozvěny, unlock jednou;
--password-stdin ho přečte z prvního řádku stdin (rscc pdf lock --password-stdin f.pdf < heslo.txt).
Zmenšení potřebuje Ghostscript 10.03.1 nebo novější (Linux: z balíčku distribuce stačí 9.55); ostatní pypdf nebo qpdf.
Kód 0 = vše hotovo, 1 = některý soubor selhal, 3 = špatné použití, 130 = přerušeno (Ctrl+C).""",
        "mkv": """rscc mkv info|keep|subs SOUBOR… [volby]
Zvukové stopy a titulky v souborech MKV (i MKA, MKS, WebM) na tomto počítači; potřebuje MKVToolNix (mkvmerge, mkvextract).
Originál se nikdy nepřepíše: nový soubor vznikne vedle něj („video (upraveno).mkv“); po chybě nebo Ctrl+C se částečné soubory smažou.
  info   seznam stop: číslo, druh, jazyk, kodek, název, výchozí, vynucená (--json: celý seznam)
  keep   uložit NOVÝ soubor jen s vybranými stopami; video zůstává vždy (kromě výběru přes --tracks)
           --audio sk,en|all|none   ponechat zvuk v těchto jazycích (bez volby všechen)
           --subs cs,en|all|none    ponechat titulky v těchto jazycích (bez volby všechny)
           --tracks 0,1,4           přesný výběr čísel stop (nelze spojit s --audio a --subs)
           --default 1,4            výchozí stopy (jinak zůstanou ty, které byly výchozí)
  subs   uložit titulky zvlášť (.srt, .ass, .sup…): --lang sk,en nebo --tracks 3,4 (bez volby všechny)
Jazyk se zadává 2- nebo 3písmenným kódem (sk, slo, en, eng, und…). Jazyk, který v souboru není, je chyba – tiše se nikdy nezahodí všechny stopy.
Kód 0 = hotovo, 1 = soubor selhal nebo chybí MKVToolNix, 3 = špatné použití, 130 = přerušeno (Ctrl+C).""",
        "rm": """rscc rm CESTA… [--permanent | --overwrite] [-y]
Smaže položky na tomto počítači (ne na serveru). Výchozí je přesun do Koše.
      --permanent   smazat natrvalo (nedá se vrátit)
      --overwrite   přepsat náhodnými daty a smazat – běžné záchranné programy soubor neobnoví;
                    spolehlivé na USB klíči, kartě a pevném disku, ne na SSD ani síťovém disku.
                    Odkazy se nesledují, soubor s dalším jménem (pevný odkaz) se nepřepíše. Ctrl+C zruší.
  -y, --yes         bez dotazu (jinak se ptá; u --overwrite je třeba spočítat malý součet)""",
        "wipe-device": """rscc wipe-device [ZAŘÍZENÍ] [--fs exfat|fat32] [--name NÁZEV] [--method format|overwrite] [-y]
Vymaže CELÝ USB flash disk, paměťovou kartu nebo externí disk: ve výchozím režimu se každý sektor přepíše nulami (i volné místo
a staré smazané soubory) a vytvoří se jeden oddíl. Bez argumentu vypíše zařízení, která lze vymazat (USB flash disky,
karty a externí USB disky, nikdy interní disk, systémový disk ani oddíl; v Linuxu a Windows nejvýše 2 TiB).
      --method M        overwrite (výchozí): přepsat celé zařízení nulami a naformátovat (pomalé);
                        format: jen naformátovat (rychlé; stará data lze obnovit nástroji pro obnovu)
      --fs exfat|fat32  souborový systém nového oddílu (výchozí exfat; FAT32 ve Windows jen do 32 GB)
      --name NÁZEV      název oddílu (exFAT nejvýše 11 znaků, FAT32 11 velkých písmen)
  -y, --yes             bez otázky – pak se jen vypíše, co se maže; bez terminálu je --yes nutné
      --serial SN       při -y: sériové číslo zařízení (vypíše ho rscc wipe-device)
      --expect-size B   při -y místo --serial: velikost v bajtech (spolu s --expect-model)
      --expect-model M  při -y místo --serial: model zařízení (spolu s --expect-size)
Těsně před zápisem se ověří, že je to stále stejné zařízení (sériové číslo, velikost, model). Ctrl+C zruší,
zařízení pak zůstane nepoužitelné, dokud se znovu nenaformátuje (rscc wipe-device ZAŘÍZENÍ --method format).
V macOS, když po zrušení čeká na systém, druhé Ctrl+C (nejméně o 2 s později) čekání ukončí; zařízení pak zůstane nenaformátované.
Bez otázky (-y) je třeba říct, CO se maže: --serial, nebo --expect-size a --expect-model; jinak odmítne (kód 3).
Před otázkou vypíše celý řádek o zařízení (cesta, sériové číslo, velikost, model, oddíly). Ctrl+C před začátkem zápisu nic nesmaže.
Upřímně: flash disky a karty mají vlastní řadič, který část paměti skrývá; přepsání zabrání obnově běžnými
nástroji (PhotoRec, Recuva…), ne laboratornímu čtení čipů. Pro citlivá data šifrovaný flash disk.
Linux: je třeba UDisks2 (udisks2, gdbus). Windows: potvrzení správce (UAC). macOS: v okně aplikace.""",
        "label-device": """rscc label-device [SVAZEK] [NÁZEV]
Přejmenuje svazek USB flash disku, paměťové karty nebo externího USB disku. Mění se POUZE název: žádné formátování, žádné změny
oddílů, soubory zůstanou nedotčené. Bez argumentu vypíše svazky, které lze přejmenovat (stejná zařízení jako při mazání:
USB, SD a externí disky, nikdy interní ani systémový disk), a ty, které nelze, s důvodem.
      --name NÁZEV     nový název (místo druhého argumentu)
SVAZEK je id (sdb1, E:, disk4s1), cesta (/dev/sdb1), písmeno jednotky nebo název svazku, pokud je jednoznačný.
Pravidla: FAT nejvýše 11 znaků bez diakritiky, velkými písmeny; exFAT 11 znaků (na macOS 11 bajtů); NTFS 32;
ext2/3/4 16 bajtů; btrfs 255 bajtů; XFS 12 bajtů bez mezer. Název nikdy nezačíná „-“ a nemá lomítka ani řídicí znaky.
Na Linuxu se svazek FAT, exFAT, NTFS a XFS na okamžik odpojí a znovu připojí (přípojný bod se změní podle nového názvu);
pokud ho něco používá, přejmenování se odmítne a nic se nezmění. Chybějící nástroj (dosfstools, exfatprogs, ntfs-3g) se vypíše.
Ve Windows písmeno jednotky zůstane; pokud Windows žádá práva správce, spusťte program jako správce.
Těsně před zápisem se ověří, že jde stále o tentýž svazek. Bez potvrzování. Kód 0 = hotovo, 1 = selhalo, 3 = špatné použití, 130 = přerušeno (Ctrl+C: přejmenování se nechá dokončit, aby svazek nezůstal odpojený).""",
        "fav": """rscc fav [--json]
rscc fav add CESTA [--name JMÉNO]
rscc fav remove JMÉNO|CESTA
Oblíbené složky a servery – stejný seznam jako v okně aplikace. V příkazech je lze použít jako +jméno.
Na serveru bez okna se seznam uloží tam, kde ho okno najde, až ho někdo doinstaluje. Hesla se do oblíbených
nikdy neukládají.""",
        "cast": """rscc cast [--to NÁZEV|IP] [--transcode] SOUBOR…
rscc cast --list
Pošle video, hudbu, fotky nebo prezentaci (PDF; PPTX, ODP přes LibreOffice) na televizi nebo projektor ve stejné síti
(DLNA i Chromecast), bez kabelu. Složka se rozbalí na své soubory s médii (jedna úroveň, podle jména).
Ovládání z klávesnice: mezerník pauza · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- hlasitost · m ztlumit · n/p další/předchozí · g skok na čas · s nebo q konec.
      --list        jen vypíše nalezená zařízení (jméno, druh, model, adresa)
      --to X        zařízení podle části jména nebo adresy (jinak se vybere jediné nalezené, nebo se zeptá)
      --transcode   převést pro TV (ffmpeg), když televize soubor neumí přehrát; jinak se to zkusí samo, pokud ho odmítne
Počítač zůstane vzhůru, dokud se vysílá; po skončení se server zavře. Firewall se může zeptat na povolení příchozích spojení.
Kód 0 = hotovo, 1 = zařízení se nenašlo nebo selhalo, 3 = špatné použití, 130 = přerušeno (Ctrl+C).""",
        "cast-serve": """rscc cast-serve
Pro aplikaci na macOS: JSON řádky na stdin (požadavky) a stdout (události). Nepoužívá se ručně.""",
        "translate-serve": """rscc translate-serve
Pro aplikaci na macOS: JSON řádky na stdin (požadavky) a stdout (události). Nepoužívá se ručně.""",
        "cloud": """rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about
Cloudová úložiště přes rclone (volitelný nástroj, který aplikace nebalí: rclone.org). Aplikace má vlastní šifrovanou konfiguraci
(její heslo je v klíčence systému), oddělenou od vašeho rclone.conf. Úložiště se píše JMÉNO:cesta nebo cloud://JMÉNO/cesta
(JMÉNO = úložiště z `rscc cloud list`).
  rscc cloud list [--json]                 nastavená úložiště
  rscc cloud status                        nalezený rclone a jeho verze
  rscc cloud add s3 JMÉNO --provider AWS|Minio|Wasabi|Cloudflare|DigitalOcean|Ceph|Other --access-key KLÍČ
                  [--endpoint URL] [--region R] [--secret-stdin]      tajný klíč se zeptá (nebo čte ze stdin)
  rscc cloud add onedrive|dropbox|drive JMÉNO [--client-id X] [--secret-stdin]
                                           na client_secret se pak zeptá bez zobrazení (bez terminálu ho pošlete jedním řádkem na stdin s --secret-stdin); --client-secret Y funguje, ale je vidět v seznamu procesů
                                           přihlášení v prohlížeči (heslo nikdy nevidíme; client id i secret
                                           jdou přes rozhraní rclone, ne přes argumenty)
  rscc cloud add protondrive JMÉNO --user ÚČET [--2fa KÓD] [--secret-stdin]     EXPERIMENTÁLNÍ (rclone ho má v beta verzi)
  rscc cloud remove JMÉNO [--yes]          odebere úložiště z aplikace (soubory v cloudu zůstanou)
  rscc cloud ls JMÉNO:cesta [--json]       výpis složky
  rscc cloud copy ZDROJ CÍL [--overwrite] [--no-verify] [--json]
                                           jedna strana JMÉNO:cesta (cílová SLOŽKA, nebo zdroj), druhá místní cesta;
                                           po kopírování se porovnají kontrolní součty (kde je služba má; jinak jen velikost, a řekne se to)
  rscc cloud mkdir JMÉNO:cesta | rename JMÉNO:cesta NOVÉ_JMÉNO | delete JMÉNO:cesta [--yes] | about JMÉNO
Google Drive: přes rclone nemusí fungovat (rozhoduje Google a rclone). Na macOS a Windows doporučujeme aplikaci Google Drive
(https://www.google.com/drive/download/). S rclone použijte vlastní client_id a client_secret
(--client-id, secret na výzvu; návod: docs/HOWTO.md). Bez nich se použije sdílený klíč rclone, který Google může odmítnout.
Hesla se nikdy nezadávají jako argument příkazu. Kód 0 = hotovo, 1 = selhalo, 2 = po kopírování se soubory neshodují, 3 = špatné použití.""",
        "transcribe-serve": """rscc transcribe-serve
Pro aplikaci na macOS: JSON řádky na stdin (požadavky) a stdout (události). Nepoužívá se ručně.""",
        "policy": """rscc policy
rscc policy saved-passwords on|off
Uložená hesla k serverům pro celý počítač. Změnit je může jen root nebo správce (sudo, ve Windows terminál „jako
správce“); zapíše se do /etc/rsync-commander/policy.conf (Windows: %ProgramData%\\Rsync Commander\\policy.conf).
Zakázáno: žádný uživatel si heslo neuloží ani ho nepoužije z peněženky – ptá se pokaždé. Už uložená hesla zůstanou
v peněženkách uživatelů (nepoužijí se); smazat si je musí každý sám. Přes ssh a bez plochy se peněženka nepoužije nikdy.""",
        "ui": """rscc ui [LEVÝ [PRAVÝ]]
Dva panely jako v mc. Bez cest se otevřou složky z minula. Cesty: místní, server:/cesta, +jméno.
Tab panel, Enter otevřít, F5 kopírovat, F6 přesunout, F7 nová složka, F8 smazat, F9 nabídka,
F10 konec, F1 všechny klávesy. Když terminál F-klávesy neposílá: Esc a číslice (Esc 5 = F5).
rscc ui --default     samotné rscc od nynějška otevře dva panely (ve skriptech a v cronu ne;
                      první samotné rscc v terminálu se na to jednou zeptá)
rscc ui --no-default  samotné rscc znovu vypíše přehled příkazů""",
    },
    "pl": {
        "main": """rscc {version} – Rsync Commander w terminalu

Użycie:
  rscc copy   ŹRÓDŁO… CEL    kopiuj; po transferze weryfikuje zawartość sumami kontrolnymi
  rscc move   ŹRÓDŁO… CEL    przenieś; źródło jest usuwane dopiero po udanej weryfikacji
  rscc mirror ŹRÓDŁO CEL     lustro: cel stanie się dokładną kopią (czego nie ma w źródle, to w celu się usuwa)
  rscc verify ŹRÓDŁO CEL     tylko porównaj sumami kontrolnymi, niczego nie zmienia
  rscc compare A B           różnice między dwoma folderami
  rscc ls [ŚCIEŻKA…]         lista folderu (także server:/ścieżka)
  rscc sum PLIK…             sumy kontrolne (--sha256, --md5, --sha1, --sha512, --crc32, --check PLIK)
  rscc fav                   ulubione z aplikacji
  rscc rm ŚCIEŻKA…           usuń: do Kosza, --permanent na stałe, --overwrite nadpisz i usuń
  rscc wipe-device …         wymazać pendrive, kartę pamięci lub dysk zewnętrzny (nadpisać zerami i sformatować, albo tylko sformatować)
  rscc label-device …        zmienić nazwę pendrive'a, karty pamięci lub dysku zewnętrznego (tylko nazwa, pliki zostają)
  rscc pdf …                 edycja PDF: podział, wybór stron, obrót, zmniejszanie, blokada, odblokowanie: rscc pdf --help
  rscc mkv …                 ścieżki dźwiękowe i napisy w plikach wideo MKV: rscc mkv --help
  rscc cloud …               magazyny w chmurze przez rclone (S3, OneDrive, Dropbox, Google Drive, Proton Drive): rscc cloud --help
  rscc tools …               własna ścieżka programu pomocniczego (ffmpeg, qpdf…): rscc tools --help
  rscc cast [--to X] PLIK…    wysłać wideo, zdjęcia lub prezentację na telewizor lub projektor (DLNA, Chromecast): rscc cast --help
  rscc mcp                   narzędzia dla aplikacji AI (Claude …): rscc mcp --help
  rscc ui [LEWY [PRAWY]]     dwa panele jak w mc (F5 kopiuj, F6 przenieś, F10 koniec)
  rscc policy                zapisane hasła dla całego komputera (zmiana: sudo rscc policy saved-passwords on|off)

Ścieżki:
  /lokalna/ścieżka  ~/Zdjęcia  C:\\Data   pliki na tym komputerze
  server:/ścieżka  user@server:/ścieżka  serwer przez ssh (port i klucz pochodzą z aplikacji)
  +nazwa  +nazwa/podfolder               ulubiona pozycja według nazwy (lista: rscc fav)
  ŹRÓDŁO z ukośnikiem na końcu (Zdjęcia/)  przesyłana jest zawartość folderu, nie folder

Kopiuje się DO celu: rscc copy ~/Zdjęcia +zaloha  →  zaloha/Zdjęcia

Kody wyjścia: 0 gotowe, 1 błąd, 2 znaleziono różnice, 3 błędne użycie, 4 serwer niedostępny
lub logowanie nie powiodło się, 130 przerwano.
Pomoc do polecenia: rscc POLECENIE --help · instrukcja: man rscc""",
        "transfer": """rscc {mode} {sources} CEL [opcje]
{what}

Opcje:
  -n, --dry-run        próba: pokazuje, co by się stało, niczego nie zmienia
      --no-verify      bez weryfikacji sumami kontrolnymi po transferze
      --contents       prześlij zawartość folderu (jak ukośnik na końcu źródła)
      --bw MB          limit prędkości w MB/s (np. --bw 10)
      --exclude WZORZEC pomiń pliki pasujące do wzorca (można powtarzać), np. --exclude '*.tmp'
  -u, --update         w celu nadpisz tylko starsze pliki
      --skip-existing  pliki, które już są w celu, zostaw w spokoju
  -c, --checksum       porównuj pliki według zawartości, nie według rozmiaru i czasu
  -z, --compress       kompresuj podczas transferu (wolna sieć)
      --via-ssh        serwer bez rsync: transfer przez ssh i tar (bez weryfikacji)
      --rsync-args 'A' dodatkowe parametry dla rsync
  -y, --yes            bez pytania (lustro w skrypcie lub cronie)
  -q, --quiet          wypisz tylko błędy
      --json           postęp w wierszach JSON (dla skryptów)""",
        "copy": "Kopiuje ŹRÓDŁO do folderu CEL. Zmienione pliki są przesyłane ponownie, takie same są pomijane.",
        "move": "Przenosi ŹRÓDŁO do folderu CEL. Źródło jest usuwane dopiero po transferze i udanej weryfikacji.",
        "mirror": "CEL/nazwa-źródła stanie się dokładną kopią ŹRÓDŁA: wszystko, co tam jest nadmiarowe, zostanie usunięte. Pyta o potwierdzenie (w skrypcie --yes).",
        "verify": "Porównuje ŹRÓDŁO z CEL/nazwa-źródła sumami kontrolnymi. Niczego nie zmienia; przy różnicach zwraca kod 2.",
        "ls": """rscc ls [ŚCIEŻKA…] [-a] [--json]
Wypisuje folder na tym komputerze lub na serwerze (server:/ścieżka, +ulubiona).
  -a, --all   także ukryte pliki      --json   wyjście JSON""",
        "compare": """rscc compare A B [-c] [--exclude WZORZEC] [--json]
Porównuje dwa foldery (także na serwerze) i wypisuje, co jest tylko po jednej stronie lub nowsze.
  -c, --checksum   porównaj także zawartość plików o tym samym rozmiarze
Kod 0 = są zgodne, 2 = znaleziono różnice.""",
        "sum": """rscc sum PLIK… [--sha256 | --md5 | --sha1 | --sha512 | --crc32]
rscc sum --check SHA256SUMS
Wypisuje sumy kontrolne (domyślnie SHA-256) w formacie sha256sum albo weryfikuje pliki według
pliku z sumami (format sha256sum i BSD). Przy niezgodności zwraca kod 2.""",
        "pdf": """rscc pdf info|split|pages|rotate|compress|lock|unlock PLIK… [opcje]
Edycja PDF na tym komputerze, taka sama jak w oknie aplikacji. Oryginał nigdy nie jest nadpisywany: wynik powstaje obok niego
(„umowa (strony 1-3).pdf”, z numerem, gdy nazwa jest zajęta). Każdy plik jest przetwarzany osobno; nowe pliki są wypisywane po jednym w wierszu.
  info       strony, zablokowany hasłem, rozmiar (nic nie zapisuje)
  split      każda strona do pliku w nowym folderze „umowa – strony” (powyżej 200 stron lub przy małej ilości miejsca pyta; w skrypcie -y)
  pages      wybrane strony do nowego PDF: --pages 1-3,7
  rotate     obrócić zgodnie z ruchem wskazówek o --angle 90|180|270; tylko wybrane strony z --pages (inaczej wszystkie)
  compress   zmniejszyć przez Ghostscript: --quality small|medium|print (domyślnie medium); gdy wynik nie byłby mniejszy, nic nie powstaje
  lock       ustawić hasło do otwarcia (AES-256) → „… (zablokowane).pdf”
  unlock     odblokować znanym hasłem → „… (odblokowane).pdf”
      --json   jeden obiekt JSON ze wszystkimi wynikami (dla skryptów)
  -y, --yes    split: bez pytania
Hasło nigdy nie jest podawane w wierszu poleceń (byłoby widać w ps i w historii): lock pyta dwa razy bez echa, unlock raz;
--password-stdin czyta je z pierwszego wiersza stdin (rscc pdf lock --password-stdin f.pdf < haslo.txt).
Zmniejszanie wymaga Ghostscript 10.03.1 lub nowszego (Linux: wystarczy 9.55 z pakietu dystrybucji); reszta pypdf lub qpdf.
Kod 0 = wszystko gotowe, 1 = któryś plik się nie udał, 3 = złe użycie, 130 = przerwano (Ctrl+C).""",
        "mkv": """rscc mkv info|keep|subs PLIK… [opcje]
Ścieżki dźwiękowe i napisy w plikach MKV (także MKA, MKS, WebM) na tym komputerze; wymaga MKVToolNix (mkvmerge, mkvextract).
Oryginał nigdy nie jest nadpisywany: nowy plik powstaje obok („wideo (zmieniony).mkv”); po błędzie lub Ctrl+C pliki częściowe są usuwane.
  info   lista ścieżek: numer, rodzaj, język, kodek, nazwa, domyślna, wymuszona (--json: cała lista)
  keep   zapisać NOWY plik tylko z wybranymi ścieżkami; wideo zawsze zostaje (poza wyborem przez --tracks)
           --audio sk,en|all|none   zachować dźwięk w tych językach (bez opcji cały)
           --subs cs,en|all|none    zachować napisy w tych językach (bez opcji wszystkie)
           --tracks 0,1,4           dokładny wybór numerów ścieżek (nie łączy się z --audio i --subs)
           --default 1,4            ścieżki domyślne (inaczej zostają te, które były domyślne)
  subs   zapisać napisy osobno (.srt, .ass, .sup…): --lang sk,en lub --tracks 3,4 (bez opcji wszystkie)
Język podaje się kodem 2- lub 3-literowym (sk, slo, en, eng, und…). Język, którego nie ma w pliku, to błąd – wszystkie ścieżki nigdy nie są usuwane po cichu.
Kod 0 = gotowe, 1 = plik się nie udał lub brak MKVToolNix, 3 = złe użycie, 130 = przerwano (Ctrl+C).""",
        "rm": """rscc rm ŚCIEŻKA… [--permanent | --overwrite] [-y]
Usuwa elementy na tym komputerze (nie na serwerze). Domyślnie trafiają do Kosza.
      --permanent   usuń na stałe (nie da się cofnąć)
      --overwrite   nadpisz losowymi danymi i usuń – zwykłe programy do odzyskiwania nie przywrócą pliku;
                    niezawodne na pendrivie, karcie i dysku twardym, nie na SSD ani dysku sieciowym.
                    Dowiązania nie są śledzone, plik z inną nazwą (dowiązanie twarde) nie jest nadpisywany. Ctrl+C anuluje.
  -y, --yes         bez pytania (inaczej pyta; przy --overwrite trzeba obliczyć małą sumę)""",
        "wipe-device": """rscc wipe-device [URZĄDZENIE] [--fs exfat|fat32] [--name NAZWA] [--method format|overwrite] [-y]
Wymazuje CAŁY pendrive, kartę pamięci lub dysk zewnętrzny: domyślnie każdy sektor zostaje nadpisany zerami (także
wolne miejsce i dawno usunięte pliki) i powstaje jedna partycja. Bez argumentu wypisuje urządzenia, które można
wymazać (pendrive’y, karty i zewnętrzne dyski USB, nigdy dysk wewnętrzny, dysk systemowy ani partycja; w systemach
Linux i Windows najwyżej 2 TiB).
      --method M        overwrite (domyślnie): nadpisać całe urządzenie zerami i sformatować (wolno);
                        format: tylko sformatować (szybko; stare dane można odzyskać narzędziami do odzyskiwania)
      --fs exfat|fat32  system plików nowej partycji (domyślnie exfat; FAT32 w systemie Windows tylko do 32 GB)
      --name NAZWA      nazwa partycji (exFAT najwyżej 11 znaków, FAT32 11 wielkich liter)
  -y, --yes             bez pytania – wtedy tylko wypisuje, co zostanie wymazane; bez terminala --yes jest konieczne
      --serial SN       przy -y: numer seryjny urządzenia (wypisuje go rscc wipe-device)
      --expect-size B   przy -y zamiast --serial: rozmiar w bajtach (razem z --expect-model)
      --expect-model M  przy -y zamiast --serial: model urządzenia (razem z --expect-size)
Tuż przed zapisem sprawdzane jest, czy to nadal to samo urządzenie (numer seryjny, rozmiar, model). Ctrl+C anuluje;
urządzenie pozostaje wtedy bezużyteczne, dopóki nie zostanie sformatowane ponownie (rscc wipe-device URZĄDZENIE --method format).
W macOS, gdy po anulowaniu czeka na system, drugie Ctrl+C (co najmniej 2 s później) kończy oczekiwanie; urządzenie pozostaje wtedy niesformatowane.
Bez pytania (-y) trzeba podać, CO jest wymazywane: --serial albo --expect-size i --expect-model; inaczej odmówi (kod 3).
Przed pytaniem wypisuje pełny wiersz urządzenia (ścieżka, numer seryjny, rozmiar, model, partycje). Ctrl+C przed rozpoczęciem zapisu niczego nie kasuje.
Uczciwie: pendrive’y i karty mają własny kontroler, który ukrywa część pamięci; nadpisanie uniemożliwia odzyskanie
zwykłymi narzędziami (PhotoRec, Recuva…), ale nie odczyt układów w laboratorium. Przy wrażliwych danych używaj zaszyfrowanego pendrive’a.
Linux: potrzebny UDisks2 (udisks2, gdbus). Windows: zgoda administratora (UAC). macOS: w oknie aplikacji.""",
        "label-device": """rscc label-device [WOLUMIN] [NAZWA]
Zmienia nazwę woluminu pendrive'a, karty pamięci lub zewnętrznego dysku USB. Zmienia się TYLKO nazwa: bez formatowania, bez
zmian partycji, pliki zostają nietknięte. Bez argumentu wypisuje woluminy, których nazwę można zmienić (te same urządzenia
co przy wymazywaniu: USB, SD i dyski zewnętrzne, nigdy dysk wewnętrzny ani systemowy), oraz te, których nie można, z powodem.
      --name NAZWA     nowa nazwa (zamiast drugiego argumentu)
WOLUMIN to id (sdb1, E:, disk4s1), ścieżka (/dev/sdb1), litera dysku lub nazwa woluminu, jeśli jest jednoznaczna.
Zasady: FAT najwyżej 11 znaków bez znaków diakrytycznych, wielkimi literami; exFAT 11 znaków (na macOS 11 bajtów); NTFS 32;
ext2/3/4 16 bajtów; btrfs 255 bajtów; XFS 12 bajtów bez spacji. Nazwa nigdy nie zaczyna się od „-” i nie ma ukośników ani znaków sterujących.
W Linuksie wolumin FAT, exFAT, NTFS lub XFS jest na chwilę odmontowywany i montowany ponownie (punkt montowania zmienia się wraz z nazwą);
jeśli coś go używa, zmiana nazwy zostaje odrzucona i nic się nie zmienia. Brakujące narzędzie (dosfstools, exfatprogs, ntfs-3g) zostaje wskazane.
W Windows litera dysku zostaje; jeśli Windows żąda praw administratora, uruchom program jako administrator.
Tuż przed zapisem sprawdza, czy to nadal ten sam wolumin. Bez potwierdzania. Kod 0 = gotowe, 1 = niepowodzenie, 3 = złe użycie, 130 = przerwano (Ctrl+C: zmiana nazwy zostaje dokończona, by wolumin nie został odmontowany).""",
        "fav": """rscc fav [--json]
rscc fav add ŚCIEŻKA [--name NAZWA]
rscc fav remove NAZWA|ŚCIEŻKA
Ulubione foldery i serwery – ta sama lista co w oknie aplikacji. W poleceniach można ich używać jako +nazwa.
Na serwerze bez okna lista zapisuje się tam, gdzie okno ją znajdzie, jeśli ktoś je później doinstaluje. Hasła
nigdy nie są zapisywane w ulubionych.""",
        "cast": """rscc cast [--to NAZWA|IP] [--transcode] PLIK…
rscc cast --list
Wysyła wideo, muzykę, zdjęcia lub prezentację (PDF; PPTX, ODP przez LibreOffice) na telewizor lub projektor w tej samej
sieci (DLNA i Chromecast), bez kabla. Folder zostaje zastąpiony swoimi plikami multimedialnymi (jeden poziom, wg nazwy).
Sterowanie z klawiatury: spacja pauza · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- głośność · m wycisz · n/p następny/poprzedni · g skok do czasu · s lub q koniec.
      --list        tylko wypisuje znalezione urządzenia (nazwa, rodzaj, model, adres)
      --to X        urządzenie wg części nazwy lub adresu (inaczej wybierane jest jedyne znalezione albo program pyta)
      --transcode   konwertuj dla telewizora (ffmpeg), gdy nie umie odtworzyć pliku; inaczej próbuje tego sam, jeśli go odrzuci
Komputer pozostaje aktywny podczas wysyłania; po zakończeniu serwer się zamyka. Zapora może zapytać o zgodę na połączenia przychodzące.
Kod 0 = gotowe, 1 = nie znaleziono urządzenia lub niepowodzenie, 3 = złe użycie, 130 = przerwano (Ctrl+C).""",
        "cast-serve": """rscc cast-serve
Dla aplikacji na macOS: wiersze JSON na stdin (żądania) i stdout (zdarzenia). Nie używa się go ręcznie.""",
        "translate-serve": """rscc translate-serve
Dla aplikacji na macOS: wiersze JSON na stdin (żądania) i stdout (zdarzenia). Nie używa się go ręcznie.""",
        "cloud": """rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about
Magazyny w chmurze przez rclone (narzędzie opcjonalne, którego aplikacja nie dołącza: rclone.org). Aplikacja ma własną zaszyfrowaną
konfigurację (jej hasło jest w pęku kluczy systemu), oddzieloną od Twojego rclone.conf. Magazyn zapisuje się NAZWA:ścieżka lub
cloud://NAZWA/ścieżka (NAZWA = magazyn z `rscc cloud list`).
  rscc cloud list [--json]                 skonfigurowane magazyny
  rscc cloud status                        znaleziony rclone i jego wersja
  rscc cloud add s3 NAZWA --provider AWS|Minio|Wasabi|Cloudflare|DigitalOcean|Ceph|Other --access-key KLUCZ
                  [--endpoint URL] [--region R] [--secret-stdin]      tajny klucz jest pytany (lub czytany ze stdin)
  rscc cloud add onedrive|dropbox|drive NAZWA [--client-id X] [--secret-stdin]
                                           o client_secret zapyta potem bez wyświetlania (bez terminala podaj go w jednym wierszu na stdin z --secret-stdin); --client-secret Y działa, ale widać go na liście procesów
                                           logowanie w przeglądarce (nigdy nie widzimy hasła; client id i secret
                                           idą przez interfejs rclone, nie przez argumenty)
  rscc cloud add protondrive NAZWA --user KONTO [--2fa KOD] [--secret-stdin]     EKSPERYMENTALNE (rclone ma go w wersji beta)
  rscc cloud remove NAZWA [--yes]          usuwa magazyn z aplikacji (pliki w chmurze zostają)
  rscc cloud ls NAZWA:ścieżka [--json]     lista folderu
  rscc cloud copy ŹRÓDŁO CEL [--overwrite] [--no-verify] [--json]
                                           jedna strona NAZWA:ścieżka (FOLDER docelowy lub źródło), druga lokalna ścieżka;
                                           potem porównywane są sumy kontrolne (jeśli usługa je ma; inaczej tylko rozmiar, i jest to powiedziane)
  rscc cloud mkdir NAZWA:ścieżka | rename NAZWA:ścieżka NOWA_NAZWA | delete NAZWA:ścieżka [--yes] | about NAZWA
Google Drive: przez rclone może nie działać (decydują Google i rclone). W macOS i Windows zalecamy aplikację Google Drive
(https://www.google.com/drive/download/). Z rclone użyj własnych client_id i client_secret
(--client-id, sekret na pytanie; poradnik: docs/HOWTO.md). Bez nich używany jest wspólny klucz rclone, który Google może odrzucić.
Hasła nigdy nie są podawane jako argument polecenia. Kod 0 = gotowe, 1 = niepowodzenie, 2 = po kopiowaniu pliki się różnią, 3 = złe użycie.""",
        "transcribe-serve": """rscc transcribe-serve
Dla aplikacji na macOS: wiersze JSON na stdin (żądania) i stdout (zdarzenia). Nie używa się go ręcznie.""",
        "policy": """rscc policy
rscc policy saved-passwords on|off
Zapisane hasła do serwerów dla całego komputera. Zmienić je może tylko root lub administrator (sudo, w Windows terminal
„jako administrator”); zapisuje się w /etc/rsync-commander/policy.conf (Windows: %ProgramData%\\Rsync Commander\\policy.conf).
Zabronione: żaden użytkownik nie zapisuje hasła ani nie używa go z portfela – pytanie za każdym razem. Już zapisane
hasła pozostają w portfelach użytkowników (nie są używane); każdy musi je usunąć sam. Przez ssh i bez pulpitu portfel
nie jest nigdy używany.""",
        "ui": """rscc ui [LEWY [PRAWY]]
Dwa panele jak w mc. Bez ścieżek otwierają się foldery z ostatniego razu. Ścieżki: lokalne, server:/ścieżka, +nazwa.
Tab panel, Enter otwórz, F5 kopiuj, F6 przenieś, F7 nowy folder, F8 usuń, F9 menu,
F10 koniec, F1 wszystkie klawisze. Gdy terminal nie wysyła klawiszy F: Esc i cyfra (Esc 5 = F5).
rscc ui --default     samo rscc odtąd otwiera dwa panele (nie w skryptach ani w cronie;
                      pierwsze samo rscc w terminalu zapyta o to raz)
rscc ui --no-default  samo rscc znów wypisuje przegląd poleceń""",
    },
}


PAIR_HELP = {
    "sk": """rscc pair check|setup|forget SERVER_A[:CESTA] SERVER_B[:CESTA] [--yes]
Prenos priamo medzi dvoma servermi (rscc copy srvA:/x srvB:/y): rsync beží na serveri A a posiela na B.
  check    zistí, či sa A na B prihlási a prenos pôjde priamo
  setup    po potvrdení: na A sa vytvorí kľúč ~/.ssh/rsync-commander-… (bez hesla) a jeho verejná časť
           sa pridá na B do ~/.ssh/authorized_keys – kto ovláda A, dostane sa ním potom aj na B
  forget   zruší to: riadok kľúča na B a kľúč na A
  -y, --yes   bez otázky (setup, forget)
Keď priamy prenos nejde, rscc copy … --via-host prenesie súbory cez tento počítač.""",
    "en": """rscc pair check|setup|forget SERVER_A[:PATH] SERVER_B[:PATH] [--yes]
Transfer directly between two servers (rscc copy srvA:/x srvB:/y): rsync runs on server A and sends to B.
  check    finds out whether A can log in to B so the transfer can go directly
  setup    after confirmation: a key ~/.ssh/rsync-commander-… (no passphrase) is created on A and its public
           part is added to ~/.ssh/authorized_keys on B – whoever controls A can then use it to reach B
  forget   undoes it: the key line on B and the key on A
  -y, --yes   no question (setup, forget)
When a direct transfer is not possible, rscc copy … --via-host moves the files through this computer.""",
}

SOURCE_WORD = {"sk": "ZDROJ", "en": "SOURCE", "fr": "SOURCE", "es": "ORIGEN", "cs": "ZDROJ", "pl": "ŹRÓDŁO"}


def help_text(topic: str = "main") -> str:
    if topic == "pair":
        return PAIR_HELP.get(LANG_CODE, PAIR_HELP["en"])
    table = HELP.get(LANG_CODE, HELP["en"])
    if topic in ("copy", "move", "mirror", "verify"):
        many = topic in ("copy", "move")
        sources = SOURCE_WORD.get(LANG_CODE, "SOURCE") + ("…" if many else "")
        return table["transfer"].format(mode=topic, what=table[topic], sources=sources)
    return (table.get(topic) or HELP["en"].get(topic) or table["main"]).format(version=VERSION)


# MARK: - Spustenie -------------------------------------------------------------------------------

# MARK: - Poslať do TV alebo projektora (rsc_cast.py) ---------------------------------------------

def cast_engine():
    import rsc_cast
    rsc_cast.T = T
    EN.update(rsc_cast.EN_TEXTS)
    return rsc_cast


def cast_expand(paths: list[str], engine) -> tuple[list[str], list[str]]:
    """Súbory z príkazu: priečinok sa rozbalí na svoje súbory s médiami (jedna úroveň, podľa mena), nepodporované sa
    preskočia s poznámkou. -> (absolútne cesty, poznámky)"""
    out: list[str] = []
    notes: list[str] = []
    for raw in paths:
        full = os.path.abspath(raw)
        if os.path.isdir(full) and not os.path.islink(full):
            try:
                names = sorted(os.listdir(full), key=str.lower)
            except OSError:
                notes.append(T("Priečinok sa nedá prečítať: %s") % safe(raw))
                continue
            for name in names:
                child = os.path.join(full, name)
                if not name.startswith(".") and engine.classify(child) and os.path.isfile(child) and not os.path.islink(child):
                    out.append(child)
            continue
        if not os.path.isfile(full):
            raise UsageError(T("Súbor neexistuje: %s") % safe(raw))
        if engine.classify(full) is None:
            notes.append(T("Preskočené (nepodporovaný druh): %s") % safe(raw))
            continue
        out.append(os.path.realpath(full))   # súbor vybral používateľ sám; server odkazy nenasleduje, preto skutočná cesta
    return out, notes


def cast_pick(devices: list[dict], want: str | None, tty: bool) -> dict | None:
    """Zariadenie podľa --to (adresa alebo časť mena); bez --to jediné nájdené, inak sa pýta (v termináli)."""
    if want:
        needle = want.lower()
        hits = [d for d in devices if d["host"] == want or needle in d["name"].lower()]
        return hits[0] if hits else None
    if len(devices) == 1:
        return devices[0]
    if not devices:
        return None
    if not tty:
        raise UsageError(T("Nájdených je viac zariadení – vyberte jedno cez --to NÁZOV alebo IP (zoznam: rscc cast --list)."))
    for number, device in enumerate(devices, 1):
        print(f" {number:>2}  {safe(device['name'])}  ({device['kind']}, {safe(device['host'])})")
    try:
        answer = input(T("Na ktoré? (číslo): ")).strip()
    except EOFError:
        print()
        return None
    except KeyboardInterrupt:
        print()
        raise   # volajúci vráti 130
    return devices[int(answer) - 1] if re.fullmatch(r"[0-9]{1,6}", answer) and 1 <= int(answer) <= len(devices) else None


class CastKeys:
    """Klávesy bez Enter z terminálu (POSIX: termios, Windows: msvcrt); inak riadkové príkazy. Šípky = left/right/up/down."""

    def __init__(self):
        self.queue: queue.Queue = queue.Queue()
        self.mode = ""
        self._fd = None
        self._old = None
        self._stop = threading.Event()

    def start(self) -> bool:
        if not (is_terminal(sys.stdin) and is_terminal(sys.stdout)):
            return False
        if ON_WINDOWS:
            try:
                import msvcrt
            except ImportError:
                return False
            self.mode = "keys"
            threading.Thread(target=self._windows, args=(msvcrt,), daemon=True).start()
            return True
        try:
            import termios
            import tty
            self._fd = sys.stdin.fileno()
            self._old = termios.tcgetattr(self._fd)
            tty.setcbreak(self._fd)
        except (ImportError, OSError, ValueError, AttributeError):
            self.mode = "lines"
            threading.Thread(target=self._lines, daemon=True).start()
            return True
        self.mode = "keys"
        threading.Thread(target=self._posix, daemon=True).start()
        return True

    def stop(self) -> None:
        self._stop.set()
        if self._old is not None:
            try:
                import termios
                termios.tcsetattr(self._fd, termios.TCSADRAIN, self._old)
            except (ImportError, OSError, ValueError):
                pass
            self._old = None

    def _posix(self) -> None:
        import select as selector
        while not self._stop.is_set():
            try:
                if not selector.select([self._fd], [], [], 0.2)[0]:
                    continue
                char = os.read(self._fd, 1).decode("utf-8", "ignore")
            except (OSError, ValueError):
                return
            if char == "\x1b":
                char = self._escape(selector)
            if char:
                self.queue.put(char)

    def _escape(self, selector) -> str:
        def nxt() -> str:
            try:
                return os.read(self._fd, 1).decode("utf-8", "ignore") if selector.select([self._fd], [], [], 0.05)[0] else ""
            except (OSError, ValueError):
                return ""
        first = nxt()
        if first not in ("[", "O"):
            return "esc"
        second = nxt()
        params = ""
        while second and (second.isdigit() or second == ";"):
            params += second
            second = nxt()
        return {"A": "up", "B": "down", "C": "right", "D": "left"}.get(second, "") if not params else ""

    def _windows(self, msvcrt) -> None:
        while not self._stop.is_set():
            if not msvcrt.kbhit():
                time.sleep(0.05)
                continue
            char = msvcrt.getwch()
            if char in ("\x00", "\xe0"):
                char = {"H": "up", "P": "down", "K": "left", "M": "right"}.get(msvcrt.getwch(), "")
            if char:
                self.queue.put("esc" if char == "\x1b" else char)

    def _lines(self) -> None:
        words = {"pause": " ", "play": " ", "ff": "right", "rw": "left", "up": "up", "down": "down", "stop": "q",
                 "next": "n", "prev": "p", "previous": "p", "mute": "m"}
        while not self._stop.is_set():
            try:
                line = sys.stdin.readline()
            except (OSError, ValueError):
                return
            if not line:
                return
            word = line.strip().lower()
            if word.startswith("g ") or word.startswith("jump "):
                self.queue.put(("goto", word.split(None, 1)[1]))
            elif word in words:
                self.queue.put(words[word])
            elif word in ("+", "-", "m", "n", "p", "q", "s"):
                self.queue.put(word)


def parse_clock(text: str) -> float | None:
    """„90“, „1:30“, „1:02:03“ → sekundy."""
    parts = text.strip().split(":")
    if not 1 <= len(parts) <= 3 or not all(re.fullmatch(r"[0-9]{1,6}", p) for p in parts):
        return None
    total = 0
    for part in parts:
        total = total * 60 + int(part)
    return float(total)


def clock(seconds) -> str:
    if seconds is None:
        return "--:--"
    total = max(0, int(seconds))
    return f"{total // 3600}:{total % 3600 // 60:02d}:{total % 60:02d}" if total >= 3600 else f"{total // 60}:{total % 60:02d}"


def cast_line(status: dict) -> str:
    state = {"playing": "▶", "paused": "⏸", "buffering": "…", "stopped": "■", "error": "!"}.get(status.get("state"), "?")
    volume = status.get("volume")
    text = (f"{state} {safe(status.get('title', ''))} [{status.get('index', 0) + 1}/{status.get('count', 1)}] "
            f"{clock(status.get('position'))} / {clock(status.get('duration'))}")
    if volume is not None:
        text += f"  {'🔇' if status.get('muted') else '🔊'} {volume} %"
    return text


def terminate_as_interrupt():
    """SIGTERM a SIGHUP (zatvorenie terminálu, ukončenie z appky) sa správajú ako Ctrl+C: vyjadrí ich výnimka, takže
    bloky finally zastavia zariadenie, zavrú server, zmažú dočasné priečinky a vrátia terminál. Vráti staré obsluhy."""
    old = {}
    fired: list = []

    def handler(_signum, _frame):
        fired.append(True)
        raise KeyboardInterrupt

    for name in ("SIGTERM", "SIGHUP"):
        number = getattr(signal, name, None)
        if number is None:
            continue
        try:
            old[number] = signal.signal(number, handler)
        except (ValueError, OSError):   # nie je hlavné vlákno
            pass
    if old and hasattr(signal, "pthread_kill"):
        wake_main_thread(old, fired)
    return old


def wake_main_thread(old: dict, fired: list) -> None:
    """Signál môže systém doručiť pomocnému vláknu; hlavné, ktoré čaká na vstup, sa o ňom potom nedozvie a proces beží
    ďalej. Keď sa obsluha do chvíle nespustí, signál sa pošle priamo hlavnému vláknu (tým sa čakanie preruší)."""
    numbers = set(old)
    reading, writing = os.pipe()
    os.set_blocking(writing, False)
    old["wakeup"] = (signal.set_wakeup_fd(writing, warn_on_full_buffer=False), writing)
    main = threading.main_thread().ident

    def watch() -> None:
        with os.fdopen(reading, "rb", buffering=0) as pipe:
            while data := pipe.read(64):   # koniec: restore_signals zavrie druhý koniec
                for number in numbers.intersection(data):
                    time.sleep(0.2)
                    if not fired:
                        signal.pthread_kill(main, number)

    threading.Thread(target=watch, daemon=True).start()


def restore_signals(old: dict) -> None:
    old = dict(old)
    wakeup = old.pop("wakeup", None)
    if wakeup is not None:
        with contextlib.suppress(ValueError, OSError):
            signal.set_wakeup_fd(wakeup[0])
            os.close(wakeup[1])
    for number, handler in old.items():
        try:
            signal.signal(number, handler if handler is not None else signal.SIG_DFL)
        except (ValueError, OSError):
            pass


def cmd_cast(args: list[str]) -> int:
    old = terminate_as_interrupt()
    try:
        return cmd_cast_main(args)
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    finally:
        restore_signals(old)


def cmd_cast_main(args: list[str]) -> int:
    positional, options = parse("cast", args, {"--list", "--transcode", "--help", "-h"}, valued=("--to",))
    if options.get("--help") or options.get("-h"):
        print(help_text("cast"))
        return EXIT_OK
    engine = cast_engine()
    listing = bool(options.get("--list"))
    if listing and positional:
        raise UsageError(T("Použitie: rscc cast --list"))
    if not listing and not positional:
        raise UsageError(T("Použitie: rscc cast [--to NÁZOV|IP] [--transcode] SÚBOR…"))
    paths: list[str] = []
    if not listing:
        paths, notes = cast_expand(positional, engine)
        for note in notes:
            print(note, file=sys.stderr)
        if not paths:
            raise UsageError(T("Nie je čo poslať."))
    tty = is_terminal(sys.stdout)
    print(T("Hľadám televízory a projektory v sieti…"), file=sys.stderr)
    try:
        devices = engine.discover(3.0)
        want = (options.get("--to") or [None])[-1]
        if want and not any(d["host"] == want or want.lower() in d["name"].lower() for d in devices):
            probed = engine.probe_host(want)
            devices = devices + ([probed] if probed else [])
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    if listing:
        if not devices:
            fail(T("Nenašiel som žiadne zariadenie (je zapnuté a v tej istej sieti? Firewall? VPN?)."))
            return EXIT_FAILED
        for device in devices:
            print(f"{safe(device['name'])}\t{'Chromecast' if device['kind'] == 'chromecast' else 'DLNA'}\t"
                  f"{safe(device['model'])}\t{safe(device['host'])}")
        return EXIT_OK
    try:
        device = cast_pick(devices, (options.get("--to") or [None])[-1], tty and is_terminal(sys.stdin))
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    if device is None:
        fail(T("Nenašiel som zariadenie (je zapnuté a v tej istej sieti? Firewall? VPN?)."))
        return EXIT_FAILED
    return cast_play(engine, device, paths, bool(options.get("--transcode")), tty)


def cast_play(engine, device: dict, paths: list[str], transcode: bool, tty: bool) -> int:
    keep_awake()
    latest: dict = {}
    changed = threading.Event()

    def on_status(status: dict) -> None:
        latest.update(status)
        changed.set()

    session = engine.CastSession(device, paths, ffmpeg=engine.find_tool("ffmpeg"), ffprobe=engine.find_tool("ffprobe"),
                                 on_status=on_status, transcode=transcode)
    keys = CastKeys()
    interactive = False
    typing: str | None = None
    last_text = ""
    last_draw = 0.0
    result = EXIT_OK
    try:
        interactive = keys.start()
        if interactive:
            print(T("Medzerník pauza · ←/→ ∓10 s · ↓/↑ ∓1 min · +/- hlasitosť · m stlmiť · n/p ďalšie/predošlé · g skok na čas · s alebo q koniec"),
                  file=sys.stderr)
        session.start()
        while not session.done.is_set():
            try:
                key = keys.queue.get(timeout=0.25)
            except queue.Empty:
                key = None
            if key is not None:
                if typing is not None:
                    if key in ("\r", "\n"):
                        target = parse_clock(typing)
                        if target is not None:
                            session.seek_to(target)
                        typing = None
                    elif key == "esc":
                        typing = None
                    elif key in ("\x7f", "\b"):
                        typing = typing[:-1]
                    elif isinstance(key, str) and len(key) == 1 and (key in "0123456789:") and len(typing) < 10:
                        typing += key
                elif isinstance(key, tuple):
                    target = parse_clock(key[1])
                    if target is not None:
                        session.seek_to(target)
                elif key == " ":
                    session.toggle()
                elif key == "left":
                    session.seek_by(-10)
                elif key == "right":
                    session.seek_by(10)
                elif key == "down":
                    session.seek_by(-60)
                elif key == "up":
                    session.seek_by(60)
                elif key in ("+", "="):
                    session.volume_by(5)
                elif key == "-":
                    session.volume_by(-5)
                elif key == "m":
                    session.mute(not latest.get("muted"))
                elif key == "n":
                    session.next()
                elif key == "p":
                    session.previous()
                elif key == "g":
                    typing = ""
                elif key in ("s", "q", "esc"):
                    break
            status = dict(latest)
            if not status:
                continue
            text = cast_line(status)
            if typing is not None:
                text = T("Skok na čas (mm:ss alebo h:mm:ss, Enter): ") + typing
            elif status.get("hint"):
                text += "  – " + safe(status["hint"])
            if tty and interactive:
                if time.monotonic() - last_draw > 0.3 or text != last_text:
                    width = shutil.get_terminal_size((100, 20)).columns - 1
                    sys.stdout.write("\r\x1b[K" + text[:max(20, width)])
                    sys.stdout.flush()
                    last_draw, last_text = time.monotonic(), text
            elif changed.is_set() and (status.get("state"), status.get("index"), status.get("hint")) != last_text:
                last_text = (status.get("state"), status.get("index"), status.get("hint"))
                print(text, flush=True)
            changed.clear()
    except KeyboardInterrupt:
        result = EXIT_INTERRUPTED
    finally:
        keys.stop()
        session.stop(wait=True)
        if tty:
            sys.stdout.write("\r\x1b[K")
            sys.stdout.flush()
    if latest.get("error"):
        fail(str(latest["error"]))
        if latest.get("hint"):
            print(safe(str(latest["hint"])), file=sys.stderr)   # čo sa skúšalo, čo robiť ďalej a kde je log
        return EXIT_FAILED
    return result


class CastServe:
    """`rscc cast-serve`: jadro pre appku na macOS. JSON riadky: požiadavky na stdin, udalosti na stdout."""

    MAX_LINE = 1 << 20

    def __init__(self, stdin, stdout, engine):
        self.stdin, self.stdout, self.engine = stdin, stdout, engine
        self.lock = threading.Lock()
        self.devices: dict[str, dict] = {}
        self.session = None
        self.dead = False
        self.discovering = False

    def emit(self, event: dict) -> None:
        line = json.dumps(event, ensure_ascii=True, separators=(",", ":"), default=str)
        with self.lock:
            try:
                self.stdout.write(line + "\n")
                self.stdout.flush()
            except (OSError, ValueError):
                self.dead = True

    def error(self, message: str) -> None:
        self.emit({"event": "error", "message": str(message)[:300]})

    def read_line(self) -> bytes | None:
        """Jeden riadok (bez konca riadku); None = koniec vstupu; b"\\0" = riadok nad 1 MiB (zahodený)."""
        line = self.stdin.readline(self.MAX_LINE + 1)
        if not line:
            return None
        if len(line) > self.MAX_LINE and not line.endswith(b"\n"):
            while True:
                rest = self.stdin.readline(self.MAX_LINE)
                if not rest or rest.endswith(b"\n"):
                    break
            return b"\0"
        return line.rstrip(b"\r\n")

    def run(self) -> int:
        try:
            while not self.dead:
                line = self.read_line()
                if line is None:
                    break
                if line == b"\0":
                    self.error(T("Riadok je príliš dlhý."))
                    continue
                if not line.strip():
                    continue
                try:
                    request = json.loads(line.decode("utf-8"))
                except (ValueError, RecursionError):
                    self.error(T("Neplatný JSON."))
                    continue
                if not isinstance(request, dict) or not isinstance(request.get("cmd"), str):
                    self.error(T("Požiadavka nemá príkaz."))
                    continue
                try:
                    if self.handle(request["cmd"], request):
                        break
                except Exception as problem:   # noqa: BLE001 – zlá požiadavka nesmie zhodiť jadro
                    self.error(T("Príkaz zlyhal: %s") % problem)
        finally:
            self.shutdown()
        return EXIT_OK

    def shutdown(self) -> None:
        session, self.session = self.session, None
        if session is not None:
            session.stop(wait=True)

    def number(self, request: dict, key: str, low: float, high: float):
        value = request.get(key)
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not low <= value <= high or value != value:
            self.error(T("Neplatná hodnota: %s") % key)
            return None
        return value

    def handle(self, cmd: str, request: dict) -> bool:
        """True = koniec (quit)."""
        if cmd == "quit":
            return True
        if cmd == "discover":
            with self.lock:
                busy, self.discovering = self.discovering, True
            if busy:   # najviac jedno hľadanie naraz: druhá žiadosť sa ignoruje (appka dostane discover_done z prvej)
                return False
            threading.Thread(target=self.discover, daemon=True).start()
            return False
        if cmd == "start":
            self.start(request)
            return False
        if cmd == "stop":
            self.shutdown()
            return False
        session = self.session
        simple = {"toggle": session and session.toggle, "next": session and session.next,
                  "previous": session and session.previous}
        if cmd in simple:
            if session is None:
                self.error(T("Nič sa neposiela."))
            else:
                simple[cmd]()
            return False
        if cmd in ("seek_by", "seek_to", "jump", "volume_by", "set_volume", "mute"):
            if session is None:
                self.error(T("Nič sa neposiela."))
                return False
            if cmd in ("seek_by", "seek_to"):
                value = self.number(request, "seconds", -1e7, 1e7)
                if value is not None:
                    (session.seek_by if cmd == "seek_by" else session.seek_to)(value)
            elif cmd == "jump":
                value = self.number(request, "index", 0, 1e6)
                if value is not None:
                    session.jump(int(value))
            elif cmd == "volume_by":
                value = self.number(request, "delta", -100, 100)
                if value is not None:
                    session.volume_by(value)
            elif cmd == "set_volume":
                value = self.number(request, "value", 0, 100)
                if value is not None:
                    session.set_volume(int(value))
            elif isinstance(request.get("on"), bool):
                session.mute(request["on"])
            else:
                self.error(T("Neplatná hodnota: %s") % "on")
            return False
        self.error(T("Neznámy príkaz: %s") % cmd[:40])
        return False

    def discover(self) -> None:
        def on_device(device: dict) -> None:
            self.devices[device["id"]] = device
            self.emit(dict(self.engine.public_device(device), event="device"))
        kwargs = {}
        for variable, key in (("RSCC_CAST_SSDP", "ssdp_target"), ("RSCC_CAST_MDNS", "mdns_target")):
            value = os.environ.get(variable)   # len pre testy: adresa:port namiesto multicastu
            if value and ":" in value:
                host, _, port = value.rpartition(":")
                if re.fullmatch(r"[0-9]{1,5}", port):
                    kwargs[key] = (host, int(port))
        try:
            self.engine.discover(3.0, on_device, **kwargs)
        finally:
            with self.lock:
                self.discovering = False
            self.emit({"event": "discover_done"})

    def tool(self, value, name: str):
        """Cesta k ffmpeg/ffprobe od appky: absolútny spustiteľný bežný súbor, alebo null = vlastné hľadanie."""
        if value is None:
            return self.engine.find_tool(name)
        if not isinstance(value, str) or not os.path.isabs(value) or "\0" in value or not os.path.isfile(value) \
                or not os.access(value, os.X_OK):
            raise ValueError(T("Neplatná cesta k nástroju %s.") % name)
        return value

    def start(self, request: dict) -> None:
        device = self.devices.get(request.get("device")) if isinstance(request.get("device"), str) else None
        if device is None:
            return self.error(T("Neznáme zariadenie (najprv discover)."))
        items = request.get("items")
        if not isinstance(items, list) or not 1 <= len(items) <= self.engine.MAX_ITEMS:
            return self.error(T("Zoznam súborov je neplatný."))
        for item in items:
            if not isinstance(item, str) or not os.path.isabs(item) or "\0" in item or len(item) > 4096:
                return self.error(T("Cesta musí byť absolútna."))
            if os.path.isdir(item) and not os.path.islink(item):
                if not self.engine.valid_slides_dir(item):
                    return self.error(T("Tento priečinok sa nedá poslať."))
                continue
            try:
                regular = stat.S_ISREG(os.lstat(item).st_mode)
            except OSError:
                regular = False
            if not regular:
                return self.error(T("Súbor sa nedá otvoriť: %s") % os.path.basename(item)[:60])
            if self.engine.classify(item) is None:
                return self.error(T("Tento druh súboru sa nedá poslať: %s") % os.path.basename(item)[:60])
        transcode = request.get("transcode", False)
        start_index = request.get("start_index", 0)
        if not isinstance(transcode, bool) or isinstance(start_index, bool) or not isinstance(start_index, int):
            return self.error(T("Neplatná hodnota: %s") % "transcode")
        try:
            ffmpeg, ffprobe = self.tool(request.get("ffmpeg"), "ffmpeg"), self.tool(request.get("ffprobe"), "ffprobe")
        except ValueError as problem:
            return self.error(str(problem))
        self.shutdown()
        self.session = self.engine.CastSession(
            device, items, ffmpeg=ffmpeg, ffprobe=ffprobe, transcode=transcode, start_index=start_index,
            on_status=lambda status: self.emit(dict(status, event="status")))
        self.session.start()


def cmd_cast_serve(args: list[str]) -> int:
    positional, options = parse("cast-serve", args, {"--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("cast-serve"))
        return EXIT_OK
    if positional:
        raise UsageError(T("Použitie: rscc cast-serve"))
    old = terminate_as_interrupt()   # appka na macOS ukončuje potomka cez SIGTERM
    try:
        return CastServe(sys.stdin.buffer, sys.stdout, cast_engine()).run()
    except KeyboardInterrupt:
        return EXIT_OK   # upratanie už urobil blok finally v run()
    finally:
        restore_signals(old)


TRANSLATE_EN = {
    "translate: --models, --pull a --remove sa nedajú spojiť so súbormi ani s prekladom.": "translate: --models, --pull and --remove cannot be combined with files or a translation.",
    "translate: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes.": "translate: cannot ask here. If you mean it, add --yes.",
    "Modely z katalógu (voľné miesto na disku: %s):": "Catalog models (free disk space: %s):",
    "nemožno stiahnuť odtiaľto": "cannot be downloaded from here",
    "Model „%s“ už je nainštalovaný.": "Model “%s” is already installed.",
    "Stiahne sa model %s (%s) do Ollamy na tomto počítači. Voľné miesto: %s.": "Model %s (%s) will be downloaded into Ollama on this computer. Free space: %s.",
    "Upozornenie: model chce viac pamäte (RAM), než tento počítač má; bude veľmi pomalý alebo sa nespustí.": "Warning: the model needs more memory (RAM) than this computer has; it will be very slow or will not start.",
    "Upozornenie: model chce grafickú kartu s aspoň 16 GB pamäte; bez nej bude veľmi pomalý.": "Warning: the model needs a graphics card with at least 16 GB of memory; without one it will be very slow.",
    "Model podlieha podmienkam Gemma (Gemma Terms of Use): %s": "The model is subject to the Gemma Terms of Use: %s",
    "Zmazať model %s (%s)? Prídu oň aj iné programy, ktoré používajú Ollamu. Sťahovať by ho bolo treba znova.": "Delete model %s (%s)? Other programs that use Ollama will lose it too. You would have to download it again.",
    "Sťahujem %s: %d %% (%s z %s)": "Downloading %s: %d %% (%s of %s)",
    "Model %s je stiahnutý a overený.": "Model %s has been downloaded and checked.",
    "Model %s je zmazaný.": "Model %s has been deleted.",
    "Preklad: %d/%d": "Translating: %d/%d",
    ", zostáva približne %s": ", about %s left",
    "Použitie: rscc translate SÚBOR… --to JAZYK (pomoc: rscc translate --help)": "Usage: rscc translate FILE… --to LANGUAGE (help: rscc translate --help)",
    "translate: chýba --to (cieľový jazyk, napríklad --to en).": "translate: --to is missing (the target language, for example --to en).",
    "translate: --status sa nedá spojiť so súbormi.": "translate: --status cannot be combined with files.",
    "Pre tento súbor a jazyk nie je uložený rozpracovaný preklad.": "There is no saved partial translation for this file and language.",
    "Rozpracovaný preklad je uložený (%d z %d); pokračujte cez --resume.": "The partial translation is saved (%d of %d); continue with --resume.",
    "Ollama: beží, model: %s": "Ollama: running, model: %s",
    "Ollama: beží, model chýba": "Ollama: running, model missing",
    "Ollama: nebeží": "Ollama: not running",
    "Nainštalované modely: %s": "Installed models: %s",
    "Vynechané (cloud): %s": "Skipped (cloud): %s",
    "Pamäť RAM: %s": "Memory (RAM): %s",
    "Odporúčaný model: %s": "Recommended model: %s",
    "Katalóg (údaje o pamäti a mieste sú orientačné):": "Catalog (memory and disk figures are estimates):",
    "minimum": "minimum", "najnižší": "lowest", "odporúčaný": "recommended", "najlepší": "best",
    "nainštalované ako %s": "installed as %s", "nenainštalované": "not installed",
    "neznáme": "unknown",
    "translate: --track patrí len k jednému videu.": "translate: --track belongs to a single video only.",
    "translate: --track musí byť číslo stopy (rscc translate --tracks VIDEO).": "translate: --track must be a track number (rscc translate --tracks VIDEO).",
    "translate: --tracks sa nedá spojiť s inými voľbami.": "translate: --tracks cannot be combined with other options.",
    "„%s“: nie je v ňom textová stopa titulkov, ktorú sa dá preložiť.": "“%s”: it has no text subtitle track that can be translated.",
    "Sťahovanie zrušené.": "Download cancelled.",
    "Spúšťam Ollamu…": "Starting Ollama…",
    "Pozor: miesta je primálo, sťahovanie sa nemusí začať.": "Warning: there is too little space; the download may not start.",
}


def source_checkout() -> bool:
    """Beží sa zo zdrojového stromu (nie zo zabaleného programu, balíka ani z appky)?"""
    if getattr(sys, "frozen", False):
        return False
    here = Path(__file__).resolve().parent
    return here.name == "linux" and (here.parent / "Package.swift").is_file() and (here.parent / "scripts" / "test.sh").is_file()


def translate_test_hooks() -> tuple[int, dict] | None:
    """Len pre testy (a len zo zdrojového stromu; vydaná appka tieto premenné ignoruje): falošná Ollama na inom porte (RSCC_TRANSLATE_PORT). Vlastný „program“ ollama, krátka výdrž a priečinok logu
    (RSC_TEST_OLLAMA, RSC_TEST_OLLAMA_GRACE, RSC_TEST_OLLAMA_LOGS) platia len vtedy, keď je nastavený aj RSC_TEST_OLLAMA s absolútnou
    cestou; bez nich sa skutočný program nikdy nehľadá ani nespúšťa."""
    port = os.environ.get("RSCC_TRANSLATE_PORT", "")
    if not (port.isdigit() and 0 < int(port) < 65536) or not source_checkout():
        return None
    binary = os.environ.get("RSC_TEST_OLLAMA", "")
    if not os.path.isabs(binary):
        return int(port), {"finder": lambda: None}
    grace = os.environ.get("RSC_TEST_OLLAMA_GRACE", "")
    return int(port), {"finder": lambda: binary, "grace": float(grace) if grace.replace(".", "", 1).isdigit() else 60.0,
                       "log_folder": os.environ.get("RSC_TEST_OLLAMA_LOGS") or None}


def translate_host(engine):
    """Ollama tohto procesu: skutočný pevný port, alebo pri teste (translate_test_hooks) falošný."""
    hooks = translate_test_hooks()
    return engine.ollama_host(hooks[0], **hooks[1]) if hooks else engine.ollama_host()


def translate_engine():
    import rsc_translate
    rsc_translate.T = T
    rsc_translate.human_size = human_size
    EN.update(rsc_translate.EN_TEXTS)
    EN.update(TRANSLATE_EN)
    hooks = translate_test_hooks()
    if hooks:   # test: aj `rscc translate` hovorí s falošnou Ollamou
        rsc_translate.Ollama.__init__.__defaults__ = (hooks[0],)
    return rsc_translate


def translate_tools_missing() -> str:
    """Text pre chýbajúci MKVToolNix pri preklade titulkov (s licenciou a príkazom na inštaláciu)."""
    rest = mkv_missing().split("\n", 1)[1]
    return (T("Na preklad titulkov z videa treba MKVToolNix (mkvmerge a mkvextract).") + " "
            + T("MKVToolNix (licencia GPL) appka nepribaľuje, len ho spúšťa.") + "\n" + rest)


def translate_tools() -> dict:
    """MKVToolNix pre preklad titulkov z filmu (rovnaké vyhľadanie ako `rscc mkv`); chýbajúci program tu nie je."""
    found = {"mkvmerge": mkv_tool("mkvmerge"), "mkvextract": mkv_tool("mkvextract")}
    return {k: v for k, v in found.items() if v}


def translate_track(engine, path: str, wanted, source, target, tools: dict) -> int | None:
    """Číslo stopy pre film: zadané (--track) alebo predvolená; None pre iný druh súboru. Chyby s textom (UsageError, TranslateError)."""
    if engine.file_kind(path) != "mkv":
        return None
    if wanted is not None:
        return wanted
    choices = engine.subtitle_tracks(path, tools)
    chosen = engine.media.default_track(choices, source, target)
    if chosen is None:
        raise engine.TranslateError(T("„%s“: nie je v ňom textová stopa titulkov, ktorú sa dá preložiť.") % os.path.basename(path))
    return chosen


def cmd_translate_tracks(engine, paths: list[str], as_json: bool) -> int:
    """`rscc translate --tracks VIDEO…`: titulkové stopy (textové sa dajú preložiť, obrazové s dôvodom)."""
    results = []
    tools = translate_tools()
    for path in paths:
        try:
            if engine.file_kind(path) != "mkv":
                raise engine.TranslateError(T("Formát „%s“ sa zatiaľ neprekladá (podporované: %s).") % (os.path.splitext(path)[1].lower() or "?", "mkv"))
            choices = engine.subtitle_tracks(path, tools)
            results.append({"file": path, "ok": True, "tracks": choices})
            if not as_json:
                print(safe(path))
                for item in choices:
                    detail = ", ".join(x for x in (item["codec"], item["name"], "forced" if item["forced"] else "") if x)
                    print(f"  {item['id']}  {item['lang']}  {safe(detail)}" + ("" if item["text"] else "  (" + item["reason"] + ")"))
        except engine.ToolMissing:
            results.append({"file": path, "ok": False, "error": translate_tools_missing()})
        except (engine.TranslateError, OSError) as error:
            results.append({"file": path, "ok": False, "error": str(error)})
    if as_json:
        print(json.dumps({"command": "translate tracks", "results": results}, ensure_ascii=False))
        return EXIT_FAILED if any(not r["ok"] for r in results) else EXIT_OK
    for item in results:
        if not item["ok"]:
            fail(safe(item["error"]))
    return EXIT_FAILED if any(not r["ok"] for r in results) else EXIT_OK


def cmd_translate(args: list[str]) -> int:
    old = terminate_as_interrupt()   # SIGTERM a SIGHUP ako Ctrl+C: žiadosť sa preruší a pod konečným menom nič nezostane
    try:
        return cmd_translate_main(args)
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    finally:
        restore_signals(old)


def translate_status_lines(info: dict, engine) -> list[str]:
    ram = info["ram"]
    lines = [T("Ollama: nebeží") if info["state"] == "not_running" else
             (T("Ollama: beží, model: %s") % info["model"] if info["state"] == "ready" else T("Ollama: beží, model chýba"))]
    if info["message"]:
        lines.append(info["message"])
    if info["installed"]:
        lines.append(T("Nainštalované modely: %s") % ", ".join(info["installed"]))
    if info["skipped_cloud"]:
        lines.append(T("Vynechané (cloud): %s") % ", ".join(info["skipped_cloud"]))
    lines.append(T("Pamäť RAM: %s") % (human_size(ram) if ram else T("neznáme")))
    if info["recommended"]:
        lines.append(T("Odporúčaný model: %s") % info["recommended"])
    lines.append(T("Katalóg (údaje o pamäti a mieste sú orientačné):"))
    tiers = {"minimum": T("minimum"), "lowest": T("najnižší"), "recommended": T("odporúčaný"), "best": T("najlepší")}
    for item in info["catalog"]:
        found = T("nainštalované ako %s") % item["installed_as"] if item["installed_as"] else T("nenainštalované")
        lines.append(f"  {item['label']} ({tiers[item['tier']]}): {human_size(item['disk'])}, RAM {human_size(item['ram'])}, {found}")
        lines.append("    " + T(item["note"]))
    return lines


def format_eta(seconds: float) -> str:
    seconds = int(seconds)
    return f"{seconds // 3600}:{seconds % 3600 // 60:02d}:{seconds % 60:02d}" if seconds >= 3600 else f"{seconds // 60}:{seconds % 60:02d}"


def translate_note(text: str) -> None:
    """Čo sa práve robí (rozbaľovanie titulkov, rozpoznávanie textu) na stderr, len v termináli."""
    if is_terminal(sys.stderr):
        sys.stderr.write("\r\033[K" + safe(text))
        sys.stderr.flush()


def translate_ollama_auto(given=None) -> bool:
    """Spúšťať a zastavovať Ollamu automaticky? Požiadavka (bool) má prednosť, inak nastavenie okna „translateOllamaAuto“ (predvolene áno)."""
    if isinstance(given, bool):
        return given
    raw = Settings.value("translateOllamaAuto")
    if isinstance(raw, bool):
        return raw
    if isinstance(raw, (int, float)):
        return bool(raw)
    if isinstance(raw, str):
        return raw.strip().lower() not in ("false", "0", "no", "off")
    return True


def translate_ollama_hold(engine, auto: bool = True):
    """Zabezpečí bežiacu Ollamu (spustí ju, ak treba a `auto`; jeden riadok na stderr pri spustení a zastavení). Vráti (host, poslucháč).
    Jeden zámok na celé volanie (všetky súbory): po každom súbore sa Ollama nereštartuje. SIGTERM počas štartu je KeyboardInterrupt
    (cmd_translate ho nastavil skôr): acquire aj tu po sebe nechajú zastavený proces.
    Zámok sa berie aj pri vypnutom spúšťaní, aby bežiacu Ollamu jej majiteľ nezastavil pod týmto prekladom; keď nebeží, vráti
    None a chybu ohlási stav (`engine.status`) ako doteraz."""
    host = translate_host(engine)

    def note(state: str) -> None:
        if state == "starting":
            sys.stderr.write(safe(T("Spúšťam Ollamu na čas prekladu…")) + "\n")
        elif state == "stopped":
            sys.stderr.write(safe(T("Ollama zastavená.")) + "\n")
        sys.stderr.flush()
    host.add_listener(note)
    try:
        host.acquire(None, auto)
    except BaseException as error:
        host.remove_listener(note)
        if not auto and isinstance(error, engine.OllamaDown):
            return None
        host.finish()
        raise
    return host, note


def translate_ollama_drop(held, release: bool = True) -> None:
    """Koniec prekladu v tomto procese: ak Ollamu spustila appka, zastaví sa hneď (príkaz sa o chvíľu skončí, výdrž by len čakala).
    Ak ju medzitým používa iný preklad, nezabije sa."""
    if held is None:
        return
    host, note = held
    def waiting() -> None:
        sys.stderr.write(safe(T("Ollamu ešte používa iný preklad; čaká sa na jeho koniec (Ctrl+C čakanie ukončí a Ollama ostane bežať).")) + "\n")
        sys.stderr.flush()
    if release:   # sťahovanie a mazanie modelu svoj zámok vracajú samy
        host.release()
    if host.finish(waiting) == "left":
        sys.stderr.write(safe(T("Ollamu ešte používa iný preklad; zastaví sa, keď skončí.")) + "\n")
    host.remove_listener(note)


def cmd_translate_models(engine, as_json: bool) -> int:
    """`rscc translate --models`: modely katalógu, či sú nainštalované, veľkosť a voľné miesto."""
    info = engine.status()
    free = info.get("free")
    if as_json:
        print(json.dumps({"command": "translate models", "state": info["state"], "free": free, "models": info["catalog"]}, ensure_ascii=False))
        return EXIT_OK
    print(T("Modely z katalógu (voľné miesto na disku: %s):") % (human_size(free) if free is not None else T("neznáme")))
    for item in info["catalog"]:
        found = T("nainštalované ako %s") % item["installed_as"] if item["installed_as"] else T("nenainštalované")
        if not item.get("name") and not item["installed_as"]:
            found += ", " + T("nemožno stiahnuť odtiaľto")
        print(safe(f"  {item.get('name') or item['label']}: {human_size(item.get('size') or item['disk'])}, {found}"))
    return EXIT_OK


def cmd_translate_model(engine, action: str, name: str, assume_yes: bool, auto: bool) -> int:
    """`rscc translate --pull|--remove MODEL`: stiahnutie alebo zmazanie modelu z katalógu, vždy po potvrdení (alebo --yes)."""
    info = engine.status()
    try:
        if action == "--pull":
            entry = engine.catalog_model(name, engine.CATALOG)   # len prekladové modely
        else:
            # aj iný nainštalovaný variant toho istého modelu (napr. translategemma:4b-it-q8_0)
            entry = next((c for c in engine.CATALOG if name in info["installed"] and engine.catalog_match(c, name)), None)
    except engine.TranslateError as error:
        raise UsageError(str(error)) from None
    item = next((c for c in info["catalog"] if entry and c["id"] == entry["id"]), None)
    if action == "--pull" and item and item["installed_as"] == name:
        print(T("Model „%s“ už je nainštalovaný.") % name)
        return EXIT_OK
    if action == "--remove" and item is None:
        fail(T("Model „%s“ nie je nainštalovaný.") % safe(name))
        return EXIT_FAILED
    if not assume_yes:
        if not is_terminal(sys.stdin):
            fail(T("translate: tu sa nedá opýtať. Ak to tak chcete, pridajte --yes."))
            return EXIT_USAGE
        if action == "--pull":
            free = info.get("free")
            print(T("Stiahne sa model %s (%s) do Ollamy na tomto počítači. Voľné miesto: %s.")
                  % (name, human_size(entry["disk"]), human_size(free) if free is not None else T("neznáme")))
            if item and item.get("short_of"):
                print(T("Upozornenie: model chce viac pamäte (RAM), než tento počítač má; bude veľmi pomalý alebo sa nespustí.")
                      if item["short_of"] == "ram" else T("Upozornenie: model chce grafickú kartu s aspoň 16 GB pamäte; bez nej bude veľmi pomalý."))
            print(T("Model podlieha podmienkam Gemma (Gemma Terms of Use): %s") % engine.GEMMA_TERMS_URL)
        else:
            print(safe(T("Zmazať model %s (%s)? Prídu oň aj iné programy, ktoré používajú Ollamu. Sťahovať by ho bolo treba znova.")
                       % (name, human_size((item.get("size") if item["installed_as"] == name else None) or item["disk"]))))
        try:
            answer = input(T("Pokračovať? [a/N] "))
        except EOFError:
            answer = ""
        if not yes(answer):
            return EXIT_FAILED
    free = info.get("free")
    if action == "--pull" and free is not None and free < entry["disk"] + engine.PULL_RESERVE:
        sys.stderr.write(safe(T("Pozor: miesta je primálo, sťahovanie sa nemusí začať.")) + "\n")
    host = translate_host(engine)

    def note(state: str) -> None:
        if state == "starting":
            sys.stderr.write(safe(T("Spúšťam Ollamu…")) + "\n")
            sys.stderr.flush()

    def progress(done: int, total: int, percent: int) -> None:
        if is_terminal(sys.stderr):
            sys.stderr.write("\r\033[K" + safe(T("Sťahujem %s: %d %% (%s z %s)") % (name, percent, human_size(done), human_size(total))))
            sys.stderr.flush()
    host.add_listener(note)
    try:
        if action == "--pull":
            try:
                engine.pull_model(name, host, engine.Ollama(), progress, None, auto)
            except KeyboardInterrupt:
                sys.stderr.write("\n" + safe(T("Sťahovanie zrušené.") + " " + engine.partial_note()) + "\n")
                raise
            finally:
                if is_terminal(sys.stderr):
                    sys.stderr.write("\r\033[K")
            print(T("Model %s je stiahnutý a overený.") % name)
        else:
            engine.delete_model(name, host, engine.Ollama(), None, auto)
            print(safe(T("Model %s je zmazaný.") % name))
        return EXIT_OK
    except engine.OllamaDown as error:
        fail(safe(str(error)) + ("" if action != "--pull" else " " + safe(engine.partial_note())))
        return EXIT_CONNECTION
    except (engine.TranslateError, OSError) as error:
        fail(safe(str(error)))
        return EXIT_FAILED
    finally:
        translate_ollama_drop((host, note), release=False)


def translate_progress(job, done: int, total: int) -> None:
    """Priebeh na stderr, len v termináli; job None = zmaž riadok."""
    if not is_terminal(sys.stderr):
        return
    if job is None:
        sys.stderr.write("\r\033[K")
    else:
        eta = job.eta()
        text = T("Preklad: %d/%d") % (done, total) + (T(", zostáva približne %s") % format_eta(eta) if eta is not None else "")
        sys.stderr.write("\r\033[K" + text)
    sys.stderr.flush()


def cmd_translate_main(args: list[str]) -> int:
    if args[:1] in (["--help"], ["-h"], ["help"]) or {"--help", "-h"} & set(args):
        print(help_text("translate"))
        return EXIT_OK
    positional, options = parse("translate", args, {"--json", "--status", "--resume", "--save-partial", "--tracks", "--no-start-ollama", "--help", "-h",
                                                    "--models", "--yes", "-y"},
                                valued=("--to", "--from", "--tone", "--model", "--glossary", "--track", "--pull", "--remove"))
    engine = translate_engine()
    last = lambda name: (options.get(name) or [None])[-1]  # noqa: E731
    as_json = bool(options.get("--json"))
    actions = [name for name in ("--models", "--pull", "--remove") if name in options]
    if actions:   # voľby, nie slová: „rscc translate models“ ostáva prekladom súboru s týmto menom
        allowed = {"--models": {"--json"}, "--pull": {"--yes", "-y", "--no-start-ollama"}, "--remove": {"--yes", "-y", "--no-start-ollama"}}
        if positional or len(actions) > 1 or set(options) - {actions[0]} - allowed[actions[0]]:
            raise UsageError(T("translate: --models, --pull a --remove sa nedajú spojiť so súbormi ani s prekladom."))
        if actions[0] == "--models":
            return cmd_translate_models(engine, as_json)
        return cmd_translate_model(engine, actions[0], last(actions[0]), bool(options.get("--yes") or options.get("-y")),
                                   not options.get("--no-start-ollama") and translate_ollama_auto())
    if options.get("--yes") or options.get("-y"):
        raise UsageError(T("translate: --models, --pull a --remove sa nedajú spojiť so súbormi ani s prekladom."))
    if options.get("--status"):
        if positional:
            raise UsageError(T("translate: --status sa nedá spojiť so súbormi."))
        info = engine.status(model=last("--model"))
        if as_json:
            print(json.dumps({"command": "translate status", **info}, ensure_ascii=False))
        else:
            print("\n".join(safe(line) for line in translate_status_lines(info, engine)))
        return EXIT_CONNECTION if info["state"] == "not_running" else (EXIT_OK if info["state"] == "ready" else EXIT_FAILED)
    if not positional:
        raise UsageError(T("Použitie: rscc translate SÚBOR… --to JAZYK (pomoc: rscc translate --help)"))
    if options.get("--tracks"):
        if len(options) > (2 if options.get("--json") else 1):
            raise UsageError(T("translate: --tracks sa nedá spojiť s inými voľbami."))
        listed = [local_file("translate", p) for p in positional]
        missing = next((p for p in listed if not os.path.isfile(p)), None)
        if missing is not None:
            fail(T("%s: neexistuje") % missing)
            return EXIT_FAILED
        return cmd_translate_tracks(engine, listed, as_json)
    wanted_track = None
    if last("--track") is not None:
        if len(positional) != 1:
            raise UsageError(T("translate: --track patrí len k jednému videu."))
        text = last("--track")
        if not text.isascii() or not text.isdigit() or int(text) >= 500:
            raise UsageError(T("translate: --track musí byť číslo stopy (rscc translate --tracks VIDEO)."))
        wanted_track = int(text)
    if not last("--to"):
        raise UsageError(T("translate: chýba --to (cieľový jazyk, napríklad --to en)."))
    try:
        engine.normalize_language(last("--to"))
        if last("--from"):
            engine.normalize_language(last("--from"))
    except ValueError as error:
        raise UsageError(str(error)) from None
    if last("--tone") not in (None, "formal", "informal"):
        raise UsageError(T("Tón môže byť formal alebo informal."))
    glossary = None
    if last("--glossary"):
        try:
            glossary = engine.load_glossary(local_file("translate", last("--glossary")))
        except engine.TranslateError as error:
            raise UsageError(str(error)) from None
    paths = [local_file("translate", p) for p in positional]
    missing = next((p for p in paths if not os.path.isfile(p)), None)
    if missing is not None:
        fail(T("%s: neexistuje") % missing)
        return EXIT_FAILED
    code = engine.normalize_language(last("--to"))[0]
    state_base = data_dir()
    if options.get("--save-partial"):   # doterajší preklad ako súbor „… (sk, čiastočný).…“; stav ostáva
        results = []
        for path in paths:
            try:
                track = translate_track(engine, path, wanted_track, last("--from"), code, translate_tools()) if engine.file_kind(path) == "mkv" else None
                state_file = engine.state_path(str(state_base), path, code, track)
                engine.prepare_state_folder(os.path.dirname(state_file))
                if not os.path.exists(state_file):
                    raise engine.TranslateError(T("Pre tento súbor a jazyk nie je uložený rozpracovaný preklad."))
                job = engine.Job(path, code, state=engine.load_state(state_file, path))
                results.append({"file": path, "ok": True, "created": [job.save_partial()]})
            except (engine.TranslateError, OSError, ValueError) as error:
                results.append({"file": path, "ok": False, "error": str(error)})
        return result_lines("translate", results, as_json)
    held = None
    auto = not options.get("--no-start-ollama") and translate_ollama_auto()
    try:   # Ollamu spustíme na čas prekladu a potom zastavíme (len ak sme ju spustili my); bežiacu si len podržíme
        held = translate_ollama_hold(engine, auto)
    except engine.OllamaDown as error:
        fail(str(error))
        return EXIT_CONNECTION
    except engine.TranslateError as error:
        fail(str(error))
        return EXIT_FAILED
    try:
        info = engine.status(model=last("--model"))
        if info["state"] != "ready":
            fail(info["message"])
            return EXIT_CONNECTION if info["state"] == "not_running" else EXIT_FAILED
        results: list[dict] = []
        tools = translate_tools()
        for path in paths:
            job = None
            try:
                track = translate_track(engine, path, wanted_track, last("--from"), code, tools)
                state_file = engine.state_path(str(state_base), path, code, track)
                engine.prepare_state_folder(os.path.dirname(state_file))
                state = engine.load_state(state_file, path) if options.get("--resume") else None
                if options.get("--resume") and state is None:
                    raise engine.TranslateError(T("Pre tento súbor a jazyk nie je uložený rozpracovaný preklad."))
                job = engine.Job(path, last("--to"), source_lang=last("--from"), tone=last("--tone"), model=info["model"],
                                 glossary=glossary, state=state, autosave=state_file, track=track, tools=tools,
                                 ui=LANG_CODE, notify=lambda text: translate_note(text))
                try:
                    made = mkv_run(lambda _progress, cancel, job=job: job.run(
                        lambda done, total, _text, job=job: translate_progress(job, done, total), cancel))
                finally:
                    translate_progress(None, 0, 0)
                with contextlib.suppress(OSError):
                    os.remove(state_file)
                results.append({"file": path, "ok": True, "created": [made]})
                if job.warning:
                    results[-1].update(warning=job.warning, note=job.warning)
            except engine.ToolMissing:
                results.append({"file": path, "ok": False, "error": translate_tools_missing()})
            except (engine.TranslateError, OSError, ValueError) as error:   # ValueError: neplatný vstup (napr. nečitateľný text) – nikdy výpis chyby
                if job is not None:
                    job.save_now()   # rozpracované ostáva uložené: pokračovanie cez --resume
                note = (" " + T("Rozpracovaný preklad je uložený (%d z %d); pokračujte cez --resume.") % (job.done, job.total)) if job is not None and job.done else ""
                results.append({"file": path, "ok": False, "error": str(error) + note})
        return result_lines("translate", results, as_json)
    finally:
        translate_ollama_drop(held)


def translate_state_path(base: Path, source: str, code: str, track: int | None = None) -> Path:
    """Súbor s rozpracovaným prekladom (rovnaké meno ako v okne Qt): <base>/translate/<hash zdroja>-<jazyk>.json; film aj so stopou."""
    return Path(translate_engine().state_path(str(base), source, code, track))


class TranslateServe(CastServe):
    """`rscc translate-serve`: jadro prekladu pre appku na macOS (JSON riadky). Požiadavky: status, saved, start, stop, quit.
    Udalosti: status, saved, progress, finished, failed, error. Naraz beží najviac jedna úloha."""

    def __init__(self, stdin, stdout, engine):
        super().__init__(stdin, stdout, engine)
        self.cancel = threading.Event()
        self.worker: threading.Thread | None = None
        hooks = translate_test_hooks()   # len pre testy: falošná Ollama na inom porte
        self.client = engine.Ollama(port=hooks[0]) if hooks else None
        self.closing = False
        self.hosts: dict = {}
        self.hosts_lock = threading.Lock()
        self.lease_cancel = threading.Event()
        self.lease_held = False
        self.lease_queue: "queue.Queue" = queue.Queue()
        self.lease_thread: threading.Thread | None = None
        self.job_auto = True
        self.pull_cancel = threading.Event()
        self.pull_thread: threading.Thread | None = None
        # Overovanie slovníka: najviac jeden pracovník naraz a najviac jedna čakajúca požiadavka (najnovšia vyhráva).
        self.glossary_lock = threading.Lock()
        self.glossary_pending: list | None = None
        self.glossary_thread: threading.Thread | None = None

    @property
    def host(self):
        """Ollama pre port tohto jadra (skutočný pevný port; pri teste falošný server a vlastný „program“, nikdy sa nehľadá skutočný)."""
        key = self.client.port if self.client is not None else 0
        with self.hosts_lock:   # dva súbežné prvé použitia by pridali poslucháča dvakrát
            if key not in self.hosts:
                item = translate_host(self.engine)
                if self.closing:
                    item.closed = True
                item.add_listener(self.ollama_state)
                self.hosts[key] = item
            return self.hosts[key]

    def request_glossary(self, path) -> None:
        """Zaradí overenie slovníka: beží jedno vlákno; kým overuje, nové požiadavky len prepisujú čakajúcu (staršie sa zahodia),
        takže zahltenie požiadavkami nevyrobí viac vlákien ani frontu."""
        with self.glossary_lock:
            self.glossary_pending = [path]
            if self.glossary_thread is not None:
                return
            self.glossary_thread = threading.Thread(target=self.glossary_worker, daemon=True)
            self.glossary_thread.start()

    def glossary_worker(self) -> None:
        while True:
            with self.glossary_lock:
                item, self.glossary_pending = self.glossary_pending, None
                if item is None:
                    self.glossary_thread = None
                    return
            try:
                self.check_glossary(item[0])
            except BaseException:   # aj keď zlyhá odoslanie odpovede: vlákno sa musí uvoľniť, inak by sa overovanie už nikdy nespustilo
                with self.glossary_lock:
                    self.glossary_thread = None
                raise

    def shutdown(self) -> None:
        """Najviac ~6 s (appka po 8 s zabije jadro SIGKILL): úloha sa zruší a Ollama sa zastavuje súbežne s tým, ako úloha ukladá stav."""
        end = time.monotonic() + 6.0
        if threading.current_thread() is threading.main_thread():
            for name in ("SIGTERM", "SIGHUP"):   # appka po zavretí stdin posiela SIGTERM: nesmie prerušiť upratovanie
                if getattr(signal, name, None) is not None:
                    with contextlib.suppress(ValueError, OSError):
                        signal.signal(getattr(signal, name), signal.SIG_IGN)
        self.cancel.set()
        self.pull_cancel.set()
        with self.hosts_lock:   # odteraz sa nič nespustí, ani v hostovi, ktorý ešte len vznikne
            self.closing = True
            hosts = list(self.hosts.values())
        self.lease_cancel.set()
        stoppers = []
        for item in hosts:
            item.remove_listener(self.ollama_state)
            thread = threading.Thread(target=item.shutdown, daemon=True)   # Ollama, ktorú sme spustili my, sa zastaví (aj keď stdin sa zavrel)
            thread.start()
            stoppers.append(thread)
        lease = self.lease_thread
        if lease is not None and lease is not threading.current_thread():
            self.lease_queue.put(("end",))
            lease.join(timeout=max(0.1, min(5.0, end - time.monotonic())))
        worker = self.worker
        if worker is not None and worker is not threading.current_thread():
            worker.join(timeout=max(0.1, min(3.0, end - time.monotonic())))   # úloha pri zrušení uloží rozpracovaný stav
        if self.pull_thread is not None and self.pull_thread is not threading.current_thread():
            self.pull_thread.join(timeout=max(0.1, min(2.0, end - time.monotonic())))
        for thread in stoppers:
            thread.join(timeout=max(0.1, end - time.monotonic()))

    def ollama_state(self, state: str) -> None:
        self.emit({"event": "ollama", "state": state})

    def lease_op(self, op: tuple) -> None:
        """Operácie s Ollamou idú jedna po druhej v jednom vlákne (poradie požiadaviek sa zachová, vlákien nie je viac)."""
        with self.lock:
            if self.lease_thread is None:
                self.lease_thread = threading.Thread(target=self.lease_loop, daemon=True)
                self.lease_thread.start()
        self.lease_queue.put(op)

    def lease_loop(self) -> None:
        while True:
            op = self.lease_queue.get()
            if op[0] == "end":
                return
            if self.closing:
                continue
            try:
                if op[0] == "acquire":
                    self.ollama_acquire(op[1])
                elif op[0] == "release":
                    self.ollama_release()
                elif op[0] == "keep":
                    self.host.keep()
                elif op[0] == "stop":
                    self.host.stop_now()
            except Exception as problem:   # noqa: BLE001 – chyba jednej operácie nesmie zastaviť ďalšie
                self.error(T("Príkaz zlyhal: %s") % problem)

    def ollama_acquire(self, auto: bool) -> None:
        """Appka drží Ollamu pre svoje úlohy (dialóg, front): spustí ju, ak treba. Výsledok: udalosť ollama so stavom started_by_us/external,
        alebo failed s textom. Zámok je na spojenie JEDEN (nepočíta sa): ďalší ollama_acquire, kým je držaný, len zopakuje aktuálny stav;
        appka (OllamaKeeper) posiela ollama_release až po poslednej úlohe, takže počty sa nikdy nerozídu."""
        with self.lock:
            held = self.lease_held
        if held:
            snapshot = self.host.snapshot()
            self.emit({"event": "ollama", "state": "started_by_us" if snapshot["ours"] else "external"})
            return
        self.lease_cancel = cancel = threading.Event()
        try:
            self.host.acquire(cancel, auto)
        except Exception as problem:   # noqa: BLE001 – ukáže sa ako udalosť
            text = str(problem) if isinstance(problem, self.engine.TranslateError) else f"{type(problem).__name__}: {problem}"
            self.emit({"event": "ollama", "state": "failed", "cancelled": isinstance(problem, self.engine.Cancelled), "message": text[:300]})
            return
        with self.lock:
            self.lease_held = True

    def ollama_release(self) -> None:
        with self.lock:
            held, self.lease_held = self.lease_held, False
        if held:
            self.host.release()

    def base_dir(self, request: dict) -> Path:
        given = request.get("state_dir")
        if given is None:
            return data_dir()
        if not isinstance(given, str) or not os.path.isabs(given) or "\0" in given or len(given) > 4096:
            raise ValueError(T("Cesta musí byť absolútna a ukazovať na bežný súbor."))
        return Path(given)

    def source_file(self, value) -> str:
        if not isinstance(value, str) or not os.path.isabs(value) or "\0" in value or len(value) > 4096:
            raise ValueError(T("Cesta musí byť absolútna a ukazovať na bežný súbor."))
        try:
            ok = stat.S_ISREG(os.lstat(value).st_mode)
        except OSError:
            ok = False
        if not ok:
            raise ValueError(T("Súbor sa nedá otvoriť: %s") % os.path.basename(value)[:60])
        return value

    @staticmethod
    def track_of(request: dict) -> int | None:
        """Číslo stopy filmu z požiadavky (alebo None); neplatná hodnota je chyba."""
        value = request.get("track")
        if value is None:
            return None
        if not isinstance(value, int) or isinstance(value, bool) or not 0 <= value < 500:
            raise ValueError(T("Neplatná hodnota: %s") % "track")
        return value

    def pages_from_file(self, request: dict, base: Path) -> list[str] | None:
        """Texty strán od appky (PDF a obrázky, ktoré appka prečítala sama – PDFKit a Vision): súbor v priečinku stavov s presným
        tvarom mena `extract-<hex>.txt`, bežný súbor tohto používateľa, strany oddelené znakom \f. Priečinok sa najprv overí
        (vlastník, práva 0700); súbor sa otvorí bez nasledovania odkazu a overí sa až otvorený deskriptor (bežný súbor, náš
        používateľ, veľkosť). Po prečítaní sa zmaže, aj keď je obsah zlý; súbor, ktorý overením neprešiel (odkaz, cudzí vlastník,
        zariadenie), sa NEMAŽE – nie je náš."""
        given = request.get("pages_file")
        if given is None:
            return None
        folder = os.path.join(str(base), "translate")
        if (not isinstance(given, str) or not os.path.isabs(given) or "\0" in given or len(given) > 4096
                or os.path.dirname(given) != folder or not re.fullmatch(r"extract-[0-9a-f]{8,64}\.txt", os.path.basename(given))):
            raise ValueError(T("Cesta musí byť absolútna a ukazovať na bežný súbor."))
        self.engine.prepare_state_folder(folder)
        limit = 2 * self.engine.media.MAX_TEXT_BYTES
        descriptor = -1
        foreign = False
        try:
            before = os.lstat(given)
            if stat.S_ISLNK(before.st_mode):   # Windows nemá O_NOFOLLOW: odkaz by sa inak nasledoval
                foreign = True
                raise OSError("a link")
            descriptor = os.open(given, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_CLOEXEC", 0) | getattr(os, "O_BINARY", 0))
            info = os.fstat(descriptor)
            if (not stat.S_ISREG(info.st_mode) or (hasattr(os, "getuid") and info.st_uid != os.getuid())
                    or (before.st_ino and info.st_ino and (before.st_dev, before.st_ino) != (info.st_dev, info.st_ino))):
                foreign = True
                raise OSError("not our regular file")
            if info.st_size > limit:
                raise OSError("too big")
            data = b""
            while len(data) <= limit:
                chunk = os.read(descriptor, 1 << 20)
                if not chunk:
                    break
                data += chunk
            if len(data) > limit:
                raise OSError("too big")
            text = data.decode("utf-8")
        except (OSError, UnicodeDecodeError):
            if descriptor >= 0 and not foreign:   # súbor je náš, len zlý obsah alebo veľkosť: zmaže sa
                os.close(descriptor)   # Windows otvorený súbor zmazať nedovolí
                descriptor = -1
                with contextlib.suppress(OSError):
                    os.remove(given)
            raise ValueError(T("Súbor sa nedá otvoriť: %s") % os.path.basename(given)[:60]) from None
        finally:
            if descriptor >= 0:
                with contextlib.suppress(OSError):
                    os.close(descriptor)
        with contextlib.suppress(OSError):
            os.remove(given)
        return self.engine.media.split_pages(text)

    def handle(self, cmd: str, request: dict) -> bool:
        if cmd == "quit":
            return True
        if cmd == "stop":
            self.cancel.set()
            self.lease_cancel.set()
            return False
        if cmd == "ollama_acquire":
            self.lease_op(("acquire", translate_ollama_auto(request.get("auto"))))
            return False
        if cmd == "ollama_release":
            self.lease_op(("release",))
            return False
        if cmd == "ollama_keep":
            self.lease_op(("keep",))
            return False
        if cmd == "ollama_stop":
            self.lease_op(("stop",))
            return False
        if cmd in ("pull", "remove"):   # len po potvrdení v okne appky
            model = request.get("model")
            if not isinstance(model, str) or not 0 < len(model) <= 200:
                self.error(T("Neplatná hodnota: %s") % "model")
                return False
            auto = translate_ollama_auto(request.get("auto"))
            custom = request.get("custom") is True   # model mimo katalógov (meno zadal používateľ)
            if cmd == "remove":
                threading.Thread(target=self.remove_model, args=(model, auto, custom), daemon=True).start()
                return False
            if self.pull_thread is not None and self.pull_thread.is_alive():
                self.emit({"event": "pull", "model": model, "state": "failed", "cancelled": False,
                           "message": T("Už sa sťahuje iný model. Počkajte, kým sa skončí.")})
                return False
            self.pull_cancel = threading.Event()
            self.pull_thread = threading.Thread(target=self.pull_model, args=(model, auto, self.pull_cancel, custom), daemon=True)
            self.pull_thread.start()
            return False
        if cmd == "pull_stop":
            self.pull_cancel.set()
            return False
        if cmd == "unfinished_delete":   # len po potvrdení v okne appky
            threading.Thread(target=self.delete_unfinished, daemon=True).start()
            return False
        if cmd == "tracks":
            try:
                path = self.source_file(request.get("path"))
            except ValueError as problem:
                self.error(str(problem))
                return False
            tag = request.get("tag")
            tag = tag if isinstance(tag, int) and not isinstance(tag, bool) and 0 <= tag < 1 << 31 else 0
            threading.Thread(target=self.send_tracks, args=(path, tag), daemon=True).start()
            return False
        if cmd == "status":
            model = request.get("model")
            if model is not None and (not isinstance(model, str) or len(model) > 200):
                self.error(T("Neplatná hodnota: %s") % "model")
                return False
            threading.Thread(target=self.send_status, args=(model,), daemon=True).start()
            return False
        if cmd == "saved":
            try:
                path, base = self.source_file(request.get("path")), self.base_dir(request)
                code = self.engine.normalize_language(request.get("target"))[0]
                track = self.track_of(request)
            except (ValueError, TypeError) as problem:
                self.error(str(problem))
                return False
            tag = request.get("tag")
            tag = tag if isinstance(tag, int) and not isinstance(tag, bool) and 0 <= tag < 1 << 31 else 0
            threading.Thread(target=self.find_saved, args=(path, code, base, tag, track), daemon=True).start()
            return False
        if cmd == "start":
            self.start(request)
            return False
        if cmd == "check_glossary":
            # Slovník vybraný v okne sa overí tým istým čítačom ako pri preklade; odpoveď „glossary“ nesie počet položiek alebo chybu.
            self.request_glossary(request.get("path"))
            return False
        if cmd == "glossary_read":
            self.glossary_read(request)
            return False
        if cmd == "glossary_write":
            self.glossary_write(request)
            return False
        if cmd == "partial":
            try:
                path, base = self.source_file(request.get("path")), self.base_dir(request)
                code = self.engine.normalize_language(request.get("target"))[0]
                track = self.track_of(request)
            except (ValueError, TypeError) as problem:
                self.error(str(problem))
                return False
            if self.worker is not None and self.worker.is_alive():
                self.error(T("Preklad už beží."))
                return False
            self.worker = threading.Thread(target=self.save_partial, args=(path, code, base, track), daemon=True)
            self.worker.start()
            return False
        self.error(T("Neznámy príkaz: %s") % cmd[:40])
        return False

    def pull_model(self, model: str, auto: bool, cancel: threading.Event, custom: bool = False) -> None:
        engine = self.engine
        last = [0.0, -1]

        def progress(done: int, total: int, percent: int) -> None:
            now = time.monotonic()
            if percent != last[1] or now - last[0] >= 0.3:
                last[:] = [now, percent]
                self.emit({"event": "pull", "model": model, "state": "progress", "done": done, "total": total, "percent": percent})
        try:
            engine.pull_model(model, self.host, self.client or engine.Ollama(), progress, cancel, auto, custom)
        except Exception as problem:   # noqa: BLE001 – každá chyba sa ukáže ako udalosť
            cancelled = isinstance(problem, engine.Cancelled) or cancel.is_set()
            text = str(problem) if isinstance(problem, engine.TranslateError) else f"{type(problem).__name__}: {problem}"
            if cancelled:
                text = T("Sťahovanie zrušené.") + " " + engine.partial_note()
            elif isinstance(problem, engine.OllamaDown):
                text += " " + engine.partial_note()
            self.emit({"event": "pull", "model": model, "state": "failed", "cancelled": cancelled, "message": text[:600]})
            return
        self.emit({"event": "pull", "model": model, "state": "finished"})

    def remove_model(self, model: str, auto: bool, custom: bool = False) -> None:
        engine, message = self.engine, ""
        try:
            engine.delete_model(model, self.host, self.client or engine.Ollama(), self.cancel, auto, custom)
        except Exception as problem:   # noqa: BLE001 – každá chyba sa ukáže ako udalosť
            message = (str(problem) if isinstance(problem, engine.TranslateError) else f"{type(problem).__name__}: {problem}")[:600]
        self.emit({"event": "removed", "model": model, "ok": not message, "message": message})

    def delete_unfinished(self) -> None:
        engine, message, freed, kept = self.engine, "", 0, 0
        try:
            freed, kept = engine.delete_unfinished(self.host.port, self.host.lock_folder)
        except Exception as problem:   # noqa: BLE001 – každá chyba sa ukáže ako udalosť
            message = (str(problem) if isinstance(problem, engine.TranslateError) else f"{type(problem).__name__}: {problem}")[:600]
        self.emit({"event": "unfinished", "ok": not message, "freed": freed, "kept": kept, "message": message})

    def check_glossary(self, path) -> None:
        entries, message, found = 0, "", {}
        try:
            found = self.engine.load_glossary(self.glossary_source(path))
            entries = len(found)
        except (ValueError, TypeError, self.engine.TranslateError) as problem:
            message = str(problem)[:300]
        except Exception as problem:   # noqa: BLE001 – overenie nesmie zhodiť jadro
            message = f"{type(problem).__name__}: {problem}"[:300]
        # "map": obsah pre appku, aby celá dávka prekladala so slovníkom, aký bol pri spustení.
        self.emit({"event": "glossary", "path": path if isinstance(path, str) else "", "entries": entries, "message": message, "map": found})

    def glossary_source(self, value) -> str:
        """Ako `source_file`, ale odkaz sa nasleduje: editor slovníka číta a prepisuje jeho cieľ, odkaz ostane."""
        link = isinstance(value, str) and os.path.isabs(value) and "\0" not in value and os.path.islink(value)
        return self.source_file(os.path.realpath(value) if link else value)

    def glossary_read(self, request: dict) -> None:
        """Pre editor slovníka v appke: riadky súboru, dvojice a odtlačok obsahu (alebo chyba s číslom riadku). `invalid` = prečo
        by ho preklad odmietol (limity). Odpovedá hneď, pred ďalším príkazom."""
        answer = {"event": "glossary_file", "lines": [], "rows": [], "table": False, "message": "", "hash": "", "missing": False, "invalid": ""}
        try:
            given = request.get("path")
            answer["missing"] = isinstance(given, str) and "\0" not in given and not os.path.exists(given)
            path = self.glossary_source(given)
            answer["hash"] = self.engine.glossary_hash(path)
            answer["lines"], answer["rows"], answer["table"] = self.engine.read_glossary(path)
            try:
                self.engine.load_glossary(path)
            except self.engine.TranslateError as problem:
                answer["invalid"] = str(problem)[:300]
        except (ValueError, TypeError, self.engine.TranslateError) as problem:
            answer["message"] = str(problem)[:300]
        self.emit(answer)

    def glossary_write(self, request: dict) -> None:
        """Uloží slovník z editora: do `path`, alebo ako nový súbor `name` v priečinku `folder` (nič existujúce neprepíše).
        `hash` = odtlačok z čítania súboru `path` (pri kópii z tabuľky `source`): iný obsah sa neprepíše, odpoveď má `changed`."""
        path, message, changed, gone = "", "", False, False
        try:
            lines, rows = request.get("lines"), request.get("rows")
            if not (isinstance(lines, list) and all(isinstance(x, str) for x in lines) and isinstance(rows, list)
                    and all(isinstance(r, list) and len(r) == 3 and (r[0] is None or isinstance(r[0], int))
                            and isinstance(r[1], str) and isinstance(r[2], str) for r in rows)):
                raise ValueError("rows")
            expected = request.get("hash") if isinstance(request.get("hash"), str) else None
            # Najprv zmena na disku: zmazaný, presunutý či premenovaný súbor má ponúknuť uloženie inam, nie zlyhať.
            read = request.get("path") if request.get("path") is not None else request.get("source")
            if expected is not None and isinstance(read, str) and os.path.isabs(read) and "\0" not in read:
                gone = not os.path.isfile(read)
                self.engine.check_unchanged(os.path.realpath(read), expected)
            if request.get("path") is not None:
                self.engine.write_glossary(self.glossary_source(request["path"]), lines, rows, expected)
                path = request["path"]   # odkaz ostane v nastaveniach odkazom: vracia sa cesta, ktorú appka poslala
            else:
                folder, name = request.get("folder"), request.get("name")
                if not (isinstance(folder, str) and os.path.isabs(folder) and isinstance(name, str) and name):
                    raise ValueError("folder")
                if request.get("source") is not None:
                    self.engine.check_unchanged(self.glossary_source(request["source"]), expected)
                path = self.engine.write_new_glossary(folder, name, lines, rows)
        except self.engine.GlossaryChanged as problem:
            message, changed = str(problem), True
        except OSError as problem:
            message = problem.strerror or ""
        except self.engine.TranslateError as problem:
            message = str(problem)[:300]
        except (ValueError, TypeError) as problem:
            text = str(problem)   # veta pre používateľa ostane; vnútorné slovo („rows“) nie: appka ukáže „Slovník sa nepodarilo uložiť.“
            message = text[:300] if " " in text else ""
        ok = bool(path) and not message and not changed
        self.emit({"event": "glossary_written", "path": path if ok else "", "message": message, "changed": changed, "gone": changed and gone})

    def send_status(self, model) -> None:
        try:
            info = self.engine.status(self.client, model=model)
        except Exception as problem:   # noqa: BLE001 – stav nesmie zhodiť jadro
            info = {"state": "not_running", "model": None, "installed": [], "skipped_cloud": [], "ram": None, "recommended": None,
                    "catalog": [], "message": str(problem)}
        self.emit(dict(info, event="status"))

    def send_tracks(self, path: str, tag: int) -> None:
        """Titulkové stopy filmu na výber; `missing` = chýba MKVToolNix (appka ponúkne doplnenie)."""
        event: dict = {"event": "tracks", "path": path, "tag": tag, "tracks": [], "missing": False, "message": ""}
        try:
            if self.engine.file_kind(path) != "mkv":
                raise self.engine.TranslateError(T("Formát „%s“ sa zatiaľ neprekladá (podporované: %s).") % (os.path.splitext(path)[1].lower() or "?", "mkv"))
            event["tracks"] = self.engine.subtitle_tracks(path, translate_tools())
        except self.engine.ToolMissing:
            event.update(missing=True, message=translate_tools_missing())
        except Exception as problem:   # noqa: BLE001 – zoznam stôp nesmie zhodiť jadro
            event["message"] = (str(problem) if isinstance(problem, (self.engine.TranslateError, OSError)) else f"{type(problem).__name__}: {problem}")[:300]
        self.emit(event)

    def find_saved(self, path: str, code: str, base: Path, tag: int = 0, track: int | None = None) -> None:
        done = total = 0
        try:
            self.engine.prepare_state_folder(str(translate_state_path(base, path, code, track).parent))
        except self.engine.TranslateError as problem:   # nebezpečný priečinok so stavmi; odpoveď „saved“ aj tak príde (appka na ňu čaká)
            self.error(str(problem))
            self.emit({"event": "saved", "path": path, "target": code, "done": 0, "total": 0, "tag": tag})
            return
        try:
            state = self.engine.load_state(str(translate_state_path(base, path, code, track)), path)
            if state.get("target") == code:
                done = sum(1 for t in state["translations"] if t is not None)
                total = len(state["translations"])
                if not 0 < done < total:
                    done = total = 0
        except self.engine.SourceChanged:
            with contextlib.suppress(OSError):
                os.remove(translate_state_path(base, path, code, track))
        except (self.engine.TranslateError, OSError, ValueError):
            pass
        self.emit({"event": "saved", "path": path, "target": code, "done": done, "total": total, "tag": tag})

    def save_partial(self, path: str, code: str, base: Path, track: int | None = None) -> None:
        """Doterajší preklad ako súbor „… (sk, čiastočný).…“; stav ostáva, dá sa pokračovať."""
        engine = self.engine
        try:
            state = engine.load_state(str(translate_state_path(base, path, code, track)), path)
            if state.get("target") != code:
                raise engine.TranslateError(T("Pre tento súbor a jazyk nie je uložený rozpracovaný preklad."))
            job = engine.Job(path, code, state=state)
            output = job.save_partial(self.cancel)
        except (engine.TranslateError, OSError, ValueError) as problem:
            self.emit({"event": "failed", "path": path, "cancelled": False, "message": str(problem)[:300], "saved": None, "partial": True})
            return
        self.emit({"event": "partial", "path": path, "output": output, "done": job.done, "total": job.total})

    def start(self, request: dict) -> None:
        engine = self.engine
        try:   # súbor s textom strán sa prevezme (a zmaže) ako PRVÝ krok: na žiadnej ďalšej chybovej ceste po ňom nič nezostane
            pages = self.pages_from_file(request, self.base_dir(request))
        except (ValueError, TypeError, engine.TranslateError) as problem:
            return self.error(str(problem))
        if self.worker is not None and self.worker.is_alive():
            return self.error(T("Preklad už beží."))
        try:
            path, base = self.source_file(request.get("path")), self.base_dir(request)
            track = self.track_of(request)
            target = request.get("target")
            code = engine.normalize_language(target)[0]
            source = request.get("source")
            if source is not None:
                engine.normalize_language(source)
            tone, model = request.get("tone"), request.get("model")
            if tone not in (None, "formal", "informal") or not (model is None or isinstance(model, str) and len(model) <= 200):
                raise ValueError(T("Neplatná hodnota: %s") % "tone")
            resume = request.get("resume", False)
            if not isinstance(resume, bool):
                raise ValueError(T("Neplatná hodnota: %s") % "resume")
            glossary = None
            # Pri pokračovaní s uloženým stavom platí slovník zo stavu: súbor sa nečíta (mohol byť presunutý alebo pokazený).
            if not (resume and os.path.isfile(translate_state_path(base, path, code, track))):
                if request.get("glossary_entries") is not None:   # obsah, aký mal slovník pri spustení dávky
                    glossary = request["glossary_entries"]
                    if not engine._glossary_ok(glossary):
                        raise ValueError(T("Neplatná hodnota: %s") % "glossary")
                elif request.get("glossary") is not None:
                    glossary = engine.load_glossary(self.glossary_source(request["glossary"]))
        except (ValueError, TypeError, engine.TranslateError) as problem:
            return self.error(str(problem))
        self.cancel = threading.Event()
        self.job_auto = translate_ollama_auto(request.get("auto"))
        self.worker = threading.Thread(target=self.work, args=(path, target, source, tone, model, resume, glossary, code, base, track, pages), daemon=True)
        self.worker.start()

    def work(self, path, *rest) -> None:
        """Úloha s Ollamou: drží ju po celý čas (ak treba a smie, najprv ju spustí), aby ju iný proces nezastavil pod rukami;
        po úlohe ju uvoľní (zastaví sa len taká, čo sme spustili my). Pri vypnutom spúšťaní chybu „nebeží“ ohlási sám preklad."""
        leased = False
        try:
            try:
                self.host.acquire(self.cancel, self.job_auto)
                leased = True
            except Exception as problem:   # noqa: BLE001 – ukáže sa ako udalosť „failed“
                if self.job_auto or not isinstance(problem, self.engine.OllamaDown):
                    text = str(problem) if isinstance(problem, self.engine.TranslateError) else f"{type(problem).__name__}: {problem}"
                    self.emit({"event": "failed", "path": path, "cancelled": isinstance(problem, self.engine.Cancelled), "message": text[:300],
                               "saved": None, "missing_tool": False})
                    return
            self.work_job(path, *rest)
        finally:
            if leased:
                self.host.release()

    def send_progress(self, path: str, preview, done: int, total: int, eta: int | None = None, last: str = "") -> None:
        """Udalosť „progress“; „text“ (nepovinný) = novo hotové úseky ako obyčajný text pre okno s prekladom naživo. Veľa textu
        sa pošle vo viacerých udalostiach; „cut“ = začiatok sa vynechal."""
        pieces, cut = preview.take()
        for index, piece in enumerate(pieces or [""]):
            event = {"event": "progress", "path": path, "done": done, "total": total, "percent": min(99, done * 100 // max(1, total)),
                     "eta": eta, "last": last}
            if piece:
                event["text"] = piece
            if cut and index == 0:
                event["cut"] = True
            self.emit(event)

    def work_job(self, path, target, source, tone, model, resume, glossary, code, base, track=None, pages=None) -> None:
        engine, cancel = self.engine, self.cancel
        job = preview = None
        state_file = translate_state_path(base, path, code, track)

        def notify(text: str) -> None:   # rozbaľovanie titulkov, čítanie a rozpoznávanie textu: ešte nie je žiadny úsek
            self.emit({"event": "progress", "path": path, "done": 0, "total": 0, "percent": 0, "eta": None, "last": str(text)[:200]})
        try:
            engine.prepare_state_folder(str(state_file.parent))
            if engine.file_kind(path) == "mkv" and track is None:   # appka stopu posiela vždy; bez nej sa vezme predvolená
                track = translate_track(engine, path, None, source, code, translate_tools())
                state_file = translate_state_path(base, path, code, track)
            state = engine.load_state(str(state_file), path) if resume else None
            job = engine.Job(path, target, source, tone, model, client=self.client, glossary=glossary, state=state, autosave=str(state_file),
                             track=track, pages=pages, tools=translate_tools(), cancel=cancel, notify=notify, ui=LANG_CODE)
            preview = engine.Preview(job)

            def progress(done: int, total: int, last: str) -> None:
                eta = job.eta()
                sentence = " ".join(str(last).split())
                self.send_progress(path, preview, done, total, round(eta) if eta is not None else None,
                                   sentence[:117] + "…" if len(sentence) > 120 else sentence)
            self.send_progress(path, preview, job.done, job.total)   # pri pokračovaní aj s tým, čo je už preložené
            output = job.run(progress, cancel)
        except Exception as problem:   # noqa: BLE001 – každá chyba sa ukáže ako udalosť; pád vlákna nesmie vyzerať ako úspech
            cancelled = isinstance(problem, engine.Cancelled)
            saved = None
            if job is not None and 0 < job.done < job.total:
                try:
                    engine.prepare_state_folder(str(state_file.parent))
                    engine.save_state(job.state, str(state_file))
                    saved = {"done": job.done, "total": job.total}
                except (OSError, ValueError, TypeError, engine.TranslateError):
                    saved = None
            if preview is not None and preview.next < job.done:   # úseky hotové po poslednom hlásení (zrušené uprostred skupiny)
                self.send_progress(path, preview, job.done, job.total)
            missing = isinstance(problem, engine.ToolMissing)
            message = translate_tools_missing() if missing else str(problem) if isinstance(problem, engine.TranslateError) else f"{type(problem).__name__}: {problem}"
            self.emit({"event": "failed", "path": path, "cancelled": cancelled, "message": message[:600 if missing else 300], "saved": saved, "missing_tool": missing})
            return
        with contextlib.suppress(OSError):
            os.remove(state_file)
        self.emit({"event": "finished", "path": path, "output": output, "warning": job.warning or ""})


def cmd_translate_serve(args: list[str]) -> int:
    positional, options = parse("translate-serve", args, {"--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("translate-serve"))
        return EXIT_OK
    if positional:
        raise UsageError(T("Použitie: rscc translate-serve"))
    old = terminate_as_interrupt()   # appka na macOS ukončuje potomka cez SIGTERM
    try:
        return TranslateServe(sys.stdin.buffer, sys.stdout, translate_engine()).run()
    except KeyboardInterrupt:
        return EXIT_OK
    finally:
        restore_signals(old)


# MARK: - Cloud cez rclone (rsc_cloud.py) -----------------------------------------------------------

CLOUD_EN = {
    "Použitie: rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about (pomoc: rscc cloud --help)":
        "Usage: rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about (help: rscc cloud --help)",
    "Použitie: rscc cloud-serve": "Usage: rscc cloud-serve",
    "Bez prípravy, ale Google pre tento kľúč obmedzuje nové prihlásenia a počas roka 2026 ho ruší, takže vás môže odmietnuť.":
        "No preparation, but Google limits new sign-ins for this key and is retiring it during 2026, so it may refuse you.",
    "Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč.":
        "If Google says the app has reached its sign-in limit, cancel and use your own key.",
    "Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame oficiálnu appku Google Drive; disk sa potom ukáže medzi cloudovými úložiskami.":
        "Connecting Google Drive through rclone may not work. The sign-in is decided by Google and rclone; Rsync Commander has no influence on it. We recommend the official Google Drive app; the disk then appears among the cloud storages.",
    "Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame vlastný kľúč.":
        "Connecting Google Drive through rclone may not work. The sign-in is decided by Google and rclone; Rsync Commander has no influence on it. We recommend your own key.",
    "cloud: %s: treba cestu v cloude (MENO:cesta).": "cloud: %s: a path in the cloud is needed (NAME:path).",
    "cloud copy: práve jedna strana musí byť v cloude (MENO:cesta) a druhá miestna cesta.":
        "cloud copy: exactly one side must be in the cloud (NAME:path) and the other a local path.",
    "cloud: chýba názov zdroja alebo služba.": "cloud: the storage name or the service is missing.",
    "cloud add s3: treba --provider, --access-key a tajný kľúč (--secret-stdin alebo výzva).":
        "cloud add s3: --provider, --access-key and the secret key (--secret-stdin or the prompt) are needed.",
    "cloud add protondrive: treba --user a heslo (--secret-stdin alebo výzva).":
        "cloud add protondrive: --user and the password (--secret-stdin or the prompt) are needed.",
    "Tajný údaj sa nezadáva ako argument príkazu (bolo by ho vidno v zozname procesov). Napíšte ho na výzvu, alebo ho pošlite na stdin s --secret-stdin.":
        "A secret is never given as a command argument (it would be visible in the process list). Type it at the prompt or send it on stdin with --secret-stdin.",
    "Tajný údaj: ": "Secret: ",
    "Na vstupe nie je tajný údaj.": "There is no secret on the input.",
    "Tajný údaj sa tu nedá opýtať (vstup nie je terminál). Pošlite ho na stdin s --secret-stdin.":
        "The secret cannot be asked here (the input is not a terminal). Send it on stdin with --secret-stdin.",
    "Služba %s je experimentálna (rclone ju má v beta verzii).": "The service %s is experimental (rclone has it in beta).",
    "Otvorte tento odkaz v prehliadači a prihláste sa: %s": "Open this link in a browser and sign in: %s",
    "Prehliadač sa otvorí sám; prihláste sa a povoľte prístup. Potom sa vráťte sem.":
        "The browser opens by itself; sign in and allow the access. Then come back here.",
    "Zdroj „%s“ je pridaný.": "The storage “%s” was added.",
    "Zdroj „%s“ je odstránený (súbory v cloude ostali).": "The storage “%s” was removed (the files in the cloud stay).",
    "Zmazať %s z cloudu natrvalo? Napíšte meno zdroja na potvrdenie: ": "Delete %s from the cloud for good? Type the storage name to confirm: ",
    "Odstrániť zdroj „%s“ z appky? Súbory v cloude ostanú. [a/N] ": "Remove the storage “%s” from the app? The files in the cloud stay. [y/N] ",
    "Nezmazané.": "Not deleted.",
    "Cloudové úložisko sa tu nepoužíva (cloud://…): použite `rscc cloud` alebo okno appky.":
        "Cloud storage is not used here (cloud://…): use `rscc cloud` or the app window.",
    "Otázka: %s": "Question: %s",
    "  %d) %s": "  %d) %s",
    "Vaša voľba [%s]: ": "Your choice [%s]: ",
    "Zmazané: %s": "Deleted: %s",
    "Vytvorené: %s": "Created: %s",
    "Premenované: %s": "Renamed: %s",
    "Skopírované: %s (%s, %d súborov)": "Copied: %s (%s, %d files)",
    "Voľné: %s z %s": "Free: %s of %s",
    "Služba voľné miesto nehlási.": "The service does not report free space.",
    "rclone: %s": "rclone: %s",
    "rclone: nenájdený": "rclone: not found",
    "(žiadne zdroje)": "(no storages)",
    "Zdroje v cloude:": "Cloud storages:",
    "  … zahodených %d položiek s nevhodným menom": "  … %d entries with an unsuitable name were left out",
    "  … výpis je skrátený": "  … the listing is truncated",
    "Neznámy príkaz: %s": "Unknown command: %s",
    "Prenos už beží.": "A transfer is already running.",
}


def cloud_engine():
    import rsc_cloud
    rsc_cloud.T = T
    EN.update(rsc_cloud.EN_TEXTS)
    EN.update(CLOUD_EN)
    return rsc_cloud


class CloudKeys:
    """Kľúčenka pre heslo ku konfigurácii cloudu mimo macOS: Linux secret-tool, Windows Správca poverení – tá istá peňaženka a
    rovnaké pravidlá (policy, ssh, bez plochy) ako heslá serverov (Secrets)."""
    def get(self, account: str) -> str | None:
        return Secrets.get(account) if Secrets.available() else None

    def set(self, account: str, password: str) -> bool:
        return Secrets.set(account, password) if Secrets.available() else False


def cloud_instance(rclone: str | None = None):
    """Cesta k rclone sa berie len z pevných miest a PATH; `rclone` (explicitná cesta) je pre testy a pre appku, ktorá ju už našla."""
    engine = cloud_engine()
    keystore = engine.MacKeychain() if ON_MAC else CloudKeys()
    return engine.Cloud(data_dir() / "cloud", keystore, rclone), engine


def cloud_split(text: str, names: set[str], ambiguous_local: bool = False) -> tuple[str, str] | None:
    """„cloud://MENO/cesta“ alebo „MENO:cesta“. Druhý tvar je cloud len ak MENO je nastavený zdroj; inak je to miestna cesta
    (miestny súbor s takým menom: ./meno:x). Zlá adresa „cloud://…“ sa nikdy nebere ako miestna cesta (UsageError)."""
    if is_cloud_address(text):
        engine = cloud_engine()
        try:
            name, path = engine.parse_address(text)
        except engine.CloudError as problem:
            raise UsageError(str(problem)) from None
        return name, path
    match = re.fullmatch(r"([A-Za-z0-9_][A-Za-z0-9_-]{1,31}):(.*)", text, re.S)
    if match and match.group(1) in names:
        if ambiguous_local and os.path.lexists(text):   # „MENO:x“ je zároveň miestna položka: nehádať (mohlo by to nahrať/zmazať inam)
            raise UsageError(T("Tento príkaz je dvojznačný: „%s“ je zároveň miestna položka. Použite cloud://MENO/cesta alebo ./%s.") % (safe(text), safe(text)))
        return match.group(1), match.group(2)
    return None


def read_secret(from_stdin: bool) -> str:
    if from_stdin:
        line = sys.stdin.readline()
        if not line:
            raise UsageError(T("Na vstupe nie je tajný údaj."))
        return line.rstrip("\r\n")
    if not is_terminal(sys.stdin):
        raise UsageError(T("Tajný údaj sa tu nedá opýtať (vstup nie je terminál). Pošlite ho na stdin s --secret-stdin."))
    try:
        return getpass.getpass(T("Tajný údaj: "))
    except EOFError as stop:
        raise UsageError(T("Na vstupe nie je tajný údaj.")) from stop


def read_oauth_secret(from_stdin: bool) -> str:
    """client_secret: s --secret-stdin jeden riadok zo stdin, na termináli výzva bez zobrazenia, inak bez tajomstva (stdin môže
    patriť okolitému cyklu). Prázdne = bez tajomstva (verejná aplikácia)."""
    if from_stdin:
        return sys.stdin.readline().strip()
    if not is_terminal(sys.stdin):
        return ""
    try:
        return getpass.getpass("client_secret: ").strip()
    except EOFError:
        return ""


def cmd_cloud(args: list[str]) -> int:
    old = terminate_as_interrupt()
    try:
        return cmd_cloud_main(args)
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    finally:
        restore_signals(old)


def cloud_progress_line(stats: dict) -> None:
    if not is_terminal(sys.stderr):
        return
    percent = min(99, stats["bytes"] * 100 // stats["total"]) if stats.get("total") else 0
    sys.stderr.write("\r%3d %%  %s/s   %s\x1b[K" % (percent, human_size(int(stats.get("speed", 0))), safe(stats.get("current", ""))[:40]))
    sys.stderr.flush()


def cmd_cloud_main(args: list[str]) -> int:
    if not args or args[0] in ("--help", "-h", "help") or (len(args) > 1 and args[-1] in ("--help", "-h")):
        print(help_text("cloud"))
        return EXIT_OK
    actions = {"list", "status", "add", "remove", "ls", "copy", "mkdir", "rename", "delete", "about", "refresh-storages"}
    if args[0] not in actions:
        raise UsageError(T("Použitie: rscc cloud list|status|add|remove|ls|copy|mkdir|rename|delete|about (pomoc: rscc cloud --help)"))
    action = args[0]
    if [a for a in args if a.split("=", 1)[0] in ("--secret", "--secret-key", "--password", "--passwd", "--pass", "--pw", "-p")]:
        raise UsageError(T("Tajný údaj sa nezadáva ako argument príkazu (bolo by ho vidno v zozname procesov). Napíšte ho na výzvu, alebo ho pošlite na stdin s --secret-stdin."))
    flags = {"--json", "--help", "-h", "--yes", "-y", "--overwrite", "--no-verify", "--secret-stdin"}
    valued = ("--provider", "--endpoint", "--region", "--access-key", "--client-id", "--client-secret", "--user", "--2fa")
    positional, options = parse("cloud " + action, args[1:], flags, valued=valued)
    as_json = bool(options.get("--json"))

    def last(name: str) -> str:
        return (options.get(name) or [""])[-1]
    cloud, engine = cloud_instance()
    try:
        if action == "status":
            info = cloud.info()
            if as_json:
                print(json.dumps(info))
            elif info["found"]:
                print(T("rclone: %s") % safe(f"{info['path']} {info['version'] or '?'}"))
            else:
                print(T("rclone: nenájdený"))
            return EXIT_OK if info["found"] and not info["too_old"] else EXIT_FAILED
        if action == "refresh-storages":   # pre appku na macOS: tichá obnova zoznamu; pravidlá (kedy sa smie) sú v jadre
            cloud.refresh_storages()
            return EXIT_OK
        cloud.check_version()
        if action == "list":
            remotes = cloud.remotes() if cloud.config_state() != "missing" else []
            if as_json:
                print(json.dumps({"remotes": remotes}))
            elif not remotes:
                print(T("(žiadne zdroje)"))
            else:
                print(T("Zdroje v cloude:"))
                for item in remotes:
                    print(f"  {safe(item['name'])}  {safe(item['type'])}")
            return EXIT_OK
        if action == "add":
            return cloud_add(cloud, engine, positional, options, last)
        names = {r["name"] for r in cloud.remotes()} if cloud.config_state() != "missing" else set()
        if action == "remove":
            if len(positional) != 1:
                raise UsageError(T("cloud: chýba názov zdroja alebo služba."))
            cloud.require(positional[0])
            if not options.get("--yes") and not options.get("-y"):
                if not is_terminal(sys.stdin) or not yes(input(T("Odstrániť zdroj „%s“ z appky? Súbory v cloude ostanú. [a/N] ") % safe(positional[0]))):
                    return EXIT_FAILED
            cloud.remove(positional[0])
            print(T("Zdroj „%s“ je odstránený (súbory v cloude ostali).") % safe(positional[0]))
            return EXIT_OK
        if action == "copy":
            if len(positional) != 2:
                raise UsageError(T("cloud copy: práve jedna strana musí byť v cloude (MENO:cesta) a druhá miestna cesta."))
            src, dst = cloud_split(positional[0], names, True), cloud_split(positional[1], names, True)
            if (src is None) == (dst is None):
                raise UsageError(T("cloud copy: práve jedna strana musí byť v cloude (MENO:cesta) a druhá miestna cesta."))
            direction = "up" if dst else "down"
            name, path = dst or src
            local = os.path.abspath(os.path.expanduser(positional[0] if direction == "up" else positional[1]))
            result = cloud.copy(direction, local, name, path, overwrite=bool(options.get("--overwrite")), verify=not options.get("--no-verify"),
                                on_progress=cloud_progress_line)
            if is_terminal(sys.stderr):
                sys.stderr.write("\r\x1b[K")
            verify = result.get("verify")
            if as_json:
                print(json.dumps({"command": "cloud copy", "ok": True, **result}))
            else:
                print(T("Skopírované: %s (%s, %d súborov)") % (safe(os.path.basename(local) if direction == "up" else path), human_size(result["bytes"]), result["files"]))
                if verify:
                    print(safe(verify["detail"]))
            if verify and verify["state"] == "mismatch":
                return EXIT_DIFFERENCES
            return EXIT_FAILED if verify and verify["state"] == "error" else EXIT_OK
        # ostatné príkazy berú jednu cestu v cloude
        if not positional:
            raise UsageError(T("cloud: %s: treba cestu v cloude (MENO:cesta).") % action)
        target = cloud_split(positional[0], names)
        if target is None:
            raise UsageError(T("cloud: %s: treba cestu v cloude (MENO:cesta).") % safe(positional[0]))
        name, path = target
        if action == "ls":
            data = cloud.list_dir(name, path)
            if as_json:
                print(json.dumps(data, ensure_ascii=False))
                return EXIT_OK
            for entry in sorted(data["entries"], key=lambda e: (not e["dir"], e["name"].lower())):
                size = "" if entry["dir"] else human_size(entry["size"]) if entry["size"] >= 0 else "?"
                print(f"{'d' if entry['dir'] else '-'} {size:>10} {safe(entry['mtime'])[:19]:19} {safe(entry['name'])}{'/' if entry['dir'] else ''}")
            if data["skipped"]:
                print(T("  … zahodených %d položiek s nevhodným menom") % data["skipped"])
            if data["truncated"]:
                print(T("  … výpis je skrátený"))
            return EXIT_OK
        if action == "mkdir":
            cloud.mkdir(name, path)
            print(T("Vytvorené: %s") % safe(positional[0]))
            return EXIT_OK
        if action == "rename":
            if len(positional) != 2:
                raise UsageError(T("cloud: %s: treba cestu v cloude (MENO:cesta).") % action)
            cloud.rename(name, path, positional[1])
            print(T("Premenované: %s") % safe(positional[0]))
            return EXIT_OK
        if action == "delete":
            found = cloud.stat(name, path)
            if found is None:
                raise engine.CloudError(T("Neplatná cesta v cloude."))
            if not options.get("--yes") and not options.get("-y"):
                if not is_terminal(sys.stdin) or input(T("Zmazať %s z cloudu natrvalo? Napíšte meno zdroja na potvrdenie: ") % safe(positional[0])).strip() != name:
                    print(T("Nezmazané."))
                    return EXIT_FAILED
            cloud.delete(name, path, found["dir"])
            print(T("Zmazané: %s") % safe(positional[0]))
            return EXIT_OK
        if action == "about":
            data = cloud.about(name)
            if as_json:
                print(json.dumps({"about": data}))
            elif data is None or data.get("free") is None:
                print(T("Služba voľné miesto nehlási."))
            else:
                print(T("Voľné: %s z %s") % (human_size(data["free"]), human_size(data["total"]) if data.get("total") is not None else "?"))
            return EXIT_OK
    except engine.Cancelled:
        return EXIT_INTERRUPTED
    except engine.CloudError as problem:
        fail(str(problem))
        return EXIT_FAILED
    return EXIT_OK


def open_local_url(url: str) -> None:
    """Odkaz na prihlásenie otvorí prehliadač len pre localhost; vo Windowse ho otvára rclone sám (jeho PATH nemeníme)."""
    engine = cloud_engine()
    if ON_WINDOWS or not engine.local_auth_url(url):
        return
    try:
        import webbrowser
        webbrowser.open(url)
    except Exception:   # noqa: BLE001 – odkaz je vypísaný, používateľ ho otvorí sám
        pass


def cloud_ask(question: dict) -> str | None:
    """Ďalšia otázka rclone pri prihlásení (napr. ktorý disk OneDrive) na termináli; bez terminálu platí predvolená odpoveď."""
    default = question.get("default", "")
    if not is_terminal(sys.stdin):
        return default
    print(T("Otázka: %s") % safe(question.get("text") or question.get("name", "")), file=sys.stderr)
    if question.get("secret"):   # heslo alebo kód: bez ozveny
        try:
            return getpass.getpass(T("Tajný údaj: "))
        except EOFError:
            return None
    options = question.get("options", [])
    for number, item in enumerate(options, 1):
        print(T("  %d) %s") % (number, safe(item["value"] + (" – " + item["help"] if item.get("help") else ""))), file=sys.stderr)
    try:
        raw = input(T("Vaša voľba [%s]: ") % safe(default)).strip()
    except EOFError:
        return None
    if not raw:
        return default
    if raw.isdigit() and 1 <= int(raw) <= len(options):
        return options[int(raw) - 1]["value"]
    return raw


def cloud_add(cloud, engine, positional: list[str], options: dict, last) -> int:
    if len(positional) != 2 or positional[0] not in engine.SERVICES:
        raise UsageError(T("cloud: chýba názov zdroja alebo služba."))
    service, name = positional
    if engine.SERVICES[service]["experimental"]:
        print(T("Služba %s je experimentálna (rclone ju má v beta verzii).") % engine.SERVICES[service]["label"], file=sys.stderr)
    stdin_secret = bool(options.get("--secret-stdin"))
    if service == "s3":
        if not last("--provider") or not last("--access-key"):
            raise UsageError(T("cloud add s3: treba --provider, --access-key a tajný kľúč (--secret-stdin alebo výzva)."))
        cloud.add_s3(name, last("--provider"), last("--access-key"), read_secret(stdin_secret), last("--endpoint"), last("--region"))
    elif service == "protondrive":
        if not last("--user"):
            raise UsageError(T("cloud add protondrive: treba --user a heslo (--secret-stdin alebo výzva)."))
        cloud.add_login(name, service, last("--user"), read_secret(stdin_secret), last("--2fa"))
    else:
        if service == "drive":
            print(T("Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame vlastný kľúč.") if sys.platform.startswith("linux") else
                  T("Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame oficiálnu appku Google Drive; disk sa potom ukáže medzi cloudovými úložiskami.") + " https://www.google.com/drive/download/", file=sys.stderr)
        if service == "drive" and not last("--client-id"):
            print(T("Bez prípravy, ale Google pre tento kľúč obmedzuje nové prihlásenia a počas roka 2026 ho ruší, takže vás môže odmietnuť."), file=sys.stderr)
            print(T("Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč.") + " (Ctrl+C)", file=sys.stderr)
        print(T("Prehliadač sa otvorí sám; prihláste sa a povoľte prístup. Potom sa vráťte sem."), file=sys.stderr)
        secret = last("--client-secret")
        if last("--client-id") and not secret:   # bez argumentu: tajomstvo neukáže zoznam procesov
            secret = read_oauth_secret(stdin_secret)
        cloud.add_oauth(name, service, last("--client-id"), secret,
                        on_url=lambda url: (print(T("Otvorte tento odkaz v prehliadači a prihláste sa: %s") % safe(url), file=sys.stderr),
                                            open_local_url(url)), ask=cloud_ask)
    print(T("Zdroj „%s“ je pridaný.") % safe(name))
    return EXIT_OK


class CloudServe(CastServe):
    """`rscc cloud-serve`: jadro cloudu pre appku na macOS (JSON riadky: požiadavky na stdin, udalosti na stdout).

    Protokol (každá požiadavka je jeden JSON objekt na riadku; `id` je celé číslo, ktoré appka zvolí a ktoré sa vráti vo všetkých
    udalostiach k tej požiadavke; riadok nad 1 MiB sa zahodí):
      {"cmd":"status"}                                    -> {"event":"status","rclone":{found,path,version,too_old,minimum},
                                                              "remotes":[{name,type,service}],"services":[{id,label,kind,experimental}]}
      {"cmd":"ls","id":N,"remote":"meno","path":"a/b"}    -> {"event":"listing","id":N,"remote","path","entries":[{name,dir,size,mtime}],
                                                              "skipped":n,"truncated":bool}
      {"cmd":"mkdir","id":N,"remote","path"}              -> {"event":"done","id":N,"op":"mkdir"}
      {"cmd":"rename","id":N,"remote","path","new_name"}  -> {"event":"done","id":N,"op":"rename"}
      {"cmd":"delete","id":N,"remote","path","dir":bool,"confirm":true}   (bez "confirm":true sa nič nezmaže) -> done
      {"cmd":"about","id":N,"remote"}                     -> {"event":"about","id":N,"supported":bool,"total","used","free"}
                                                              (chýbajúce sú null)
      {"cmd":"copy","id":N,"direction":"up"|"down","local":"/abs","remote","path","overwrite":false,"verify":true}
                                                          -> {"event":"progress","id":N,"bytes","total","speed","eta","files","total_files","current"}
                                                             …, potom {"event":"finished","id":N,"bytes","files","verify":{state,detail}|null}
                                                             alebo {"event":"failed","id":N,"cancelled":bool,"message"}
                                                             verify.state: verified | size_only | mismatch | error
      {"cmd":"add","id":N,"service":"s3","name",...}      polia podľa služby: s3: provider, access_key, secret_key, endpoint, region;
                                                              onedrive|dropbox|drive: client_id, client_secret (voliteľné; idú cez
                                                              rcd, nie cez argumenty); protondrive: user, password, two_factor
                                                          -> OAuth: {"event":"auth_url","id":N,"url","rclone_opens":bool} (url je vždy
                                                             http://127.0.0.1:PORT/… alebo localhost; appka ho má otvoriť v prehliadači,
                                                             ak "rclone_opens" je false; true = otvára ho rclone sám, appka ho len ukáže),
                                                             ďalšie otázky rclone (napr. ktorý disk OneDrive):
                                                             {"event":"question","id":N,"qid":K,"name","text","type","default","exclusive":bool,
                                                              "options":[{value,help}]} -> odpoveď {"cmd":"answer","id":N,"qid":K,"value":"…"}
                                                             (exclusive = len niektorá z options; cancel: "stop"),
                                                             potom done alebo failed (zrušenie nezanechá polovičný zdroj)
      {"cmd":"answer","id":N,"qid":K,"value":"text"}      odpoveď na otázku (pozri vyššie)
      {"cmd":"remove","id":N,"remote","confirm":true}     -> done
      {"cmd":"stop","id":N}                               zruší úlohu N (bez id všetky: prenos, prihlásenie)
      {"cmd":"stop","id":N,"hard":true}                   tvrdé zrušenie: okamžite zabije rclone tejto úlohy (nie ostatné úlohy)
      {"cmd":"quit"}
    Chyby požiadavky: {"event":"error","message"}. Tajné údaje v požiadavkách (secret_key, password) sa nikdy nevracajú ani
    nelogujú. Prenos beží naraz len jeden; výpisy a ostatné príkazy bežia súbežne. Heslo ku konfigurácii appka nezapisuje: jadro si
    ho vezme z Kľúčenky samo (služba „Rsync Commander“, účet cloud-rclone-config); appka ho môže poslať aj v premennej prostredia
    RSCC_CLOUD_PASS pri spustení (jadro ju hneď odstráni z prostredia)."""

    def __init__(self, stdin, stdout, engine, cloud):
        super().__init__(stdin, stdout, engine)
        self.cloud = cloud
        self.jobs: dict[int, threading.Event] = {}
        self.answers: dict[int, queue.Queue] = {}
        self.question_counter = 0
        self.internal_ids = 0
        self.transfer_busy = False
        self.guard = threading.Lock()
        self.threads: set[threading.Thread] = set()

    MAX_JOBS = 8           # najviac toľko úloh naraz (výpisy dvoch panelov, prenos, about, prihlásenie …)
    SHUTDOWN_WAIT = 12.0   # najviac toľko sekúnd sa čaká na zastavenie rclone (SIGTERM skupine, po 5 s SIGKILL)

    def shutdown(self) -> None:
        """Koniec vstupu alebo SIGTERM: každá úloha dostane zrušenie a jadro počká, kým jej rclone nezastaví (inak by po skončení
        jadra ostal rclone bežať sám – úlohy sú vlákna démona a skončili by spolu s procesom bez upratania skupiny procesov)."""
        with self.guard:
            for event in self.jobs.values():
                event.set()
            waiting = list(self.threads)
        deadline = time.monotonic() + self.SHUTDOWN_WAIT
        for thread in waiting:
            thread.join(max(0.0, deadline - time.monotonic()))

    @staticmethod
    def job_id(request: dict) -> int:
        value = request.get("id", 0)
        return value if isinstance(value, int) and not isinstance(value, bool) and 0 <= value < 1 << 31 else 0

    def handle(self, cmd: str, request: dict) -> bool:
        if cmd == "quit":
            return True
        if cmd == "answer":
            with self.guard:
                box = self.answers.get(self.job_id(request))
            value = request.get("value")
            if box is not None and isinstance(value, str) and isinstance(request.get("qid"), int):
                with contextlib.suppress(queue.Full):   # fronta odpovedí je obmedzená (zahlcovanie)
                    box.put_nowait((request["qid"], value))
            return False
        if cmd == "stop":
            with self.guard:
                wanted = request.get("id")
                targets = [event for number, event in self.jobs.items() if wanted is None or number == wanted]
            for event in targets:
                event.set()
                if request.get("hard") is True:   # tvrdé zrušenie: zabije sa len rcd tejto úlohy, jadro a prenos bežia ďalej
                    self.cloud.hard_cancel(event)
            return False
        table = {"status": self.do_status, "ls": self.do_ls, "mkdir": self.do_mkdir, "rename": self.do_rename, "delete": self.do_delete,
                 "about": self.do_about, "copy": self.do_copy, "add": self.do_add, "remove": self.do_remove}
        action = table.get(cmd)
        if action is None:
            self.error(T("Neznámy príkaz: %s") % cmd[:40])
            return False
        raw_id = request.get("id")
        valid_id = isinstance(raw_id, int) and not isinstance(raw_id, bool) and 1 <= raw_id < 1 << 31
        if not valid_id and cmd != "status":   # úloha bez čísla by sa nedala ani zrušiť, ani priradiť k odpovedi
            self.error(T("Neplatné alebo už použité číslo požiadavky."))
            return False
        with self.guard:
            if valid_id and raw_id in self.jobs:
                duplicate = True
            else:
                duplicate = False
                self.internal_ids += 1
            number = raw_id if valid_id else -self.internal_ids   # `status` bez čísla dostane vnútorné (záporné)
            too_many = len(self.jobs) >= self.MAX_JOBS
        if duplicate:
            self.error(T("Neplatné alebo už použité číslo požiadavky."))   # nikdy „failed“ s cudzím číslom: patrí už bežiacej úlohe
            return False
        if too_many:
            self.emit({"event": "failed", "id": number if valid_id else 0, "cancelled": False, "message": T("Príliš veľa úloh naraz.")})
            return False
        cancel = threading.Event()
        thread = threading.Thread(target=self.run_job, args=(cmd, action, request, number, cancel), daemon=True)
        with self.guard:
            if cmd == "copy":
                if self.transfer_busy:
                    self.emit({"event": "failed", "id": number, "cancelled": False, "message": T("Prenos už beží.")})
                    return False
                self.transfer_busy = True
            self.jobs[number] = cancel
            self.threads.add(thread)
        thread.start()
        return False

    def run_job(self, cmd, action, request, number, cancel) -> None:
        engine = self.engine
        try:
            action(request, number, cancel)
        except engine.Cancelled:
            self.emit({"event": "failed", "id": number, "cancelled": True, "message": T("Zrušené.")})
        except engine.CloudError as problem:
            self.emit({"event": "failed", "id": number, "cancelled": False, "message": str(problem)[:400]})
        except Exception as problem:   # noqa: BLE001 – chyba jednej úlohy nesmie zhodiť jadro
            self.emit({"event": "failed", "id": number, "cancelled": False, "message": type(problem).__name__[:100]})
        finally:
            with self.guard:
                self.jobs.pop(number, None)
                self.threads.discard(threading.current_thread())
                if cmd == "copy":
                    self.transfer_busy = False

    @staticmethod
    def text(request: dict, key: str, limit: int = 4096) -> str:
        value = request.get(key, "")
        if not isinstance(value, str) or len(value) > limit:
            raise ValueError(key)
        return value

    def do_status(self, request, number, cancel) -> None:
        info = self.cloud.info()
        remotes = []
        if info["found"] and not info["too_old"] and self.cloud.config_state() == "missing":
            self.cloud.remember_storages([])
        elif info["found"] and not info["too_old"]:
            try:
                remotes = self.cloud.remotes()
            except self.engine.CloudError as problem:
                info["message"] = str(problem)[:300]
        services = [{"id": key, "label": value["label"], "kind": value["kind"], "experimental": value["experimental"]}
                    for key, value in self.engine.SERVICES.items()]
        self.emit({"event": "status", "rclone": info, "remotes": remotes, "services": services})

    def do_ls(self, request, number, cancel) -> None:
        remote, path = self.text(request, "remote", 40), self.text(request, "path")
        data = self.cloud.list_dir(remote, path, cancel=cancel)
        self.emit({"event": "listing", "id": number, "remote": remote, "path": path, **data})

    def do_mkdir(self, request, number, cancel) -> None:
        self.cloud.mkdir(self.text(request, "remote", 40), self.text(request, "path"))
        self.emit({"event": "done", "id": number, "op": "mkdir"})

    def do_rename(self, request, number, cancel) -> None:
        self.cloud.rename(self.text(request, "remote", 40), self.text(request, "path"), self.text(request, "new_name", 1024))
        self.emit({"event": "done", "id": number, "op": "rename"})

    def do_delete(self, request, number, cancel) -> None:
        if request.get("confirm") is not True:
            raise self.engine.CloudError(T("Nezmazané."))
        self.cloud.delete(self.text(request, "remote", 40), self.text(request, "path"), request.get("dir") is True)
        self.emit({"event": "done", "id": number, "op": "delete"})

    def do_about(self, request, number, cancel) -> None:
        data = self.cloud.about(self.text(request, "remote", 40), cancel=cancel)
        self.emit({"event": "about", "id": number, "supported": data is not None,
                   **(data or {"total": None, "used": None, "free": None})})

    def do_copy(self, request, number, cancel) -> None:
        def progress(stats: dict) -> None:
            self.emit({"event": "progress", "id": number, **{k: stats[k] for k in ("bytes", "total", "speed", "eta", "files", "total_files", "current")}})
        result = self.cloud.copy(request.get("direction"), self.text(request, "local"), self.text(request, "remote", 40), self.text(request, "path"),
                                 overwrite=request.get("overwrite") is True, verify=request.get("verify") is not False,
                                 on_progress=progress, cancel=cancel)
        self.emit({"event": "finished", "id": number, **result})

    def do_remove(self, request, number, cancel) -> None:
        if request.get("confirm") is not True:
            raise self.engine.CloudError(T("Nezmazané."))
        self.cloud.remove(self.text(request, "remote", 40))
        self.emit({"event": "done", "id": number, "op": "remove"})

    def do_add(self, request, number, cancel) -> None:
        service, name = self.text(request, "service", 20), self.text(request, "name", 40)
        if service not in self.engine.SERVICES:
            raise self.engine.CloudError(T("Táto služba tu nie je podporovaná: %s") % service[:20])
        self.cloud.check_version()
        if service == "s3":
            self.cloud.add_s3(name, self.text(request, "provider", 40), self.text(request, "access_key", 300), self.text(request, "secret_key", 300),
                              self.text(request, "endpoint", 300), self.text(request, "region", 64), cancel=cancel)
        elif service == "protondrive":
            self.cloud.add_login(name, service, self.text(request, "user", 300), self.text(request, "password", 600), self.text(request, "two_factor", 16),
                                    cancel=cancel)
        else:
            box: queue.Queue = queue.Queue(maxsize=16)
            with self.guard:
                self.answers[number] = box

            def ask(question: dict):
                with self.guard:
                    self.question_counter += 1
                    qid = self.question_counter
                self.emit({"event": "question", "id": number, "qid": qid, **question})
                while not cancel.is_set():
                    try:
                        got_qid, value = box.get(timeout=0.2)
                    except queue.Empty:
                        continue
                    if got_qid == qid:
                        return value
                return None
            try:
                self.cloud.add_oauth(name, service, self.text(request, "client_id", 300), self.text(request, "client_secret", 300),
                                     on_url=lambda url: self.emit({"event": "auth_url", "id": number, "url": url, "rclone_opens": ON_WINDOWS}),
                                     cancel=cancel, ask=ask)
            finally:
                with self.guard:
                    self.answers.pop(number, None)
        self.emit({"event": "done", "id": number, "op": "add"})


def cmd_cloud_serve(args: list[str]) -> int:
    positional, options = parse("cloud-serve", args, {"--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("cloud-serve"))
        return EXIT_OK
    if positional:
        raise UsageError(T("Použitie: rscc cloud-serve"))
    old = terminate_as_interrupt()
    try:
        cloud, engine = cloud_instance()
        return CloudServe(sys.stdin.buffer, sys.stdout, engine, cloud).run()
    except KeyboardInterrupt:
        return EXIT_OK
    finally:
        restore_signals(old)


# MARK: - Prepis reči na text (rsc_transcribe.py) ------------------------------------------------

TRANSCRIBE_EN = {
    "Prepis": "Transcribing",
    "Použitie: rscc transcribe-serve": "Usage: rscc transcribe-serve",
    "Prepis už beží.": "A transcription is already running.",
    "Použitie: rscc transcribe SÚBOR… (pomoc: rscc transcribe --help)": "Usage: rscc transcribe FILE… (help: rscc transcribe --help)",
    "transcribe: --models sa nedá spojiť so súbormi.": "transcribe: --models cannot be combined with files.",
    "transcribe: neznámy formát „%s“ (txt, srt alebo vtt).": "transcribe: unknown format “%s” (txt, srt or vtt).",
    "nenájdený": "not found",
    "Nainštalované modely:": "Installed models:",
    "žiadne": "none",
    "predvolený": "default",
    "len angličtina": "English only",
    "Rozpracovaný prepis je uložený (%d segmentov, do %s); pokračujte cez --resume.": "The unfinished transcript is saved (%d segments, up to %s); continue with --resume.",
}


def transcribe_engine():
    import rsc_transcribe
    rsc_transcribe.T = T
    EN.update(rsc_transcribe.EN_TEXTS)
    EN.update(TRANSCRIBE_EN)
    return rsc_transcribe


def transcribe_state_base() -> str:
    return str(data_dir())


def cmd_transcribe(args: list[str]) -> int:
    old = terminate_as_interrupt()   # SIGTERM a SIGHUP ako Ctrl+C: whisper-cli sa zabije a rozpracovaný prepis ostane uložený
    try:
        return cmd_transcribe_main(args)
    except KeyboardInterrupt:
        return EXIT_INTERRUPTED
    finally:
        restore_signals(old)


def transcribe_formats(values: list[str], engine) -> list[str]:
    out: list[str] = []
    for value in values or ["txt"]:
        for part in value.split(","):
            part = part.strip().lower()
            if part not in engine.FORMATS:
                raise UsageError(T("transcribe: neznámy formát „%s“ (txt, srt alebo vtt).") % safe(part)[:20])
            if part not in out:
                out.append(part)
    return out


def format_ms(ms: int) -> str:
    return format_eta(ms // 1000)


def cmd_transcribe_main(args: list[str]) -> int:
    if args[:1] in (["--help"], ["-h"], ["help"]) or {"--help", "-h"} & set(args):
        print(help_text("transcribe"))
        return EXIT_OK
    positional, options = parse("transcribe", args, {"--json", "--models", "--resume", "--save-partial", "--translate", "--help", "-h"},
                                valued=("--model", "--language", "--format"))
    engine = transcribe_engine()
    last = lambda name: (options.get(name) or [None])[-1]  # noqa: E731
    as_json = bool(options.get("--json"))
    configured = Settings.value("whisperModel")
    configured = configured if isinstance(configured, str) else None
    if options.get("--models"):
        if positional:
            raise UsageError(T("transcribe: --models sa nedá spojiť so súbormi."))
        found = engine.installed_models()
        default = engine.default_model(configured)
        tools = {name: engine.find_tool(name) for name in ("whisper-cli", "ffmpeg", "ffprobe")}
        tools["whisper-cli"] = tools["whisper-cli"] or engine.find_tool("whisper-cpp")
        if as_json:
            print(json.dumps({"command": "transcribe models", "tools": tools, "default": default,
                              "models": [{"path": m, "name": os.path.basename(m), "english_only": engine.english_only(m)} for m in found]},
                             ensure_ascii=False))
        else:
            for name, path in tools.items():
                print(safe(f"{name}: " + (path or T("nenájdený"))))
            print(T("Nainštalované modely:") + ("" if found else " " + T("žiadne")))
            for model in found:
                notes = [T("predvolený")] if model == default else []
                notes += [T("len angličtina")] if engine.english_only(model) else []
                print("  " + safe(model) + (" (" + ", ".join(notes) + ")" if notes else ""))
        return EXIT_OK if tools["whisper-cli"] and found else EXIT_FAILED
    if not positional:
        raise UsageError(T("Použitie: rscc transcribe SÚBOR… (pomoc: rscc transcribe --help)"))
    formats = transcribe_formats(options.get("--format") or [], engine)
    try:
        language = engine.normalize_language(last("--language"))
    except engine.TranscribeError as error:
        raise UsageError(str(error)) from None
    paths = [local_file("transcribe", p) for p in positional]
    missing = next((p for p in paths if not os.path.isfile(p)), None)
    if missing is not None:
        fail(T("%s: neexistuje") % missing)
        return EXIT_FAILED
    base = transcribe_state_base()
    translate = bool(options.get("--translate"))
    results: list[dict] = []
    try:
        model = engine.resolve_model(last("--model"), configured)
    except engine.TranscribeError as error:
        fail(safe(str(error)))
        return EXIT_FAILED
    for path in paths:
        job = None
        try:
            job = engine.Job(path, model, language, translate, formats, base=base, resume=bool(options.get("--resume")))
            if options.get("--save-partial"):
                results.append({"file": path, "ok": True, "created": job.save_partial(formats)})
                continue
            out = Out()

            def progress(percent, done_ms, _duration) -> None:
                if out.tty:
                    out.status(T("Prepis") + ": " + (f"{percent} %" if percent is not None else format_ms(done_ms)))
            job.on_progress = progress
            made = mkv_run(lambda _progress, cancel, job=job: job.run(cancel))
            results.append({"file": path, "ok": True, "created": made})
        except (engine.TranscribeError, OSError) as error:
            note = ""
            if job is not None and job.segments and not isinstance(error, engine.SourceChanged):
                note = " " + T("Rozpracovaný prepis je uložený (%d segmentov, do %s); pokračujte cez --resume.") % (len(job.segments), format_ms(job.done_ms))
            results.append({"file": path, "ok": False, "error": str(error) + note})
    return result_lines("transcribe", results, as_json)


class TranscribeServe(CastServe):
    """`rscc transcribe-serve`: jadro prepisu pre appku na macOS (JSON riadky). Požiadavky: models, saved, start, partial, stop, quit.
    Udalosti: models, saved, segment, progress, finished, partial, failed, error. Naraz beží najviac jedna úloha."""

    def __init__(self, stdin, stdout, engine):
        super().__init__(stdin, stdout, engine)
        self.cancel = threading.Event()
        self.worker: threading.Thread | None = None

    def shutdown(self) -> None:
        self.cancel.set()
        worker = self.worker
        if worker is not None and worker is not threading.current_thread():
            worker.join(timeout=30)   # úloha pri zrušení uloží rozpracovaný stav

    def source_file(self, value) -> str:
        if not isinstance(value, str) or not os.path.isabs(value) or "\0" in value or len(value) > 4096:
            raise ValueError(T("Cesta musí byť absolútna a ukazovať na bežný súbor."))
        try:
            ok = stat.S_ISREG(os.stat(value).st_mode)
        except OSError:
            ok = False
        if not ok:
            raise ValueError(T("Súbor sa nedá prečítať: %s") % os.path.basename(value)[:60])
        return value

    def base_dir(self, request: dict) -> str:
        given = request.get("state_dir")
        if given is None:
            return transcribe_state_base()
        if not isinstance(given, str) or not os.path.isabs(given) or "\0" in given or len(given) > 4096:
            raise ValueError(T("Cesta musí byť absolútna a ukazovať na bežný súbor."))
        return given

    def options(self, request: dict) -> dict:
        engine = self.engine
        model = request.get("model")
        if not isinstance(model, str) or not model:
            raise ValueError(T("Neplatná hodnota: %s") % "model")
        translate = request.get("translate", False)
        resume = request.get("resume", False)
        if not isinstance(translate, bool) or not isinstance(resume, bool):
            raise ValueError(T("Neplatná hodnota: %s") % "translate")
        formats = request.get("formats", ["txt"])
        if not isinstance(formats, list) or len(formats) > 3:
            raise ValueError(T("Neplatná hodnota: %s") % "formats")
        try:
            return {"path": self.source_file(request.get("path")), "base": self.base_dir(request), "model": engine.resolve_model(model),
                    "language": engine.normalize_language(request.get("language")), "translate": translate, "resume": resume,
                    "formats": list(engine.normalize_formats(formats))}
        except engine.TranscribeError as problem:
            raise ValueError(str(problem)) from None

    def handle(self, cmd: str, request: dict) -> bool:
        if cmd == "quit":
            return True
        if cmd == "stop":
            self.cancel.set()
            return False
        if cmd == "models":
            threading.Thread(target=self.send_models, daemon=True).start()
            return False
        if cmd in ("saved", "partial", "start"):
            tag = request.get("tag")
            tag = tag if isinstance(tag, int) and not isinstance(tag, bool) and 0 <= tag < 1 << 31 else 0
            try:
                opts = self.options(request)
            except (ValueError, TypeError) as problem:
                if cmd == "saved":   # appka na „saved“ čaká na každú cestu: odpoveď vždy príde, s textom chyby (žiadne tiché zaseknutie okna)
                    path = request.get("path")
                    self.emit({"event": "saved", "path": path if isinstance(path, str) and len(path) <= 4096 else "", "segments": 0, "done_ms": 0,
                               "duration_ms": None, "tag": tag, "message": str(problem)[:300]})
                else:
                    self.error(str(problem))
                return False
            if cmd == "saved":
                threading.Thread(target=self.find_saved, args=(opts, tag), daemon=True).start()
                return False
            if self.worker is not None and self.worker.is_alive():
                self.error(T("Prepis už beží."))
                return False
            if cmd == "start":
                self.cancel = threading.Event()
            self.worker = threading.Thread(target=self.work if cmd == "start" else self.save_partial, args=(opts,), daemon=True)
            self.worker.start()
            return False
        self.error(T("Neznámy príkaz: %s") % cmd[:40])
        return False

    def send_models(self) -> None:
        engine = self.engine
        try:
            models = engine.installed_models()
            self.emit({"event": "models", "models": [{"path": m, "name": os.path.basename(m), "english_only": engine.english_only(m)} for m in models],
                       "default": engine.default_model(),
                       "whisper_cli": bool(engine.find_tool("whisper-cli") or engine.find_tool("whisper-cpp")),
                       "ffmpeg": bool(engine.find_tool("ffmpeg")), "ffprobe": bool(engine.find_tool("ffprobe"))})
        except Exception as problem:   # noqa: BLE001 – zoznam nesmie zhodiť jadro
            self.error(str(problem))

    def find_saved(self, opts: dict, tag: int) -> None:
        engine = self.engine
        info = None
        message = ""
        try:
            info = engine.find_saved(opts["base"], opts["path"], opts["model"], opts["language"], opts["translate"])
        except engine.TranscribeError as problem:   # nebezpečný priečinok so stavmi; odpoveď „saved“ aj tak príde (appka na ňu čaká)
            message = str(problem)[:300]
        info = info or {"segments": 0, "done_ms": 0, "duration_ms": None}
        event = {"event": "saved", "path": opts["path"], "segments": info["segments"], "done_ms": info["done_ms"],
                 "duration_ms": info["duration_ms"], "tag": tag}
        if message:
            event["message"] = message
        self.emit(event)

    def save_partial(self, opts: dict) -> None:
        engine = self.engine
        try:
            job = engine.Job(opts["path"], opts["model"], opts["language"], opts["translate"], opts["formats"], base=opts["base"])
            outputs = job.save_partial(opts["formats"])
        except (engine.TranscribeError, OSError, ValueError) as problem:
            self.emit({"event": "failed", "path": opts["path"], "cancelled": False, "message": str(problem)[:300], "saved": None, "partial": True})
            return
        self.emit({"event": "partial", "path": opts["path"], "outputs": outputs, "segments": len(job.segments)})

    def work(self, opts: dict) -> None:
        engine, cancel = self.engine, self.cancel
        job = None
        path = opts["path"]
        last_percent = [-1, 0.0]

        def on_segment(index: int, start: int, end: int, text: str) -> None:
            self.emit({"event": "segment", "path": path, "index": index, "start": start, "end": end, "text": text})

        def on_progress(percent, done_ms: int, duration) -> None:
            now = time.monotonic()
            if percent == last_percent[0] and now - last_percent[1] < 1.0:
                return
            last_percent[0], last_percent[1] = percent, now
            self.emit({"event": "progress", "path": path, "percent": percent, "done_ms": done_ms, "duration_ms": duration})
        try:
            job = engine.Job(path, opts["model"], opts["language"], opts["translate"], opts["formats"], base=opts["base"], resume=opts["resume"],
                             on_segment=on_segment, on_progress=on_progress)
            outputs = job.run(cancel)
        except BaseException as problem:   # noqa: BLE001 – každá chyba sa ukáže ako udalosť; pád vlákna nesmie vyzerať ako úspech
            cancelled = isinstance(problem, engine.Cancelled)
            saved = None
            if job is not None and job.segments and not isinstance(problem, engine.SourceChanged):
                saved = {"segments": len(job.segments), "done_ms": job.done_ms}
            message = str(problem) if isinstance(problem, engine.TranscribeError) else f"{type(problem).__name__}: {problem}"
            self.emit({"event": "failed", "path": path, "cancelled": cancelled, "message": message[:300], "saved": saved})
            return
        self.emit({"event": "finished", "path": path, "outputs": outputs})


def cmd_transcribe_serve(args: list[str]) -> int:
    positional, options = parse("transcribe-serve", args, {"--help", "-h"})
    if options.get("--help") or options.get("-h"):
        print(help_text("transcribe-serve"))
        return EXIT_OK
    if positional:
        raise UsageError(T("Použitie: rscc transcribe-serve"))
    old = terminate_as_interrupt()   # appka na macOS ukončuje potomka cez SIGTERM
    try:
        return TranscribeServe(sys.stdin.buffer, sys.stdout, transcribe_engine()).run()
    except KeyboardInterrupt:
        return EXIT_OK
    finally:
        restore_signals(old)


COMMANDS = {"ui": None, "mcp": None, "policy": None, "copy": None, "move": None, "mirror": None, "verify": None,
            "ls": cmd_ls, "compare": cmd_compare, "sum": cmd_sum, "fav": cmd_fav, "rm": cmd_rm,
            "pair": cmd_pair, "wipe-device": cmd_wipe_device, "label-device": cmd_label_device,
            "cast": cmd_cast, "cast-serve": cmd_cast_serve, "pdf": cmd_pdf, "mkv": cmd_mkv, "translate": cmd_translate, "translate-serve": cmd_translate_serve,
            "cloud": cmd_cloud, "cloud-serve": cmd_cloud_serve, "tools": cmd_tools,
            "transcribe": cmd_transcribe, "transcribe-serve": cmd_transcribe_serve}


PANES_JUST_ENABLED = False  # rozhranie ukáže, ako sa predvoľba vypína


def tui_settings_file() -> Path:
    return data_dir() / "rscc-tui.json"


def panes_preference() -> bool | None:
    """Či samotné rscc otvorí dva panely (rscc ui --default, F9 v paneloch, otázka pri prvom spustení).
    None = ešte sa nerozhodol."""
    try:
        value = json.loads(tui_settings_file().read_text(encoding="utf-8-sig")).get("default")
    except (OSError, ValueError, AttributeError):
        return None
    return value if isinstance(value, bool) else None


def panes_by_default() -> bool:
    return panes_preference() is True


def shred_offered() -> bool:
    """Pri mazaní ponúkať „Prepísať a zmazať“ (spoločné s appkou; predvolene áno)."""
    try:
        value = json.loads(tui_settings_file().read_text(encoding="utf-8-sig")).get("offerOverwriteDelete")
    except (OSError, ValueError, AttributeError):
        return True
    return value if isinstance(value, bool) else True


def set_shred_offered(enabled: bool) -> None:
    set_panes_by_default(enabled, key="offerOverwriteDelete")


def set_panes_by_default(enabled: bool, key: str = "default") -> None:
    try:
        data = json.loads(tui_settings_file().read_text(encoding="utf-8-sig"))
        data = data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        data = {}
    data[key] = enabled
    tui_settings_file().parent.mkdir(parents=True, exist_ok=True)
    # Atomicky (dočasný súbor + nahradenie), aby appka nikdy neprečítala napoly zapísaný súbor.
    temporary = tui_settings_file().with_name(tui_settings_file().name + f".{os.getpid()}.tmp")
    try:
        temporary.write_text(json.dumps(data), encoding="utf-8")   # ASCII: cesta mimo UTF-8 sa dá zapísať
        os.replace(temporary, tui_settings_file())
    except BaseException:
        try:
            temporary.unlink()
        except OSError:
            pass
        raise


def use_vendored_textual() -> None:
    """Textual je pribalený vedľa rscc.py (vendor/, scripts/tui-vendor.sh); pri behu z repozitára build/tui-vendor."""
    for folder in (HERE / "vendor", HERE.parent / "build" / "tui-vendor"):
        if (folder / "textual").is_dir():
            sys.path.insert(0, str(folder))
            return


def tui_selfcheck() -> int:
    """Skúška balíka (scripts/windows/package.ps1): rozhranie a Textual sa dajú načítať."""
    use_vendored_textual()
    try:
        import rscc_tui  # noqa: F401
        import textual
    except ImportError as problem:
        fail(str(problem))
        return EXIT_FAILED
    print(f"textual {textual.__version__}")
    return EXIT_OK


def start_interface(paths: list[str]) -> int:
    use_vendored_textual()
    if not is_terminal(sys.stdin) or not is_terminal(sys.stdout):
        fail(T("Dvojpanelové rozhranie potrebuje terminál. Príkazy bez rozhrania: rscc --help"))
        return EXIT_USAGE
    try:
        import rscc_tui  # terminálové rozhranie (Textual)
    except ImportError as problem:
        print(T("Terminálové rozhranie (dva panely) potrebuje knižnicu Textual."))
        print(T("Chyba: %s") % safe(problem))
        print(T("Textual je súčasťou balíkov Rsync Commandera; pri vlastnej inštalácii: python3 -m pip install textual"))
        print()
        print(help_text())
        return EXIT_USAGE if paths else EXIT_FAILED
    return rscc_tui.run(paths, sys.modules[__name__])


def use_windows_trust_store() -> bool:
    """Windows: Python's ssl sees only roots already in the Windows store (Windows fetches missing ones on demand
    only for CryptoAPI users), so a fresh system fails with CERTIFICATE_VERIFY_FAILED. truststore asks Windows itself."""
    if sys.platform != "win32":
        return False
    # Programy (rsync, ssh, soffice, winget …) sa nikdy nehľadajú v aktuálnom priečinku – podhodený .exe by sa spustil.
    # Platí pre shutil.which (Python 3.12+) aj pre spúšťanie podprocesov Windowsom.
    os.environ["NoDefaultCurrentDirectoryInExePath"] = "1"
    try:
        import truststore
    except ImportError:
        return False
    truststore.inject_into_ssl()
    return True


def main(argv: list[str]) -> int:
    global LANG_CODE
    use_windows_trust_store()
    # Presmerovaný výstup vo Windowse (skript, Plánovač úloh) má kódovanie cp1250/cp852: znak ako ✓ z jadra by inak
    # zhodil rscc s UnicodeEncodeError. Čo sa v kódovaní nedá zapísať, nahradí „?“.
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(errors="replace")
        except (AttributeError, ValueError):
            pass
    if argv[:1] == ["--rsc-extract-pdf"] and len(argv) == 2:   # podproces čítania textu PDF cez pypdf v zabalenej appke (rsc_translate_media)
        import rsc_translate_media
        return rsc_translate_media.extract_pdf_main(argv[1])
    if argv[:1] == ["--askpass"]:
        LANG_CODE = choose_language()
        load_translations()
        return askpass_main(argv[1] if len(argv) > 1 else "")
    LANG_CODE = choose_language()
    load_translations()
    if argv[:1] == ["--tui-selfcheck"]:
        return tui_selfcheck()
    if argv[:1] in (["--version"], ["-V"]):
        print(f"rscc {VERSION}")
        return EXIT_OK
    if argv[:1] in (["--help"], ["-h"], ["help"]):
        print(help_text(argv[1] if len(argv) > 1 and argv[0] == "help" else "main"))
        return EXIT_OK
    try:
        if not argv or argv[0] not in COMMANDS:
            if argv and argv[0].startswith("-"):
                raise UsageError(T("Neznámy príkaz „%s“. Zoznam príkazov: rscc --help") % argv[0])
            if argv:
                raise UsageError(T("Neznámy príkaz „%s“. Zoznam príkazov: rscc --help") % argv[0])
            # Samotné rscc: prehľad príkazov, alebo dva panely, ak si to používateľ zapol (len v termináli –
            # skript či cron dostane vždy prehľad).
            interactive = is_terminal(sys.stdin) and is_terminal(sys.stdout)
            preference = panes_preference()
            if preference is True and interactive:
                return start_interface([])
            print(help_text())
            print()
            if preference is None and interactive:
                # Prvé samotné rscc v termináli: raz sa opýtať, odpoveď si zapamätať.
                try:
                    answer = input(T("Má samotné rscc odteraz otvárať dva panely (ako mc)? [a/N] "))
                except (EOFError, KeyboardInterrupt):
                    print()
                    answer = ""
                chosen = yes(answer)
                try:
                    set_panes_by_default(chosen)
                except OSError:
                    pass
                if chosen:
                    global PANES_JUST_ENABLED
                    PANES_JUST_ENABLED = True
                    return start_interface([])
                print(T("Dobre. Dva panely kedykoľvek: rscc ui · zapnúť neskôr: rscc ui --default"))
                return EXIT_OK
            print(T("Dva panely: rscc ui · aby sa spúšťali samotným rscc: rscc ui --default"))
            return EXIT_OK
        if argv[0] == "ui":
            rest = argv[1:]
            if rest[:1] in (["--help"], ["-h"]):
                print(help_text("ui"))
                return EXIT_OK
            if rest in (["--default"], ["--no-default"]):
                set_panes_by_default(rest[0] == "--default")
                print(T("Samotné rscc teraz otvorí dva panely.") if rest[0] == "--default"
                      else T("Samotné rscc teraz vypíše prehľad príkazov."))
                return EXIT_OK
            if len(rest) > 2 or any(a.startswith("-") for a in rest):
                raise UsageError(T("Použitie: rscc ui [ĽAVÝ [PRAVÝ]]"))
            return start_interface(rest)
        if argv[0] == "mcp":
            # Pre aplikácie s AI (Model Context Protocol): stdin/stdout patria protokolu.
            import rscc_mcp
            return rscc_mcp.serve(sys.modules[__name__], argv[1:])
        command, rest = argv[0], argv[1:]
        handler = COMMANDS[command]
        if command == "policy":
            return cmd_policy(rest)
        return run_transfer(command, rest) if handler is None else handler(rest)
    except UsageError as error:
        fail(str(error))
        return EXIT_USAGE


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except KeyboardInterrupt:
        sys.exit(EXIT_INTERRUPTED)
    except BrokenPipeError:
        sys.exit(EXIT_OK)
