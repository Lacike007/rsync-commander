"""Cloudové úložiská cez rclone (S3, OneDrive, Dropbox, Google Drive, Proton Drive): jadro bez Qt a bez shellu.

rclone je VOLITEĽNÝ vonkajší nástroj (licencia MIT); appka ho nebalí, používateľ si ho nainštaluje sám. Modul len spúšťa
`rclone` ako potomka a číta jeho výstup. Testuje sa samostatne (linux/cloud_selftest.py) s falošným rclone.

Zásady (nemeniť bez testov):
- Vlastný konfiguračný súbor appky (<priečinok appky>/cloud/rclone.conf, priečinok 0700, súbor 0600), oddelený od bežného
  rclone.conf používateľa. Súbor je ŠIFROVANÝ rclone (config encryption). Heslo k nemu vznikne náhodne a leží v kľúčenke
  systému (Kľúčenka / peňaženka cez secret-tool / Správca poverení); rclone ho dostane len v prostredí potomka
  (RCLONE_CONFIG_PASS), nikdy v argumentoch ani v logu. Heslo sa pri vytvorení nastaví cez `--password-command`
  (rclone spustí príkaz, ktorý ho vypíše z premennej prostredia potomka; v argumentoch nie je).
- Žiadne tajomstvo (prístupový kľúč S3, heslo Proton Drive) nejde cez argumenty príkazového riadka (vidno ich v `ps`):
  zakladanie takých zdrojov ide cez `rclone rcd` na unix sockete v súkromnom priečinku (Windows: 127.0.0.1 s portom, ktorý
  vyberie rclone) s povinným náhodným prihlásením (prostredie potomka) a telom JSON; podrobnosti pri rc_create().
  Ani `client_id` a `client_secret` vlastnej aplikácie OAuth nejdú cez argumenty: aj prihlásenie v prehliadači ide cez rcd
  (config/create a config/update s neinteraktívnym režimom; ďalšie otázky rclone prechádzajú ako udalosti do okna).
- Meno zdroja len [A-Za-z0-9_-], 2 až 32 znakov, nezačína „-“ (jedno písmeno by Windows čítal ako disk). Vzdialená cesta je
  vždy „MENO:cesta“ zložená tu; miestna cesta je vždy absolútna; za prepínačmi vždy `--`; nikdy shell.
- Pevná sada globálnych prepínačov; `--no-check-certificate` NIKDY; `--auto-confirm` sa nepoužíva. Z prostredia potomka
  sa zahodí všetko RCLONE_* (aby používateľské prostredie nepresmerovalo konfiguráciu ani nepridalo prepínače), LD_*, DYLD_*.
- Mená zo zoznamu sú nedôveryhodné: s „/“ alebo riadiacim znakom sa zahodia.
- Pokrok: `--use-json-log --stats 1s --stats-log-level NOTICE` (JSON riadky so štatistikami na stderr). Dôvod, prečo nie `rc`
  API: žiadny otvorený port ani heslo na prenosy, stačí čítať rúru; zrušenie je zabitie skupiny procesov.

Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_cloud.T = …). Výnimky nesú už preložený text.
"""
from __future__ import annotations

import collections
import contextlib
import json
import os
import re
import secrets
import shutil
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import base64
from pathlib import Path

import rsc_paths
import rsc_mkv  # _wait_exit: čakanie na koniec procesu bez zberu

ON_WINDOWS = sys.platform == "win32"
ON_MAC = sys.platform == "darwin"
NO_WINDOW: dict = {"creationflags": 0x08000000} if ON_WINDOWS else {}


def T(text: str) -> str:
    return text


EN_TEXTS = {
    "Port 53682, ktorý rclone potrebuje na prihlásenie, už používa iný program (napríklad iné prihlásenie rclone). Zavrite ho a skúste to znova.":
        "Port 53682, which rclone needs for the sign-in, is already used by another program (for example another rclone sign-in). Close it and try again.",
    "Po stiahnutí sú v priečinku položky, ktoré treba skontrolovať (odkaz mimo cieľa alebo nebezpečný názov): %@":
        "After the download, the folder contains items that need checking (a link leaving the target or an unsafe name): %s",
    "rclone nie je nainštalovaný. Je to voliteľný nástroj, ktorý appka nebalí; nainštalujte ho z rclone.org.":
        "rclone is not installed. It is an optional tool that the app does not bundle; install it from rclone.org.",
    "rclone je príliš starý (%s, treba aspoň %s). Aktualizujte ho (rclone.org).":
        "rclone is too old (%s, at least %s is needed). Update it (rclone.org).",
    "Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov).":
        "A storage name may only contain letters, digits, “_” and “-” (2 to 32 characters).",
    "Úložisko „%s“ už existuje.": "The storage “%s” already exists.",
    "Úložisko „%s“ neexistuje.": "The storage “%s” does not exist.",
    "Neplatná cesta v cloude.": "Invalid path in the cloud.",
    "Koreň úložiska sa takto meniť nedá (treba cestu k súboru alebo priečinku).":
        "The root of a storage cannot be changed this way (a path to a file or folder is needed).",
    "Cieľ „%s“ už existuje, nič sa neprepísalo.": "The target “%s” already exists, nothing was overwritten.",
    "Miestna cesta musí byť absolútna a bez riadiacich znakov.": "The local path must be absolute and without control characters.",
    "Sieťové cesty (\\\\server) sa tu nepoužívajú.": "Network paths (\\\\server) are not used here.",
    "Zdroj „%s“ neexistuje na tomto počítači.": "“%s” does not exist on this computer.",
    "Symbolický odkaz sa neprenáša: %s": "A symbolic link is not transferred: %s",
    "Cieľový priečinok na tomto počítači neexistuje.": "The destination folder on this computer does not exist.",
    "Heslo ku konfigurácii cloudu sa nedá uložiť do kľúčenky systému, preto sa cloud nepoužije.":
        "The password of the cloud configuration cannot be stored in the system keychain, so the cloud is not used.",
    "Konfigurácia cloudu je zašifrovaná, ale jej heslo v kľúčenke chýba. Úložiská treba pridať znova (zmažte súbor %s).":
        "The cloud configuration is encrypted but its password is missing from the keychain. Add the storages again (delete the file %s).",
    "Konfigurácia cloudu sa nepodarilo zašifrovať, preto sa nepoužije.": "The cloud configuration could not be encrypted, so it is not used.",
    "Priečinok s nastaveniami cloudu nie je bezpečný (musí patriť vám a nesmie ho čítať nikto iný).":
        "The folder with the cloud settings is not safe (it must belong to you and nobody else may read it).",
    "rclone neodpovedal včas.": "rclone did not answer in time.",
    "Výstup rclone je príliš veľký.": "The rclone output is too large.",
    "rclone odpovedal neočakávane.": "rclone answered unexpectedly.",
    "Zrušené.": "Cancelled.",
    "rclone zlyhal (kód %d).": "rclone failed (code %d).",
    "Neplatná hodnota: %s": "Invalid value: %s",
    "Táto služba tu nie je podporovaná: %s": "This service is not supported here: %s",
    "Prihlásenie v prehliadači nebolo dokončené.": "The sign-in in the browser was not completed.",
    "Spoločný kľúč rclone už môže byť zrušený. Pridajte úložisko s vlastným kľúčom (vlastný client_id a client_secret, postup je v návode).":
        "rclone's shared key may already be retired. Add the storage with your own key (your own client_id and client_secret, see the guide).",
    "Úložisko sa vytvorilo, ale nepodarilo sa ho nájsť v zozname.": "The storage was created but could not be found in the list.",
    "Služba nepodporuje voľné miesto.": "The service does not report free space.",
    "Úložisko sa nedá odstrániť: %s": "The storage cannot be removed: %s",
    "Služba nemá kontrolné súčty: overená je len veľkosť.": "The service has no checksums: only the size was verified.",
    "Súbory sa po skopírovaní zhodujú (kontrolné súčty).": "The files match after copying (checksums).",
    "Súbory sa po skopírovaní nezhodujú: %s": "The files do not match after copying: %s",
    "Overenie sa nepodarilo: %s": "The verification failed: %s",
    "Rozhranie rclone sa nespustilo.": "The rclone interface did not start.",
    "Heslo musí byť zadané.": "A password is required.",
    "rclone na zadanej ceste nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie ho môcť meniť nikto iný).":
        "The rclone at the given path is not trustworthy (it must belong to you or to the administrator and nobody else may be able to change it).",
    "Adresa v cloude musí mať tvar cloud://MENO/cesta.": "A cloud address must look like cloud://NAME/path.",
    "rclone sa spýtal na niečo, čo tu nie je podporované.": "rclone asked something that is not supported here.",
    "Prihlásenie vyžaduje viac krokov, než appka podporuje.": "The sign-in needs more steps than the app supports.",
    "Názov „%s“ obsahuje „\\“, takýto súbor sa do cloudu nenahrá (cloud by ho čítal ako priečinok). Premenujte ho.":
        "The name “%s” contains “\\”, so this file is not uploaded (the cloud would read it as a folder). Rename it.",
    "Názov „%s“ sa na tomto počítači nedá uložiť (Windows takýto názov nepovoľuje). Premenujte ho v cloude.":
        "The name “%s” cannot be saved on this computer (Windows does not allow such a name). Rename it in the cloud.",
    "Zmena len veľkosti písmen sa v tomto úložisku nerobí (nerozlišuje ich, položka by sa mohla stratiť). Zvoľte iný názov.":
        "Changing only the letter case is not done in this storage (it does not tell them apart, the item could be lost). Choose another name.",
    "Tento príkaz je dvojznačný: „%s“ je zároveň miestna položka. Použite cloud://MENO/cesta alebo ./%s.":
        "This command is ambiguous: “%s” is also a local item. Use cloud://NAME/path or ./%s.",
    "Neplatné alebo už použité číslo požiadavky.": "Invalid or already used request number.",
    "Príliš veľa úloh naraz.": "Too many jobs at once.",
}


class CloudError(Exception):
    """Chyba s textom pre používateľa (už preložený, bez tajomstiev)."""


class Cancelled(CloudError):
    pass


# --- konštanty ---------------------------------------------------------------------------------------------------------

MIN_VERSION = (1, 65)
ACCOUNT = "cloud-rclone-config"                  # položka kľúčenky s heslom ku konfigurácii
ENC_HEADER = b"RCLONE_ENCRYPT_V0:"
NAME_RE = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_-]{1,31}")
LIST_CAP = 32 * 1024 * 1024                      # najviac bajtov výstupu `lsjson`
LIST_LIMIT = 200_000                             # najviac položiek v jednom priečinku
SHORT_TIMEOUT = 120.0
# Zámok pri nastavovaní: držiteľ najdlhšie ~90 s (kľúčenka: čítanie, zápis, kontrola po 30 s) + ENCRYPT_TIMEOUT; čakajúci čaká dlhšie
ENCRYPT_TIMEOUT = 30.0
LOCK_HOLD_MAX = 90.0 + ENCRYPT_TIMEOUT
LOCK_WAIT = LOCK_HOLD_MAX + 30.0
AUTH_TIMEOUT = 600.0

# Pevná sada globálnych prepínačov. Nič z nich nezávisí od vstupu.
FIXED_FLAGS = ["--ask-password=false", "--contimeout", "30s", "--timeout", "2m", "--retries", "2", "--low-level-retries", "3"]
FORBIDDEN_FLAGS = ("--no-check-certificate", "--auto-confirm")   # test sa na ne pozrie: nikdy v príkaze

# Služby v poradí ponuky. type = typ rclone, kind = spôsob zriadenia.
SERVICES: dict[str, dict] = {
    "s3": {"type": "s3", "kind": "keys", "label": "S3 (compatible)", "experimental": False},
    "onedrive": {"type": "onedrive", "kind": "oauth", "label": "OneDrive", "experimental": False},
    "dropbox": {"type": "dropbox", "kind": "oauth", "label": "Dropbox", "experimental": False},
    "drive": {"type": "drive", "kind": "oauth", "label": "Google Drive", "experimental": False},
    "protondrive": {"type": "protondrive", "kind": "login", "label": "Proton Drive", "experimental": True},
}
S3_PROVIDERS = ("AWS", "Ceph", "Cloudflare", "DigitalOcean", "Minio", "Wasabi", "Other")
OAUTH_VALUE = re.compile(r"[A-Za-z0-9._~@/+=-]{1,300}")
LOCAL_URL = re.compile(r"https?://(?:127\.0\.0\.1|localhost)(?::\d{2,5})?/auth[^\s\"']*")   # odkaz na prihlásenie; iné lokálne odkazy v logu nie


def local_auth_url(url) -> bool:
    """Odkaz na prihlásenie, ktorý sa smie otvoriť: len http(s)://127.0.0.1 alebo localhost (rclone počúva lokálne)."""
    return isinstance(url, str) and len(url) <= 600 and not has_control(url) and LOCAL_URL.fullmatch(url) is not None


def service_of_type(rclone_type: str) -> str | None:
    for key, info in SERVICES.items():
        if info["type"] == rclone_type:
            return key
    return None


# --- čistá logika (bez spúšťania programov) -----------------------------------------------------------------------------

def valid_name(name) -> bool:
    return isinstance(name, str) and NAME_RE.fullmatch(name) is not None


_BIDI = set("\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069\u200e\u200f\u061c\u2028\u2029")


def has_control(text: str) -> bool:
    """Riadiace (aj C1), oddeľovače riadkov a znaky meniace smer písma: v mene ani ceste nemajú čo robiť."""
    return any(ord(c) < 32 or ord(c) == 127 or 0x80 <= ord(c) <= 0x9F or c in _BIDI for c in text)


def clean_text(text, limit: int = 300) -> str:
    """Text zo siete alebo z rclone do správy: riadiace znaky na medzeru, zkrátené, tajomstvá zakryté."""
    text = "".join(" " if has_control(c) else c for c in str(text))
    text = re.sub(r"(?i)\b(access[_-]?token|refresh[_-]?token|client[_-]?secret|secret[_-]?access[_-]?key|password|passwd|authorization|bearer|token)"
                  r"(\"?\s*[:=]\s*\"?|\s+)[^\s\",;&]+", r"\1\2***", text)
    text = " ".join(text.split())
    return text if len(text) <= limit else text[:limit - 1] + "…"


def bad_entry_name(name) -> bool:
    """Meno položky z cloudu, ktoré sa nesmie zobraziť ani použiť v ceste. „\\“ sa odmieta (nie je oddeľovač, ale clean_path ju
    odmieta tiež): položka `a\\b` by inak dostala adresu `a/b` a akcie by zasiahli iný objekt."""
    return (not isinstance(name, str) or not name or name in (".", "..") or len(name) > 1024
            or "/" in name or "\\" in name or has_control(name))


_WIN_BAD_CHARS = set('<>:"|?*\\/')
_WIN_RESERVED = re.compile(r"(?i)(?:CON|PRN|AUX|NUL|CONIN\$|CONOUT\$|COM[0-9\u00b9\u00b2\u00b3]|LPT[0-9\u00b9\u00b2\u00b3])")
CHECK_WIN_NAMES = ON_WINDOWS   # kontrola názvov pri ukladaní do miestneho priečinka Windowsu (čistá funkcia nižšie sa testuje všade)


def win_unsafe_name(name) -> bool:
    """Meno, ktoré je pre miestny súbor vo Windowse nebezpečné: s <>:"|?*\\ (aj „C:foo“ a prúd „a:b“), rezervované zariadenie
    (CON, PRN, AUX, NUL, COM1-9, LPT1-9 s príponou aj bez nej), koncová bodka alebo medzera."""
    if not isinstance(name, str) or not name:
        return True
    if any(c in _WIN_BAD_CHARS for c in name) or has_control(name) or name != name.rstrip(" ."):
        return True
    return _WIN_RESERVED.fullmatch(name.split(".", 1)[0].rstrip(" ")) is not None


def child_inside(parent: str, target: str, pm=os.path) -> bool:
    """Cieľ je PRIAMO v priečinku `parent` (po normalizácii; žiadne „..“, žiadna zmena disku). `pm` = os.path alebo ntpath (testy)."""
    p, t = pm.normcase(pm.normpath(parent)), pm.normcase(pm.normpath(target))
    return bool(pm.basename(t)) and pm.dirname(t) == p and pm.splitdrive(t)[0] == pm.splitdrive(p)[0]


def audit_tree(root: str, pm=os.path, walker=os.walk, real=os.path.realpath, win: bool = CHECK_WIN_NAMES, limit: int = 20) -> list[str]:
    """Po stiahnutí priečinka: prejde strom pod `root` a vráti (po `limit`) cesty, ktoré treba skontrolovať: položka, ktorej skutočná
    cesta (realpath) neleží tam, kde sa zdá (odkaz, spojenie priečinkov, presmerovanie mimo cieľa), a pri Windowse aj meno, ktoré
    tam nie je bezpečné (rezervované, so zakázaným znakom, koncová bodka/medzera). Do odkazov sa nevstupuje."""
    found: list[str] = []

    def shown(path: str) -> str:
        # Nie relpath: Windows 10 a Server 2022 z mena „con“ urobia zariadenie „\\\\.\\con“ a relpath by spadol. Cesty z walk začínajú `root`.
        return clean_text(path[len(root):].lstrip("\\/" if pm.sep == "\\" else "/") or ".", 120)
    top = pm.normcase(real(root))
    for dirpath, dirnames, filenames in walker(root, followlinks=False):
        here = real(dirpath)
        if pm.normcase(here) != top and not pm.normcase(here).startswith(top.rstrip("\\/") + pm.sep):
            found.append(shown(dirpath))
            dirnames[:] = []
            continue
        for name in list(dirnames) + list(filenames):
            full = pm.join(dirpath, name)
            if pm.normcase(real(full)) != pm.normcase(pm.join(here, name)) or (win and win_unsafe_name(name)):
                found.append(shown(full))
                if name in dirnames:
                    dirnames.remove(name)
        if len(found) >= limit:
            break
    return found[:limit]


def is_link(path: str) -> bool:
    """Symbolický odkaz alebo (Windows) spojenie priečinkov, ktoré `os.path.islink` nepozná (Python < 3.12 ho nerozozná)."""
    return os.path.islink(path) or bool(getattr(os.path, "isjunction", lambda _p: False)(path))


def local_child(parent: str, name: str) -> str:
    """Miestna cesta položky `name` v priečinku `parent`: zložená spojením (nie os.path.join, ktorý by pri „C:foo“ zahodil priečinok)
    a overená, že leží priamo v `parent`. Pri Windowse sa navyše odmietnu mená, ktoré tam nie sú bezpečné."""
    if bad_entry_name(name) or (CHECK_WIN_NAMES and win_unsafe_name(name)):
        raise CloudError(T("Názov „%s“ sa na tomto počítači nedá uložiť (Windows takýto názov nepovoľuje). Premenujte ho v cloude.") % clean_text(name, 80))
    target = parent.rstrip("\\/" if ON_WINDOWS else "/") + os.sep + name
    if not child_inside(parent, target):
        raise CloudError(T("Neplatná cesta v cloude."))
    return target


def _fold(text: str) -> str:
    """Porovnávací tvar mena: normalizácia NFC a zhodenie veľkosti písmen (NFC po casefold, lebo casefold môže zloženie zmeniť)."""
    import unicodedata
    return unicodedata.normalize("NFC", unicodedata.normalize("NFC", text).casefold())


def clean_path(path) -> str:
    """Cesta vo zdroji: bez úvodnej lomky, bez „.“ a „..“, bez riadiacich znakov; prázdna = koreň."""
    if not isinstance(path, str) or len(path) > 4096 or has_control(path):
        raise CloudError(T("Neplatná cesta v cloude."))
    if "\\" in path:   # „\\“ sa neprekladá na „/“: adresa by potom pomenovala iný objekt, než bol vypísaný
        raise CloudError(T("Neplatná cesta v cloude."))
    parts = [p for p in path.split("/") if p not in ("", ".")]
    if ".." in parts:
        raise CloudError(T("Neplatná cesta v cloude."))
    return "/".join(parts)


def join_path(base: str, name: str) -> str:
    if bad_entry_name(name):
        raise CloudError(T("Neplatná cesta v cloude."))
    return clean_path(base + "/" + name if base else name)


def suggest_name(service: str, existing) -> str:
    """Predvolený názov nového úložiska podľa služby: „onedrive“, a keď je obsadený „onedrive-2“, „onedrive-3“ …"""
    base = {"drive": "gdrive", "protondrive": "proton"}.get(service, service if valid_name(service) else "cloud")
    taken = {n.lower() for n in existing}
    candidate, number = base, 1
    while candidate.lower() in taken:
        number += 1
        candidate = f"{base}-{number}"
    return candidate


def name_problem(name: str, existing) -> str | None:
    """Text o tom, prečo sa názov nedá použiť (neplatný alebo obsadený – bez ohľadu na veľkosť písmen), alebo None."""
    if not valid_name(name):
        return T("Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov).")
    if name.lower() in {n.lower() for n in existing}:
        return T("Úložisko „%s“ už existuje.") % name
    return None


SCHEME = "cloud://"


def is_cloud_address(text) -> bool:
    """Adresa panelu „cloud://MENO/cesta“ (schéma bez ohľadu na veľkosť písmen)."""
    return isinstance(text, str) and text[:len(SCHEME)].lower() == SCHEME


def parse_address(text) -> tuple[str, str]:
    """„cloud://MENO/cesta“ -> (MENO, cesta bez úvodnej lomky). Nepriateľský vstup (prázdne meno, „..“, riadiace znaky, meno s
    dvojbodkou) = CloudError. Nič sa nedekóduje (%xx ostane doslovne); „?“ a „#“ sú obyčajné znaky mena."""
    if not is_cloud_address(text) or len(text) > 4200:
        raise CloudError(T("Adresa v cloude musí mať tvar cloud://MENO/cesta."))
    rest = text[len(SCHEME):]
    name, _, path = rest.partition("/")
    if not valid_name(name):
        raise CloudError(T("Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov)."))
    return name, clean_path(path)


def format_address(name: str, path: str = "") -> str:
    """(MENO, cesta) -> „cloud://MENO/cesta“ (koreň: „cloud://MENO/“)."""
    return f"{SCHEME}{remote_spec(name, path).split(':', 1)[0]}/{clean_path(path)}"


def remote_spec(name: str, path: str = "") -> str:
    """„MENO:cesta“, vždy zložené tu (nikdy z textu od používateľa)."""
    if not valid_name(name):
        raise CloudError(T("Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov)."))
    return f"{name}:{clean_path(path)}"


def local_arg(path) -> str:
    """Miestna cesta pre rclone: vždy absolútna (nikdy sa nezačína „-“, ani nevyzerá ako „meno:cesta“)."""
    if not isinstance(path, str) or not path or "\0" in path or has_control(path):
        raise CloudError(T("Miestna cesta musí byť absolútna a bez riadiacich znakov."))
    if ON_WINDOWS and (path.startswith(("\\\\", "//")) or path.replace("/", "\\").startswith("\\\\")):
        raise CloudError(T("Sieťové cesty (\\\\server) sa tu nepoužívajú."))
    if not os.path.isabs(path) or (ON_WINDOWS and not os.path.splitdrive(path)[0]):
        raise CloudError(T("Miestna cesta musí byť absolútna a bez riadiacich znakov."))
    return os.path.abspath(path)


def parse_lsjson(text: str, limit: int = LIST_LIMIT) -> tuple[list[dict], int, bool]:
    """Výstup `lsjson` na [{name, dir, size, mtime}], počet zahodených (zlé meno) a či sa výpis skrátil."""
    try:
        data = json.loads(text)
    except (ValueError, RecursionError):
        raise CloudError(T("rclone odpovedal neočakávane.")) from None
    if not isinstance(data, list):
        raise CloudError(T("rclone odpovedal neočakávane."))
    entries: list[dict] = []
    skipped = 0
    truncated = False
    for item in data:
        if not isinstance(item, dict):
            skipped += 1
            continue
        name = item.get("Name")
        if bad_entry_name(name):
            skipped += 1
            continue
        if len(entries) >= limit:
            truncated = True
            break
        is_dir = item.get("IsDir") is True
        size = item.get("Size")
        size = size if isinstance(size, int) and not isinstance(size, bool) and size >= 0 else -1
        mtime = item.get("ModTime")
        mtime = mtime if isinstance(mtime, str) and len(mtime) <= 40 and not has_control(mtime) else ""
        entries.append({"name": name, "dir": is_dir, "size": -1 if is_dir else size, "mtime": mtime})
    return entries, skipped, truncated


def parse_stat(text: str) -> dict | None:
    """`lsjson --stat` jednej položky: {name, dir, size, mtime} alebo None, keď nemá zmysluplný tvar."""
    try:
        item = json.loads(text)
    except (ValueError, RecursionError):
        return None
    if not isinstance(item, dict):
        return None
    if item.get("Name") == "" and item.get("IsDir") is True:   # rclone dáva priečinku pri --stat prázdne meno
        item = dict(item, Name="_")
    entries, skipped, _ = parse_lsjson(json.dumps([item]))
    return entries[0] if entries and not skipped else None


def parse_stats_line(line: str) -> dict | None:
    """Riadok JSON logu rclone so štatistikami -> {bytes, total, speed, eta, files, total_files, current} alebo None."""
    if not line.startswith("{"):
        return None
    try:
        data = json.loads(line)
    except (ValueError, RecursionError):
        return None
    stats = data.get("stats") if isinstance(data, dict) else None
    if not isinstance(stats, dict):
        return None

    def number(key, default=0):
        value = stats.get(key)
        return value if isinstance(value, (int, float)) and not isinstance(value, bool) and value >= 0 else default

    eta = stats.get("eta")
    current = ""
    moving = stats.get("transferring")
    if isinstance(moving, list) and moving and isinstance(moving[0], dict) and isinstance(moving[0].get("name"), str):
        current = clean_text(moving[0]["name"], 120)
    return {"bytes": int(number("bytes")), "total": int(number("totalBytes")), "speed": float(number("speed")),
            "eta": int(eta) if isinstance(eta, (int, float)) and not isinstance(eta, bool) and eta >= 0 else None,
            "files": int(number("transfers")), "total_files": int(number("totalTransfers")), "errors": int(number("errors")),
            "current": current}


def log_message(line: str) -> tuple[str, str] | None:
    """Riadok JSON logu -> (úroveň, text) alebo None."""
    if not line.startswith("{"):
        return None
    try:
        data = json.loads(line)
    except (ValueError, RecursionError):
        return None
    if isinstance(data, dict) and isinstance(data.get("msg"), str):
        return str(data.get("level", "")), data["msg"]
    return None


def parse_combined(text: str) -> dict:
    """Správa `check --combined -`: riadky „= cesta“, „- cesta“ (len v cieli), „+ cesta“ (chýba v cieli), „* cesta“ (líši sa),
    „! cesta“ (chyba čítania). -> {equal, missing, differ, errors} počty."""
    counts = {"equal": 0, "missing": 0, "differ": 0, "errors": 0, "extra": 0}
    for line in text.splitlines():
        if len(line) < 2 or line[1] != " ":
            continue
        key = {"=": "equal", "+": "missing", "*": "differ", "!": "errors", "-": "extra"}.get(line[0])
        if key:
            counts[key] += 1
    return counts


# Celé slová v názve otázky, ktoré znamenajú tajomstvo („encoding“ ani „pinned“ to nie sú)
SECRET_WORDS = frozenset({"pass", "password", "passwd", "passphrase", "secret", "token", "code", "2fa", "otp", "pin"})

# Služby, kde kontrolný súčet je metadátum zapísané nahrávajúcim klientom (nie vždy to, čo server skutočne drží)
CLIENT_HASH_TYPES = frozenset({"s3", "b2", "azureblob", "swift", "webdav"})
DOWNLOAD_VERIFY_LIMIT = 1 << 30   # do tohto objemu sa overuje sťahovaním dát späť (`check --download`)

NO_HASH_NOTICE = re.compile(r"(?i)hashes could not be checked|no common hash|hash unsupported|sizes identical|hashes? (?:are )?not supported")


def child_env(extra: dict | None = None) -> dict[str, str]:
    """Prostredie potomka: zdedené bez RCLONE_*, LD_*, DYLD_* a pod. (aby ním používateľ nepresmeroval konfiguráciu ani
    nepridal prepínače); k tomu naše premenné."""
    env: dict[str, str] = {}
    for key, value in os.environ.items():
        up = key.upper()
        if up.startswith(("RCLONE_", "LD_", "DYLD_")) or up in ("GODEBUG", "GOFLAGS", "RSC_CLOUD_PW", "RSCC_CLOUD_PASS", "SSLKEYLOGFILE"):
            continue
        env[key] = value
    env.update(extra or {})
    return env


def safe_cwd() -> str:
    return (os.environ.get("SystemRoot") or "C:\\Windows") if ON_WINDOWS else "/"


# --- vyhľadanie rclone --------------------------------------------------------------------------------------------------

# Kontrola dôveryhodnosti programu je spoločná (rsc_paths): rclone, Ollama aj vlastné cesty k pomocným programom.
from rsc_paths import (ADMIN_GID, _ancestors_trusted, _dir_trusted, _group_write_ok, _link_chain_trusted,  # noqa: E402,F401
                       _windows_trusted, trusted_executable as _usable)


def find_rclone(path_env: str | None = None) -> str | None:
    """Vlastná cesta z Pomocných nástrojov (ak je nastavená a prejde kontrolou), potom pevné systémové miesta a položky PATH
    s absolútnou cestou (bez aktuálneho priečinka)."""
    if path_env is None and (custom := rsc_paths.custom_tool("rclone")):
        return custom
    names = ["rclone.exe"] if ON_WINDOWS else ["rclone"]
    fixed: list[str] = []
    if ON_WINDOWS:
        for var in ("ProgramFiles", "ProgramFiles(x86)"):
            if os.environ.get(var):
                fixed.append(os.path.join(os.environ[var], "rclone"))
        if os.environ.get("LOCALAPPDATA"):
            fixed.append(os.path.join(os.environ["LOCALAPPDATA"], "Microsoft", "WinGet", "Links"))
    else:
        fixed = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/snap/bin", "/var/lib/flatpak/exports/bin"]
    dirs = list(fixed)
    for entry in (os.environ.get("PATH", "") if path_env is None else path_env).split(os.pathsep):
        entry = entry.strip().strip('"')
        if ON_WINDOWS and (not os.path.splitdrive(entry)[0] or entry.startswith(("\\\\", "//"))):
            continue   # Windows: len položky s diskom (nie relatívne ani sieťové \\server)
        if entry and os.path.isabs(entry) and entry not in dirs:
            dirs.append(entry)
    for folder in dirs:
        for name in names:
            candidate = os.path.join(folder, name)
            if _usable(candidate):
                return candidate
    return None


def parse_version(text: str) -> tuple[int, ...]:
    match = re.search(r"(?m)^rclone\s+v?(\d+(?:\.\d+)+)", text or "")
    return tuple(int(n) for n in match.group(1).split(".")) if match else ()


def format_version(version: tuple[int, ...]) -> str:
    return ".".join(str(n) for n in version)


# --- spustenie programu --------------------------------------------------------------------------------------------------

def _terminate(process: subprocess.Popen, grace: float = 5.0) -> None:
    """Skupina procesov: najprv slušne (SIGTERM, rclone upratá čiastočné súbory), po `grace` násilne."""
    if rsc_mkv._wait_exit(process, 0):   # bez zberu (WNOWAIT): zombie drží pid, killpg nezasiahne cudziu skupinu
        # rodič skončil, ale potomkovia môžu držať rúru
        with contextlib.suppress(OSError, ProcessLookupError, AttributeError):
            if not ON_WINDOWS:
                os.killpg(process.pid, signal.SIGKILL)
        with contextlib.suppress(OSError, subprocess.TimeoutExpired):
            process.wait(timeout=5)
        return
    try:
        if ON_WINDOWS:
            process.terminate()
        else:
            os.killpg(process.pid, signal.SIGTERM)
    except (OSError, ProcessLookupError):
        pass
    try:
        process.wait(timeout=grace)
    except subprocess.TimeoutExpired:
        with contextlib.suppress(OSError, ProcessLookupError):
            if ON_WINDOWS:
                process.kill()
            else:
                os.killpg(process.pid, signal.SIGKILL)
        with contextlib.suppress(subprocess.TimeoutExpired):
            process.wait(timeout=5)


class Result:
    __slots__ = ("rc", "out", "err_lines", "timed_out", "cancelled", "overflow")

    def __init__(self) -> None:
        self.rc = -1
        self.out = b""
        self.err_lines: list[str] = []
        self.timed_out = False
        self.cancelled = False
        self.overflow = False


_DEATH_PREFIX: list[str] | None = None


def death_prefix() -> list[str]:
    """Linux: predpona príkazu `setpriv --pdeathsig KILL`, po ktorej potomok dostane SIGKILL, keď zanikne rodič (tvrdé zabitie appky či
    `rscc`; rclone by inak ostal bežať sám). Bez `preexec_fn` (ten sa v procese s vláknami nesmie používať): robí to samostatný
    program. Signál sa viaže na VLÁKNO, ktoré potomka spustilo: potomkovia sa spúšťajú vo vlákne, ktoré na nich počká.
    Inde (macOS, Windows) alebo bez setpriv je prázdna: potom platí len zabíjanie pri zrušení a pri skončení appky
    (osirelý rclone dobehne prenos)."""
    global _DEATH_PREFIX
    if _DEATH_PREFIX is None:
        _DEATH_PREFIX = []
        if sys.platform.startswith("linux"):
            for candidate in ("/usr/bin/setpriv", "/bin/setpriv"):
                if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
                    try:
                        ok = subprocess.run([candidate, "--pdeathsig", "KILL", "true"], stdin=subprocess.DEVNULL, capture_output=True,  # console-ok: Linux only (setpriv)
                                            timeout=10).returncode == 0
                    except (OSError, subprocess.SubprocessError):
                        ok = False
                    if ok:
                        _DEATH_PREFIX = [candidate, "--pdeathsig", "KILL"]
                    break
    return list(_DEATH_PREFIX)


# Strážca (macOS, Linux bez setpriv): drží koniec rúry od appky; keď sa rúra zavrie (appka zanikla akokoľvek, aj SIGKILL),
# ukončí skupinu procesov rcd. Pri bežnom zatvorení sa strážca zruší skôr, než sa rcd pozbiera (číslo skupiny je stále naše).
_GUARD_SCRIPT = 'while read -r _; do :; done; kill -s KILL -- "-$1"'


def start_guard(group: int) -> subprocess.Popen | None:
    try:
        return subprocess.Popen(["/bin/sh", "-c", _GUARD_SCRIPT, "sh", str(group)], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,  # console-ok: POSIX only
                                stderr=subprocess.DEVNULL, cwd="/", env={"LC_ALL": "C"}, start_new_session=True)
    except (OSError, ValueError):
        return None


def end_guard(guard: subprocess.Popen | None) -> None:
    if guard is None:
        return
    with contextlib.suppress(OSError):
        guard.kill()   # najprv zabiť: zatvorenie rúry by inak spustilo ukončenie skupiny
    with contextlib.suppress(OSError):
        guard.stdin.close()
    with contextlib.suppress(OSError, subprocess.SubprocessError):
        guard.wait(timeout=5)


def run_process(argv: list[str], env: dict, timeout: float, cap: int = 1 << 20, on_line=None, cancel: threading.Event | None = None,
                stdin_data: bytes | None = None, grace: float = 5.0) -> Result:
    """Program bez shellu, s časovým limitom, výstup (stdout) najviac `cap` bajtov (viac = zabitie, `overflow`), riadky stderr
    sa posielajú do `on_line` a posledných 200 sa vráti. `cancel` zabije skupinu procesov."""
    kwargs: dict = dict(NO_WINDOW)
    if ON_WINDOWS:
        kwargs["creationflags"] = kwargs.get("creationflags", 0) | 0x00000200   # CREATE_NEW_PROCESS_GROUP
    else:
        kwargs["start_new_session"] = True
        argv = death_prefix() + argv
    result = Result()
    try:
        process = subprocess.Popen(argv, stdin=subprocess.PIPE if stdin_data is not None else subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, cwd=safe_cwd(), **kwargs)
    except OSError as problem:
        raise CloudError(clean_text(problem)) from None
    chunks: list[bytes] = []
    size = 0
    tail: collections.deque = collections.deque(maxlen=200)

    def pump_out() -> None:
        nonlocal size
        try:
            while True:
                data = process.stdout.read(65536)
                if not data:
                    return
                if size < cap:
                    chunks.append(data[:cap - size])
                size += len(data)
                if size > cap:
                    result.overflow = True
                    _terminate(process, 1.0)
                    return
        except (OSError, ValueError):
            return

    def pump_err() -> None:
        try:
            while True:
                raw = process.stderr.readline(65536)
                if not raw:
                    return
                text = raw.decode("utf-8", "replace").rstrip("\r\n")
                tail.append(text)
                if on_line is not None:
                    with contextlib.suppress(Exception):
                        on_line(text)
        except (OSError, ValueError):
            return

    readers = [threading.Thread(target=pump_out, daemon=True), threading.Thread(target=pump_err, daemon=True)]
    try:
        for reader in readers:
            reader.start()
        if stdin_data is not None:
            with contextlib.suppress(OSError, ValueError):
                process.stdin.write(stdin_data)
                process.stdin.close()
        deadline = time.monotonic() + timeout
        while process.poll() is None:
            if cancel is not None and cancel.is_set():
                result.cancelled = True
                _terminate(process, grace)
                break
            if time.monotonic() > deadline:
                result.timed_out = True
                _terminate(process, grace)
                break
            try:
                process.wait(timeout=0.1)
            except subprocess.TimeoutExpired:
                pass
    except BaseException:
        # Ctrl-C (KeyboardInterrupt), SIGTERM zmenený na výnimku, SystemExit: rclone nesmie ostať bežať
        with contextlib.suppress(Exception):
            _terminate(process, min(grace, 3.0))
        for stream in (process.stdout, process.stderr):
            with contextlib.suppress(OSError, ValueError):
                if stream:
                    stream.close()
        raise
    for reader in readers:
        reader.join(5)
    _terminate(process, 1.0)   # potomkovia, čo držia rúru
    for stream in (process.stdout, process.stderr):
        with contextlib.suppress(OSError, ValueError):
            if stream:
                stream.close()
    result.rc = process.returncode if process.returncode is not None else -1
    result.out = b"".join(chunks)
    result.err_lines = list(tail)
    return result


def mask_values(text: str, values) -> str:
    """Zakryje každú z odovzdaných hodnôt (kľúč, meno, heslo, kód) v texte chyby; kratšie ako 3 znaky nie (zakryl by pol vety)."""
    for hidden in sorted({v for v in values if isinstance(v, str) and len(v) >= 3}, key=len, reverse=True):
        text = text.replace(hidden, "***")
    return text


def error_text(lines: list[str], secrets_to_hide: tuple = ()) -> str:
    """Posledné chyby z logu rclone ako jedna bezpečná veta."""
    messages: list[str] = []
    for line in lines:
        parsed = log_message(line)
        if parsed is not None:
            level, text = parsed
            if level in ("error", "critical", "fatal") and text.strip():
                messages.append(text)
        elif line.strip() and not line.startswith("{"):
            messages.append(line)
    text = " | ".join(dict.fromkeys(messages[-3:])) if messages else ""
    for hidden in secrets_to_hide:
        if hidden:
            text = text.replace(hidden, "***")
    return clean_text(text, 400)


# --- kľúčenky ------------------------------------------------------------------------------------------------------------

class MacKeychain:
    """Kľúčenka macOS cez `security`; heslo sa ukladá cez `security -i` (príkaz zo stdin, nie z argumentov)."""
    SERVICE = "Rsync Commander"
    TOOL = "/usr/bin/security"

    def get(self, account: str) -> str | None:
        try:
            done = subprocess.run([self.TOOL, "find-generic-password", "-s", self.SERVICE, "-a", account, "-w"],  # console-ok: macOS only (security)
                                  capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            return None
        value = done.stdout.rstrip("\n")
        return value if done.returncode == 0 and value else None

    def set(self, account: str, password: str) -> bool:
        if not re.fullmatch(r"[A-Za-z0-9_-]{16,200}", password) or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", account):
            return False
        try:
            done = subprocess.run([self.TOOL, "-i"], input=f'add-generic-password -U -s "{self.SERVICE}" -a "{account}" -w "{password}"\n',  # console-ok: macOS only (security)
                                  capture_output=True, text=True, timeout=30)
        except (OSError, subprocess.SubprocessError):
            return False
        return done.returncode == 0


class SecretTool:
    """Peňaženka Linuxu cez secret-tool (rovnaká služba ako pre heslá serverov)."""
    SERVICE = "Rsync Commander"

    def get(self, account: str) -> str | None:
        try:
            done = subprocess.run(["secret-tool", "lookup", "service", self.SERVICE, "account", account],  # console-ok: not on Windows (secret-tool)
                                  capture_output=True, text=True, timeout=30, stdin=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            return None
        value = done.stdout.rstrip("\n")
        return value if done.returncode == 0 and value else None

    def set(self, account: str, password: str) -> bool:
        try:
            return subprocess.run(["secret-tool", "store", f"--label=Rsync Commander: {account}", "service", self.SERVICE, "account", account],  # console-ok: not on Windows (secret-tool)
                                  input=password, text=True, capture_output=True, timeout=30).returncode == 0
        except (OSError, subprocess.SubprocessError):
            return False


def default_keystore():
    """macOS: Kľúčenka; Linux: secret-tool; Windows: musí ju dodať volajúci (Správca poverení – Secrets v rscc.py)."""
    if ON_MAC:
        return MacKeychain()
    if not ON_WINDOWS:
        return SecretTool()
    return None


@contextlib.contextmanager
def _file_lock(path, wait: float = LOCK_WAIT, cancel: threading.Event | None = None):
    """Súbor so zámkom medzi procesmi (POSIX flock, Windows msvcrt.locking); čaká najviac `wait` (dlhšie, než môže držiteľ držať),
    potom CloudError s jasnou vetou; `cancel` čakanie preruší (Cancelled)."""
    handle = open(path, "a+b")
    try:
        deadline = time.monotonic() + wait
        while True:
            try:
                if ON_WINDOWS:
                    import msvcrt
                    handle.seek(0)
                    msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
                else:
                    import fcntl
                    fcntl.flock(handle.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except OSError:
                if cancel is not None and cancel.is_set():
                    raise Cancelled(T("Zrušené.")) from None
                if time.monotonic() > deadline:
                    raise CloudError(T("Iný proces práve nastavuje cloudové úložisko. Skúste to o chvíľu znova.")) from None
                time.sleep(0.1)
        yield
    finally:
        with contextlib.suppress(OSError, ValueError):
            if ON_WINDOWS:
                import msvcrt
                handle.seek(0)
                msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)
        handle.close()   # zatvorenie uvoľní aj flock


# --- pomocné súbory a priečinky -------------------------------------------------------------------------------------------

def private_dir(path: Path) -> Path:
    """Priečinok len pre tohto používateľa (0700, nie odkaz, patrí mne)."""
    try:
        path.mkdir(parents=True, exist_ok=True, mode=0o700)
        info = os.lstat(path)
        if stat.S_ISLNK(info.st_mode) or not stat.S_ISDIR(info.st_mode):
            raise OSError("not a folder")
        if not ON_WINDOWS:
            if info.st_uid != os.getuid():
                raise OSError("not mine")
            if info.st_mode & 0o077:
                os.chmod(path, 0o700)
                if os.lstat(path).st_mode & 0o077:
                    raise OSError("not private")
    except OSError:
        raise CloudError(T("Priečinok s nastaveniami cloudu nie je bezpečný (musí patriť vám a nesmie ho čítať nikto iný).")) from None
    return path


def password_command() -> str:
    """Príkaz pre `--password-command`: vypíše heslo z premennej RSC_CLOUD_PW prostredia potomka (v argumentoch nie je)."""
    if ON_WINDOWS:
        root = os.environ.get("SystemRoot") or "C:\\Windows"
        shell = os.path.join(root, "System32", "WindowsPowerShell", "v1.0", "powershell.exe")
        return f'"{shell}" -NoProfile -NonInteractive -Command "[Console]::Out.Write($env:RSC_CLOUD_PW)"'
    for tool in ("/usr/bin/printenv", "/bin/printenv"):
        if os.path.isfile(tool):
            return f"{tool} RSC_CLOUD_PW"
    raise CloudError(T("Heslo ku konfigurácii cloudu sa nedá uložiť do kľúčenky systému, preto sa cloud nepoužije."))


def shutil_rmtree(folder: str) -> None:
    shutil.rmtree(folder, ignore_errors=True)


CHECK_LISTENER_OWNER = ON_WINDOWS   # Windows: pred každým spojením s rcd na TCP overiť, kto na porte počúva (testy to zapínajú všade)
_WIN_ROW = 24                       # MIB_TCPROW_OWNER_PID: state, localAddr, localPort, remoteAddr, remotePort, owningPid (6 × DWORD)


def _parse_tcp_rows(raw: bytes) -> list[tuple[int, int, int, int]] | None:
    """MIB_TCPTABLE_OWNER_PID na [(stav, lokálny port, vzdialený port, pid)] (porty z sieťového poradia); None = poškodená."""
    import struct
    if len(raw) < 4:
        return None
    count = struct.unpack_from("<I", raw, 0)[0]
    if count > 100_000 or len(raw) < 4 + count * _WIN_ROW:
        return None
    rows = []
    for index in range(count):
        state, _addr, port, _raddr, rport, pid = struct.unpack_from("<6I", raw, 4 + index * _WIN_ROW)
        rows.append((state, ((port & 0xFF) << 8) | ((port >> 8) & 0xFF), ((rport & 0xFF) << 8) | ((rport >> 8) & 0xFF), pid))
    return rows


def parse_tcp_listeners(raw: bytes) -> list[tuple[int, int]] | None:
    """Tabuľka `GetExtendedTcpTable(TCP_TABLE_OWNER_PID_LISTENER)` na [(lokálny port, pid)]; None = poškodená."""
    rows = _parse_tcp_rows(raw)
    return None if rows is None else [(port, pid) for _state, port, _rport, pid in rows]


def parse_tcp_connections(raw: bytes) -> list[tuple[int, int, int]] | None:
    """Tabuľka `GetExtendedTcpTable(TCP_TABLE_OWNER_PID_CONNECTIONS)` na [(lokálny port, vzdialený port, pid)]; None = poškodená."""
    rows = _parse_tcp_rows(raw)
    return None if rows is None else [(port, rport, pid) for _state, port, rport, pid in rows]


def connection_verdict(rows, server_port: int, client_port: int, pid: int) -> bool:
    """Server strana NAŠEJ pripojenej spojky (lokálny port = port rcd, vzdialený = náš zdrojový port) patrí presne jednému procesu a
    je to náš potomok `pid`. Overuje sa až po `connect()` a pred odoslaním tajomstva, takže výmena poslucháča medzi kontrolou
    a pripojením nepomôže (None = tabuľku sa nepodarilo prečítať = nedôverovať)."""
    if rows is None:
        return False
    mine = [row for row in rows if row[0] == server_port and row[1] == client_port]
    return len(mine) == 1 and mine[0][2] == pid


def listener_verdict(rows, port: int, pid: int) -> bool:
    """Na `port` počúva presne JEDEN proces a je to náš potomok `pid` (nik iný ho nezdieľa ani neobsadil; None = tabuľku sa nepodarilo
    prečítať = nedôverovať)."""
    if rows is None:
        return False
    mine = [row for row in rows if row[0] == port]
    return len(mine) == 1 and mine[0][1] == pid


def _windows_tcp_table(table_class: int) -> bytes | None:
    try:
        import ctypes
        from ctypes import wintypes
        api = ctypes.WinDLL("iphlpapi")
        size = wintypes.DWORD(0)
        for _attempt in range(6):
            buffer = ctypes.create_string_buffer(max(size.value, 1))
            status = api.GetExtendedTcpTable(buffer, ctypes.byref(size), False, 2, table_class, 0)   # AF_INET
            if status == 0:
                return buffer.raw[:size.value]
            if status != 122:   # ERROR_INSUFFICIENT_BUFFER
                return None
        return None
    except Exception:   # noqa: BLE001
        return None


def windows_connection_table() -> list[tuple[int, int, int]] | None:
    """Len Windows: [(lokálny port, vzdialený port, pid)] všetkých IPv4 spojení (TCP_TABLE_OWNER_PID_CONNECTIONS = 4) alebo None."""
    raw = _windows_tcp_table(4)
    return None if raw is None else parse_tcp_connections(raw)


def connection_table() -> list[tuple[int, int, int]] | None:
    return windows_connection_table()


def windows_listener_table() -> list[tuple[int, int]] | None:
    """Len Windows (ctypes, iphlpapi): [(port, pid)] všetkých IPv4 poslucháčov (TCP_TABLE_OWNER_PID_LISTENER = 3), alebo None pri chybe.
    Poznámka: rclone spustený cez „shim“ (Scoop) počúva ako DIEŤA nášho potomka, nie ako náš potomok: takýto rclone sa odmietne
    (spoľahlivo zistiť rodiča by chcelo snímku procesov); nainštalujte rclone cez winget alebo z rclone.org."""
    raw = _windows_tcp_table(3)
    return None if raw is None else parse_tcp_listeners(raw)


def listener_table() -> list[tuple[int, int]] | None:
    return windows_listener_table()


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.bind(("127.0.0.1", 0))
        return probe.getsockname()[1]


class RcSession:
    """Jeden beh `rclone rcd` s najmenším možným povrchom:
    - POSIX: unix socket v čerstvom súkromnom priečinku (mkdtemp, 0700) – žiadny sieťový port, nikto iný sa k nemu nedostane
      ani ho nemôže obsadiť; na Windowse (alebo pri príliš dlhej ceste) `127.0.0.1:0`: port vyberie samotný rclone a my
      prečítame adresu z jeho vlastného riadka „Serving remote control on …“ (nikdy nie vopred zistený voľný port);
    - vždy s povinným prihlásením (náhodné meno a heslo na každý beh, len cez prostredie potomka, nikdy v argumentoch);
    - pred prvou požiadavkou s tajomstvom: potomok stále beží, server odmietne požiadavku bez prihlásenia (listener, ktorý
      odpovedá na všetko, sa tým prezradí) a prijme tú s naším prihlásením.
    `no_browser` (len POSIX): potomok dostane prázdne PATH, takže rclone nenájde program na otvorenie prehliadača a odkaz na
    prihlásenie len vypíše; otvoriť ho má volajúci (po kontrole, že vedie na 127.0.0.1/localhost)."""

    START_TIMEOUT = 15.0   # najviac toľko sekúnd sa čaká na spustenie rcd

    def __init__(self, cloud: "Cloud", use_tcp: bool = False, no_browser: bool = False, on_line=None,
                 cancel: threading.Event | None = None) -> None:
        self.cloud = cloud
        self.cancel = cancel   # kľúč pre Cloud.hard_cancel: úloha, ktorej tento rcd patrí
        self.use_tcp = use_tcp
        self.no_browser = no_browser and not ON_WINDOWS
        self.on_line = on_line
        self.process: subprocess.Popen | None = None
        self.folder: str | None = None
        self.sock_path: str | None = None
        self.announced: list[str] = []
        self.user, self.token = "rsc" + secrets.token_hex(4), secrets.token_urlsafe(24)
        self.auth = "Basic " + base64.b64encode(f"{self.user}:{self.token}".encode()).decode()
        self.aborted = False
        self.guard: subprocess.Popen | None = None   # POSIX bez setpriv: strážca skupiny rcd
        self.job = None                              # Windows: job „ukončiť pri zatvorení“

    def __enter__(self) -> "RcSession":
        cloud = self.cloud
        if not ON_WINDOWS and not self.use_tcp:
            self.folder = tempfile.mkdtemp(prefix="rsc-rc-")   # 0700, patrí mne, vzniká atomicky
            self.sock_path = os.path.join(self.folder, "s")
            if len(self.sock_path) > 100:
                shutil_rmtree(self.folder)
                self.folder = self.sock_path = None
        addr = f"unix://{self.sock_path}" if self.sock_path else "127.0.0.1:0"
        argv = cloud.argv(["rcd", "--rc-addr", addr])
        extra = {"RCLONE_RC_USER": self.user, "RCLONE_RC_PASS": self.token}
        if self.no_browser:
            extra["PATH"] = "/nonexistent-rsc"
        env = cloud.env(extra)
        kwargs: dict = dict(NO_WINDOW)
        if ON_WINDOWS:
            kwargs["creationflags"] = kwargs.get("creationflags", 0) | 0x00000200
        else:
            kwargs["start_new_session"] = True
            prefix = death_prefix()
            argv = prefix + argv
        try:
            self.process = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, env=env,
                                            cwd=safe_cwd(), **kwargs)
        except OSError as problem:
            self.close()
            raise CloudError(clean_text(problem)) from None
        # rcd nesmie prežiť appku zabitú natvrdo (Linux to rieši setpriv v death_prefix)
        if ON_WINDOWS:
            self.job = rsc_paths.kill_on_close_job(self.process)
        elif not prefix:
            self.guard = start_guard(self.process.pid)
        if self.cancel is not None:
            with cloud._sessions_lock:
                cloud._sessions[self.cancel] = self
        threading.Thread(target=self._watch, daemon=True).start()
        try:
            deadline = time.monotonic() + self.START_TIMEOUT
            while not self._ready():
                if self.process.poll() is not None or time.monotonic() > deadline:
                    raise CloudError(T("Rozhranie rclone sa nespustilo."))
                time.sleep(0.15)
            # server musí odmietnuť požiadavku bez prihlásenia a náš potomok musí stále bežať: až potom ide tajomstvo
            try:
                bare, _ = self._call("rc/noop", {}, 2, credentials=False)
            except CloudError:
                bare = 0
            if bare != 401 or self.process.poll() is not None:
                raise CloudError(T("Rozhranie rclone sa nespustilo."))
        except BaseException:
            self.close()
            raise
        return self

    def __exit__(self, *exc) -> None:
        with uninterrupted():   # prerušené zatváranie by nechalo rcd bežať
            self.close()

    def _watch(self) -> None:
        process = self.process
        try:
            while True:
                raw = process.stderr.readline(65536)
                if not raw:
                    return
                text = raw.decode("utf-8", "replace")
                match = re.search(r"Serving remote control on http://(127\.0\.0\.1):(\d{2,5})/", text)
                if match and not self.announced:
                    self.announced.append(match.group(2))
                if self.on_line is not None:
                    with contextlib.suppress(Exception):
                        self.on_line(text.rstrip("\r\n"))
        except (OSError, ValueError):
            return

    def _call(self, method: str, body: dict, timeout: float, credentials: bool = True) -> tuple[int, dict]:
        import http.client
        sock_path = self.sock_path
        if not sock_path and CHECK_LISTENER_OWNER and not listener_verdict(
                listener_table(), int(self.announced[0]) if self.announced else -1, self.process.pid if self.process else -1):
            # Windows: TCP port nie je súkromný ako unix socket; tajomstvo ide len tomu, kto na porte počúva a je to NÁŠ rclone
            raise CloudError(T("Rozhranie rclone sa nespustilo."))

        class UnixConnection(http.client.HTTPConnection):
            def connect(self) -> None:
                self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                self.sock.settimeout(self.timeout)
                self.sock.connect(sock_path)
        if sock_path:
            connection = UnixConnection("localhost", timeout=timeout)
        else:
            connection = http.client.HTTPConnection("127.0.0.1", int(self.announced[0]), timeout=timeout)   # nikdy cez proxy
        headers = {"Content-Type": "application/json"}
        if credentials:
            headers["Authorization"] = self.auth
        try:
            if not sock_path and CHECK_LISTENER_OWNER:
                # pripoj → over, kto je na druhej strane TEJTO spojky → až potom pošli hlavičku s prihlásením (aj telo s tajomstvom)
                connection.connect()
                client_port = connection.sock.getsockname()[1]
                for _attempt in range(6):   # riadok spojky sa v tabuľke môže objaviť o chvíľu neskôr
                    if connection_verdict(connection_table(), int(self.announced[0]), client_port, self.process.pid if self.process else -1):
                        break
                    time.sleep(0.05)
                else:
                    raise CloudError(T("Rozhranie rclone sa nespustilo."))
            connection.request("POST", "/" + method, json.dumps(body).encode(), headers)
            reply = connection.getresponse()
            data = reply.read(1 << 20)
            status = reply.status
        except (OSError, http.client.HTTPException) as problem:
            raise CloudError(clean_text(problem)) from None
        finally:
            connection.close()
        try:
            parsed = json.loads(data or b"{}")
        except ValueError:
            parsed = {}
        return status, parsed if isinstance(parsed, dict) else {}

    def _ready(self) -> bool:
        if self.process.poll() is not None or (not self.sock_path and not self.announced):
            return False
        try:
            status, _ = self._call("rc/noop", {}, 2)
        except CloudError:
            return False
        return status == 200

    def call(self, method: str, body: dict, timeout: float, cancel: threading.Event | None = None) -> tuple[int, dict]:
        """Volanie rcd. S `cancel` sa čaká po častiach a pri zrušení sa potomok zabije (volanie, čo čaká na prihlásenie
        v prehliadači, sa inak prerušiť nedá); vtedy Cancelled."""
        if cancel is None:
            return self._call(method, body, timeout)
        box: dict = {}

        def work() -> None:
            try:
                box["result"] = self._call(method, body, timeout)
            except CloudError as problem:
                box["error"] = problem
        runner = threading.Thread(target=work, daemon=True)
        runner.start()
        while runner.is_alive():
            runner.join(0.1)
            if cancel.is_set():
                self.aborted = True
                if self.process is not None:
                    _terminate(self.process, 1.0)
                runner.join(5)
                raise Cancelled(T("Zrušené."))
        if "error" in box:
            raise box["error"]
        return box["result"]

    def kill_now(self) -> bool:
        """Okamžité SIGKILL skupine procesov tohto rcd (bez čakania na slušné skončenie)."""
        process = self.process
        if process is None or process.poll() is not None:
            return False
        self.aborted = True
        with contextlib.suppress(OSError, ProcessLookupError):
            if ON_WINDOWS:
                process.kill()
            else:
                os.killpg(process.pid, signal.SIGKILL)
        return True

    def close(self) -> None:
        if self.cancel is not None:
            with self.cloud._sessions_lock:
                if self.cloud._sessions.get(self.cancel) is self:
                    del self.cloud._sessions[self.cancel]
        end_guard(self.guard)
        self.guard = None
        if self.process is not None:
            _terminate(self.process, 3.0)
            with contextlib.suppress(OSError, ValueError):
                self.process.stderr.close()
        rsc_paths.close_job(self.job, leave=False)
        self.job = None
        if self.folder:
            shutil_rmtree(self.folder)
            self.folder = None
        self.cloud.fix_permissions()


# --- hlavná trieda ---------------------------------------------------------------------------------------------------------

# Krátky zoznam úložísk (len meno, typ, služba – žiadne tajomstvo) vedľa konfigurácie: ponuka priečinkov ho ukáže hneď, bez rclone
# a bez kľúčenky. Zapisuje ho jadro po každom úspešnom výpise, pridaní a odstránení (aj z `rscc cloud`).
STORAGES_CACHE = "storages.json"


def cached_storages(config_dir) -> list[dict]:
    """[{name, type, service}] z posledného známeho stavu; poškodený alebo chýbajúci súbor = prázdny zoznam (nikdy nevyhodí výnimku)."""
    try:
        with open(Path(config_dir) / STORAGES_CACHE, "rb") as handle:
            data = json.loads(handle.read(1 << 16).decode("utf-8"))
    except (OSError, ValueError, RecursionError):
        return []
    if not isinstance(data, list):
        return []
    return [{"name": item["name"], "type": item["type"], "service": service_of_type(item["type"])} for item in data[:200]
            if isinstance(item, dict) and valid_name(item.get("name")) and isinstance(item.get("type"), str) and len(item["type"]) <= 40]


def storages_outdated(config_dir) -> bool:
    """Konfigurácia rclone existuje, ale krátky zoznam úložísk chýba alebo je starší (napr. úložiská nastavené staršou verziou).
    Len pohľad na súbory: bez rclone a bez kľúčenky; bez konfigurácie vždy False."""
    folder = Path(config_dir)
    try:
        config = os.stat(folder / "rclone.conf")
    except OSError:
        return False
    try:
        return os.stat(folder / STORAGES_CACHE).st_mtime < config.st_mtime
    except OSError:
        return True


@contextlib.contextmanager
def uninterrupted():
    """Upratovanie, ktoré druhé Ctrl+C (ani SIGTERM či SIGHUP) nepreruší. Len v hlavnom vlákne (inde signály Python nedostáva)."""
    if threading.current_thread() is not threading.main_thread():
        yield
        return
    saved: list = []
    for name in ("SIGINT", "SIGTERM", "SIGHUP"):
        number = getattr(signal, name, None)
        if number is not None:
            with contextlib.suppress(OSError, ValueError):
                saved.append((number, signal.signal(number, signal.SIG_IGN)))
    try:
        yield
    finally:
        for number, handler in saved:
            if handler is not None:
                signal.signal(number, handler)


class Cloud:
    """Všetko okolo rclone pre jednu konfiguráciu. Vlákna: metódy sa dajú volať súbežne (zoznam počas prenosu)."""

    def __init__(self, config_dir, keystore=None, rclone: str | None = None, *, test_override: bool = False) -> None:
        """`rclone` = explicitná cesta (napr. od okna, ktoré ju už našlo): prechádza tými istými kontrolami dôveryhodnosti ako
        nájdená v PATH. Jediná výnimka je `test_override=True`, ktorý používajú len samotné testy (nie je to premenná prostredia,
        takže ho bežný štart appky nijako nevyvolá)."""
        self.dir = Path(config_dir)
        self.config = self.dir / "rclone.conf"
        self.keystore = keystore if keystore is not None else default_keystore()
        self._rclone = rclone
        self._test_override = bool(test_override and rclone)
        self._password: str | None = os.environ.pop("RSCC_CLOUD_PASS", None) or None   # Mac appka ho môže dodať sama
        self._supplied = bool(self._password)
        self._lock = threading.Lock()
        self._ready = False
        self._sessions: dict[threading.Event, "RcSession"] = {}   # bežiace rcd podľa zrušenia úlohy (pre hard_cancel)
        self._sessions_lock = threading.Lock()

    # -- nástroj
    def resolve_rclone(self) -> str | None:
        """Cesta k rclone alebo None. Aj explicitne zadaná cesta musí prejsť kontrolou dôveryhodnosti (_usable)."""
        if self._rclone:
            return self._rclone if self._test_override or _usable(self._rclone) else None
        return find_rclone()

    def rclone_path(self) -> str:
        path = self.resolve_rclone()
        if not path:
            if self._rclone:
                raise CloudError(T("rclone na zadanej ceste nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie ho môcť meniť nikto iný)."))
            raise CloudError(T("rclone nie je nainštalovaný. Je to voliteľný nástroj, ktorý appka nebalí; nainštalujte ho z rclone.org."))
        return path

    def version(self) -> tuple[int, ...]:
        done = run_process([self.rclone_path(), "version"], child_env(), 20, cap=1 << 16)
        return parse_version(done.out.decode("utf-8", "replace"))

    def check_version(self) -> tuple[int, ...]:
        version = self.version()
        if version and version < MIN_VERSION:
            raise CloudError(T("rclone je príliš starý (%s, treba aspoň %s). Aktualizujte ho (rclone.org).")
                             % (format_version(version), format_version(MIN_VERSION)))
        return version

    def info(self) -> dict:
        """Stav pre okno: nájdený, verzia, či je dosť nový."""
        path = self.resolve_rclone()
        if not path:
            return {"found": False, "path": None, "version": None, "too_old": False, "minimum": format_version(MIN_VERSION),
                    "untrusted": bool(self._rclone)}
        try:
            version = self.version()
        except CloudError:
            version = ()
        return {"found": True, "path": path, "version": format_version(version) if version else None,
                "too_old": bool(version) and version < MIN_VERSION, "minimum": format_version(MIN_VERSION), "untrusted": False}

    # -- konfigurácia a heslo
    def config_state(self) -> str:
        """missing | empty | plain | encrypted"""
        try:
            with open(self.config, "rb") as handle:
                head = handle.read(512)
        except OSError:
            return "missing"
        # novšie rclone píše pred hlavičku komentár „# Encrypted rclone configuration File“
        body = [line for line in head.splitlines() if line.strip() and not line.startswith(b"#")]
        if body and body[0].startswith(ENC_HEADER):
            return "encrypted"
        return "plain" if body else "empty"

    def password(self, create: bool, refresh: bool = False) -> str:
        """Heslo ku konfigurácii. `refresh`: znovu sa prečíta z kľúčenky (iný proces ho mohol medzitým založiť); heslo dodané appkou
        v prostredí (RSCC_CLOUD_PASS) sa nemení."""
        if self._password and not (refresh and not self._supplied):
            return self._password
        if self.keystore is None:
            raise CloudError(T("Heslo ku konfigurácii cloudu sa nedá uložiť do kľúčenky systému, preto sa cloud nepoužije."))
        stored = self.keystore.get(ACCOUNT)
        if stored:
            self._password = stored
            return stored
        if self._password:   # kľúčenka práve neodpovedá, ale heslo už poznáme: nové sa nezakladá
            return self._password
        if not create:
            raise CloudError(T("Konfigurácia cloudu je zašifrovaná, ale jej heslo v kľúčenke chýba. Úložiská treba pridať znova (zmažte súbor %s).") % self.config)
        fresh = secrets.token_urlsafe(32)
        if not self.keystore.set(ACCOUNT, fresh) or self.keystore.get(ACCOUNT) != fresh:
            raise CloudError(T("Heslo ku konfigurácii cloudu sa nedá uložiť do kľúčenky systému, preto sa cloud nepoužije."))
        self._password = fresh
        return fresh

    def fix_permissions(self) -> None:
        if ON_WINDOWS:
            return
        with contextlib.suppress(OSError):
            if self.config.exists() and os.stat(self.config).st_mode & 0o077:
                os.chmod(self.config, 0o600)

    def ensure_config(self, cancel: threading.Event | None = None, wait: float = LOCK_WAIT, hold: float = LOCK_HOLD_MAX) -> None:
        """Súkromný priečinok + šifrovaný konfiguračný súbor. Zlyhanie šifrovania = cloud sa nepoužije (nikdy nešifrovaný).
        Čakanie na zámky (vlákno aj iný proces) je ohraničené a dá sa zrušiť (`cancel`)."""
        if self._ready and self.config_state() == "encrypted":
            return
        deadline = time.monotonic() + wait + hold   # vlákno pred nami môže samo čakať na zámok súboru a potom držať
        while not self._lock.acquire(timeout=0.1):   # zámok vlákien: čaká sa po kúskoch, aby sa dalo zrušiť
            if cancel is not None and cancel.is_set():
                raise Cancelled(T("Zrušené."))
            if time.monotonic() > deadline:
                raise CloudError(T("Iný proces práve nastavuje cloudové úložisko. Skúste to o chvíľu znova."))
        try:
            if self._ready and self.config_state() == "encrypted":
                return
            private_dir(self.dir)
            with _file_lock(self.dir / ".lock", wait, cancel):   # druhý proces (okno + rscc) nesmie založiť druhé heslo ani druhú konfiguráciu
                self._ensure_config_locked()
        finally:
            self._lock.release()

    def _ensure_config_locked(self) -> None:
        state = self.config_state()
        if state == "encrypted":
            self.password(create=False, refresh=True)
        else:
            password = self.password(create=True, refresh=True)
            created = False
            if state == "missing":
                flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0)
                with contextlib.suppress(FileExistsError):
                    os.close(os.open(self.config, flags, 0o600))
                    created = True
            self.fix_permissions()
            argv = [self.rclone_path(), "--config", str(self.config), "--ask-password=false",
                    "--password-command", password_command(), "config", "encryption", "set"]
            done = run_process(argv, child_env({"RSC_CLOUD_PW": password}), ENCRYPT_TIMEOUT, cap=1 << 16)
            if done.rc != 0 or self.config_state() != "encrypted":
                if created:   # zmaže sa len súbor, ktorý práve založil tento beh (nikdy už existujúca konfigurácia)
                    with contextlib.suppress(OSError):
                        os.remove(self.config)
                raise CloudError(T("Konfigurácia cloudu sa nepodarilo zašifrovať, preto sa nepoužije."))
        self.fix_permissions()
        self._ready = True

    # -- spúšťanie rclone
    def argv(self, tail: list[str]) -> list[str]:
        argv = [self.rclone_path(), "--config", str(self.config), *FIXED_FLAGS, *tail]
        assert not any(a in FORBIDDEN_FLAGS for a in argv)
        return argv

    def env(self, extra: dict | None = None) -> dict:
        return child_env({"RCLONE_CONFIG_PASS": self.password(create=False), **(extra or {})})

    def run(self, tail: list[str], timeout: float = SHORT_TIMEOUT, cap: int = 1 << 20, on_line=None, cancel=None,
            extra_env: dict | None = None, stdin_data: bytes | None = None) -> Result:
        self.ensure_config(cancel)
        done = run_process(self.argv(tail), self.env(extra_env), timeout, cap, on_line, cancel, stdin_data)
        self.fix_permissions()
        if done.cancelled:
            raise Cancelled(T("Zrušené."))
        if done.timed_out:
            raise CloudError(T("rclone neodpovedal včas."))
        if done.overflow:
            raise CloudError(T("Výstup rclone je príliš veľký."))
        return done

    def run_ok(self, tail: list[str], **kwargs) -> Result:
        done = self.run(tail, **kwargs)
        if done.rc != 0:
            raise CloudError(error_text(done.err_lines, (self._password or "",)) or T("rclone zlyhal (kód %d).") % done.rc)
        return done

    # -- zdroje
    def remember_storages(self, remotes: list[dict]) -> None:
        """Uloží krátky zoznam úložísk (atomicky, 0600). Chyba zápisu nič nepokazí – ponuka len ostane pri staršom zozname."""
        if not self.dir.is_dir():
            return
        data = json.dumps([{"name": r["name"], "type": r["type"]} for r in remotes]).encode("utf-8")
        temp = None
        try:
            handle, temp = tempfile.mkstemp(prefix=".storages-", dir=self.dir)   # vzniká s právami 0600
            with os.fdopen(handle, "wb") as out:
                out.write(data)
            os.replace(temp, self.dir / STORAGES_CACHE)
        except OSError:
            if temp:
                with contextlib.suppress(OSError):
                    os.unlink(temp)

    def remotes(self) -> list[dict]:
        """[{name, type, service}] (zdroj s menom, ktoré nespĺňa pravidlá, sa zahodí; tajomstvá sa nikdy nevypisujú)."""
        def stamp():
            try:
                found = os.stat(self.config)
            except OSError:
                return None
            return found.st_mtime_ns, found.st_size
        self.ensure_config()   # sám môže konfiguráciu založiť: pečiatka sa berie až po ňom
        before = stamp()
        done = self.run_ok(["listremotes", "--long"], cap=1 << 20)
        out = []
        for line in done.out.decode("utf-8", "replace").splitlines():
            match = re.fullmatch(r"([^\s:]+):\s+(\S+)", line.strip())
            if match and valid_name(match.group(1)):
                out.append({"name": match.group(1), "type": match.group(2), "service": service_of_type(match.group(2))})
        if stamp() == before:   # zmenená počas výpisu: zoznam zapíše ten, kto ju zmenil, starší ho neprepíše
            self.remember_storages(out)
        return out

    def refresh_storages(self) -> bool:
        """Potichu doplní zoznam úložísk, keď je zastaraný. Len pre zašifrovanú konfiguráciu (nič nezakladá ani nezapisuje do
        kľúčenky); akákoľvek chyba sa zahodí."""
        if not storages_outdated(self.dir) or self.config_state() != "encrypted":
            return False
        try:
            self.check_version()
            self.remotes()
        except Exception:  # noqa: BLE001 – obnova na pozadí nikdy nič nehlási
            return False
        return True

    def exists(self, name: str) -> bool:
        return any(r["name"] == name for r in self.remotes())

    def require(self, name: str) -> None:
        if not valid_name(name):
            raise CloudError(T("Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov)."))
        if not self.exists(name):
            raise CloudError(T("Úložisko „%s“ neexistuje.") % name)

    def rcd_session(self, use_tcp: bool = False, no_browser: bool = False, on_line=None, cancel: threading.Event | None = None) -> "RcSession":
        """Ovládacie rozhranie rclone (`rclone rcd`) na jedno použitie: `with cloud.rcd_session() as rcd: rcd.call(…)`."""
        self.ensure_config(cancel)
        return RcSession(self, use_tcp, no_browser, on_line, cancel)

    def hard_cancel(self, cancel: threading.Event) -> bool:
        """Tvrdé zrušenie JEDNEJ úlohy (napr. pridanie úložiska): nastaví jej zrušenie a hneď zabije len jej rcd. Ostatné úlohy (prenos,
        výpisy) bežia ďalej. True = nejaký rcd sa zabil."""
        cancel.set()
        with self._sessions_lock:
            session = self._sessions.get(cancel)
        return session.kill_now() if session is not None else False

    def rc_create(self, name: str, rclone_type: str, parameters: dict, obscure: bool = False, use_tcp: bool = False,
                  cancel: threading.Event | None = None) -> None:
        """Založí zdroj cez `rclone rcd`, aby tajomstvá nešli cez argumenty príkazového riadka (vidno ich v `ps`).

        Prečo rcd a nie `rclone config create`: ten berie hodnoty len z argumentov (nič z prostredia ani zo stdin), takže tajný
        kľúč S3 alebo heslo by bolo vidno v zozname procesov. Rozhranie rcd má najmenší možný povrch (pozri RcSession)."""
        try:
            with self.rcd_session(use_tcp, cancel=cancel) as rcd:
                status, reply = rcd.call("config/create", {"name": name, "type": rclone_type, "parameters": parameters, "opt": {"obscure": obscure}},
                                         60, cancel)
        except Cancelled:
            with contextlib.suppress(CloudError):   # zrušené uprostred: nezanechať polovičný zdroj
                self.remove(name, quiet=True)
            raise
        if status != 200:
            shown = [v for k, v in parameters.items() if k not in ("provider", "env_auth", "scope", "endpoint", "region")]
            raise CloudError(clean_text(mask_values(str(reply.get("error") or "rclone"), shown), 300))

    def add_s3(self, name: str, provider: str, access_key: str, secret_key: str, endpoint: str = "", region: str = "",
               cancel: threading.Event | None = None) -> None:
        if not valid_name(name):
            raise CloudError(T("Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov)."))
        if provider not in S3_PROVIDERS:
            raise CloudError(T("Neplatná hodnota: %s") % "provider")
        if not re.fullmatch(r"[A-Za-z0-9/+=_.@-]{1,200}", access_key or "") or not re.fullmatch(r"[A-Za-z0-9/+=_.@~-]{1,200}", secret_key or ""):
            raise CloudError(T("Neplatná hodnota: %s") % "key")
        if endpoint and (not re.fullmatch(r"(https?://)?[A-Za-z0-9.-]+(:\d{1,5})?(/[A-Za-z0-9._~/-]*)?", endpoint) or len(endpoint) > 300):
            raise CloudError(T("Neplatná hodnota: %s") % "endpoint")
        if region and not re.fullmatch(r"[A-Za-z0-9._-]{1,64}", region):
            raise CloudError(T("Neplatná hodnota: %s") % "region")
        if self.exists(name):
            raise CloudError(T("Úložisko „%s“ už existuje.") % name)
        parameters = {"provider": provider, "access_key_id": access_key, "secret_access_key": secret_key, "env_auth": "false"}
        if endpoint:
            parameters["endpoint"] = endpoint
        if region:
            parameters["region"] = region
        self.rc_create(name, "s3", parameters, cancel=cancel)
        self._created(name)

    def add_login(self, name: str, service: str, username: str, password: str, two_factor: str = "",
                  cancel: threading.Event | None = None) -> None:
        """Proton Drive (experimentálne): meno a heslo (a kód 2FA) cez rcd; heslo rclone zamaskuje (obscure)."""
        if service != "protondrive" or not valid_name(name):
            raise CloudError(T("Táto služba tu nie je podporovaná: %s") % service)
        if not username or len(username) > 200 or has_control(username) or not password or len(password) > 500 or "\0" in password:
            raise CloudError(T("Heslo musí byť zadané."))
        if two_factor and not re.fullmatch(r"\d{6,8}", two_factor):
            raise CloudError(T("Neplatná hodnota: %s") % "2fa")
        if self.exists(name):
            raise CloudError(T("Úložisko „%s“ už existuje.") % name)
        parameters = {"username": username, "password": password}
        if two_factor:
            parameters["2fa"] = two_factor
        self.rc_create(name, "protondrive", parameters, obscure=True, cancel=cancel)
        self._created(name)

    OAUTH_AUTO = {"config_is_local": "true"}   # odpovede, ktoré appka dá sama (prihlasuje sa vždy v prehliadači na tomto počítači)
    OAUTH_MAX_STEPS = 30
    # Google Drive bez vlastného client_id: rclone (od 1.7x, staršie sa nepýtajú) sa spýta, či pokračovať so spoločným kľúčom, a predvolí
    # „nie“. Používateľ si jednoduchú cestu zvolil v okne (kde je o kľúči povedané), preto sa na TÚTO jednu otázku odpovie „áno“.
    SHARED_KEY_QUESTION = "config_shared_client_id"
    CLEANUP_TIMEOUT = 30.0   # zmazanie polovičného úložiska, počas ktorého sa signály ignorujú
    # prihlásenie odmietol Google alebo rclone (nie obsadený port či sieť): len vtedy sa spomenie spoločný kľúč
    REFUSED = re.compile(r"(?i)access[_ ]denied|invalid_client|unauthorized_client|deleted_client|disabled_client|org_internal|"
                         r"admin_policy|invalid_grant|invalid_request|rate.?limit|auth error|failed to (get|fetch) token|couldn't fetch token")
    NETWORK = re.compile(r"(?i)dial tcp|no such host|network is (unreachable|down)|no route to host|connection (refused|reset)|i/o timeout|tls handshake|proxyconnect|"
                         r"context deadline exceeded|timeout awaiting|x509|certificate")
    PORT_BUSY = re.compile(r"(?i)address already in use|only one usage of each socket address")

    @staticmethod
    def question_of(option: dict) -> dict:
        """Otázka rclone na bezpečný tvar pre okno: {name, text, type, default, exclusive, options:[{value, help}]}; všetko čistý text."""
        examples = option.get("Examples")
        options = []
        if isinstance(examples, list):
            for item in examples[:100]:
                if isinstance(item, dict) and isinstance(item.get("Value"), str):
                    options.append({"value": clean_text(item["Value"], 200), "help": clean_text(item.get("Help", ""), 200)})
        default = option.get("DefaultStr") if isinstance(option.get("DefaultStr"), str) else ""
        if not default and isinstance(option.get("ValueStr"), str):
            default = option["ValueStr"]
        kind = option.get("Type") if isinstance(option.get("Type"), str) else "string"
        name = clean_text(option.get("Name", ""), 60)
        # otázka na heslo alebo kód sa v okne ukáže v poli, ktoré písmená skrýva; predvolená hodnota sa pre ňu neposiela
        secret = (option.get("IsPassword") is True or option.get("Sensitive") is True
                  or SECRET_WORDS.intersection(re.split(r"[^a-z0-9]+", re.sub(r"([a-z])([A-Z])", r"\1_\2", name).lower())))
        return {"name": name, "text": clean_text(option.get("Help", ""), 700), "type": clean_text(kind, 20), "secret": bool(secret),
                "default": "" if secret else clean_text(default, 200), "exclusive": option.get("Exclusive") is True and bool(options),
                "options": [] if secret else options}

    def add_oauth(self, name: str, service: str, client_id: str = "", client_secret: str = "", on_url=None, cancel=None, ask=None) -> None:
        """OneDrive, Dropbox, Google Drive cez `rclone rcd` (config/create a config/update v neinteraktívnom režime rclone): žiadne
        údaje (ani client_id a client_secret) nejdú cez argumenty. rclone počúva na 127.0.0.1:53682 a prihlásenie sa robí v
        prehliadači (heslo nikdy nevidíme). `on_url(url)` dostane odkaz na prihlásenie (len http://127.0.0.1 alebo localhost);
        prehliadač rclone sám neotvára (na POSIX), otvára ho volajúci. Ďalšie otázky rclone (napr. ktorý disk OneDrive) idú do
        `ask(question) -> odpoveď` (None alebo Cancelled = zrušenie); bez `ask` sa berie predvolená odpoveď. Zrušenie (`cancel`)
        preruší čakanie na prehliadač a nezanechá polovične založený zdroj."""
        info = SERVICES.get(service)
        if not info or info["kind"] != "oauth" or not valid_name(name):
            raise CloudError(T("Táto služba tu nie je podporovaná: %s") % service)
        if self.exists(name):
            raise CloudError(T("Úložisko „%s“ už existuje.") % name)
        shared_key = service == "drive" and not client_id
        refused = False   # Google alebo rclone prihlásenie odmietli
        parameters: dict = {}
        hidden_answers: list[str] = []   # odpovede na otázky o hesle alebo kóde: nikdy v texte chyby
        for key, value in (("client_id", client_id), ("client_secret", client_secret)):
            if value:
                if not OAUTH_VALUE.fullmatch(value):
                    raise CloudError(T("Neplatná hodnota: %s") % key)
                parameters[key] = value
        if service == "drive":
            parameters["scope"] = "drive"

        def line(text: str) -> None:
            match = LOCAL_URL.search(text)
            if match and on_url is not None and local_auth_url(match.group(0)):
                on_url(match.group(0))
        try:
            with self.rcd_session(no_browser=True, on_line=line, cancel=cancel) as rcd:
                def request(method: str, body: dict) -> tuple[int, dict]:
                    return rcd.call(method, body, AUTH_TIMEOUT, cancel)

                status, reply = request("config/create", {"name": name, "type": info["type"], "parameters": parameters,
                                                          "opt": {"nonInteractive": True}})
                for _step in range(self.OAUTH_MAX_STEPS + 1):
                    if status != 200 or reply.get("Error"):
                        said = str(reply.get("error") or reply.get("Error") or "rclone")
                        if self.PORT_BUSY.search(said):
                            raise CloudError(T("Port 53682, ktorý rclone potrebuje na prihlásenie, už používa iný program (napríklad iné prihlásenie rclone). Zavrite ho a skúste to znova."))
                        refused = bool(self.REFUSED.search(said)) and not self.NETWORK.search(said)
                        raise CloudError(clean_text(mask_values(said, [client_id, client_secret, *hidden_answers]), 300))
                    state = reply.get("State")
                    if not state:
                        break
                    if _step >= self.OAUTH_MAX_STEPS or not isinstance(state, str) or len(state) > 2000:
                        raise CloudError(T("Prihlásenie vyžaduje viac krokov, než appka podporuje."))
                    option = reply.get("Option")
                    if not isinstance(option, dict):
                        raise CloudError(T("rclone sa spýtal na niečo, čo tu nie je podporované."))
                    answer = self.OAUTH_AUTO.get(option.get("Name")) if isinstance(option.get("Name"), str) else None
                    if shared_key and option.get("Name") == self.SHARED_KEY_QUESTION:
                        answer = "true"
                    if answer is None:
                        question = self.question_of(option)
                        answer = ask(question) if ask is not None else question["default"]
                        if answer is None:
                            raise Cancelled(T("Zrušené."))
                        if (not isinstance(answer, str) or len(answer) > 500 or has_control(answer)
                                or (question["exclusive"] and answer not in [o["value"] for o in question["options"]])):
                            raise CloudError(T("Neplatná hodnota: %s") % question["name"])
                        if question["secret"]:
                            hidden_answers.append(answer)
                    status, reply = request("config/update", {"name": name, "parameters": {}, "opt": {"nonInteractive": True, "continue": True,
                                                              "state": state, "result": answer}})
        except BaseException as problem:
            # rclone zapíše zdroj už pri prvom kroku; nezanechať polovičný (zdroj pred začiatkom neexistoval, to sme overili)
            with uninterrupted(), contextlib.suppress(CloudError):
                self.remove(name, quiet=True, timeout=self.CLEANUP_TIMEOUT)
            if isinstance(problem, CloudError) and not isinstance(problem, Cancelled):
                text = str(problem)
                message = (text if text and (self.PORT_BUSY.search(text) or text == T("Port 53682, ktorý rclone potrebuje na prihlásenie, už používa iný program (napríklad iné prihlásenie rclone). Zavrite ho a skúste to znova.") or not re.search(r"(?i)timed out|connection|EOF", text))
                           else T("Prihlásenie v prehliadači nebolo dokončené."))
                if shared_key and refused:
                    message += " " + T("Spoločný kľúč rclone už môže byť zrušený. Pridajte úložisko s vlastným kľúčom (vlastný client_id a client_secret, postup je v návode).")
                raise CloudError(message) from None
            raise
        self._created(name)

    def _created(self, name: str) -> None:
        if not self.exists(name):
            raise CloudError(T("Úložisko sa vytvorilo, ale nepodarilo sa ho nájsť v zozname."))

    def remove(self, name: str, quiet: bool = False, timeout: float = SHORT_TIMEOUT) -> None:
        if not valid_name(name):
            raise CloudError(T("Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov)."))
        done = self.run(["config", "delete", name], timeout=timeout)
        if done.rc != 0 and not quiet:
            raise CloudError(T("Úložisko sa nedá odstrániť: %s") % error_text(done.err_lines))
        if done.rc == 0:
            self.remember_storages([r for r in cached_storages(self.dir) if r["name"] != name])

    # -- práca v zdroji
    def list_dir(self, name: str, path: str = "", cancel=None) -> dict:
        spec = remote_spec(name, path)
        done = self.run(["lsjson", "--no-mimetype", "--", spec], timeout=SHORT_TIMEOUT, cap=LIST_CAP, cancel=cancel)
        if done.rc != 0:
            if not self.exists(name):   # odstránené inde: povedať to jasne (výpis úložísk ho zároveň vyradí z ponuky)
                raise CloudError(T("Úložisko „%s“ neexistuje.") % name)
            raise CloudError(error_text(done.err_lines, (self._password or "",)) or T("rclone zlyhal (kód %d).") % done.rc)
        entries, skipped, truncated = parse_lsjson(done.out.decode("utf-8", "replace"))
        return {"entries": entries, "skipped": skipped, "truncated": truncated}

    def stat(self, name: str, path: str, cancel=None) -> dict | None:
        """Položka {name, dir, size, mtime} alebo None, keď neexistuje. Hľadá sa vo výpise nadradeného priečinka: `lsjson --stat`
        na objektových úložiskách (S3) vráti „priečinok“ aj pre cestu, ktorá neexistuje, takže sa naň nedá spoliehať."""
        path = clean_path(path)
        if not path:
            return {"name": "", "dir": True, "size": -1, "mtime": ""}
        parent, _, leaf = path.rpartition("/")
        done = self.run(["lsjson", "--no-mimetype", "--", remote_spec(name, parent)], cap=LIST_CAP, cancel=cancel)
        if done.rc in (3, 4):
            return None
        if done.rc != 0:
            text = error_text(done.err_lines)
            if re.search(r"(?i)not found|doesn't exist|does not exist", text):
                return None
            raise CloudError(text or T("rclone zlyhal (kód %d).") % done.rc)
        entries, _skipped, _truncated = parse_lsjson(done.out.decode("utf-8", "replace"))
        for entry in entries:
            if entry["name"] == leaf:
                return entry
        if self.case_insensitive(name) is True:   # služba nerozlišuje veľkosť písmen: „A.TXT“ je ten istý súbor ako „a.txt“
            want = _fold(leaf)
            for entry in entries:
                if _fold(entry["name"]) == want:
                    return entry
        return None

    def mkdir(self, name: str, path: str) -> None:
        if not clean_path(path):
            raise CloudError(T("Koreň úložiska sa takto meniť nedá (treba cestu k súboru alebo priečinku)."))
        self.run_ok(["mkdir", "--", remote_spec(name, path)])

    def rename(self, name: str, path: str, new_name: str) -> None:
        """Premenovanie v tom istom priečinku (`moveto`). Existujúci cieľ sa NEprepíše (kontrola vopred)."""
        path = clean_path(path)
        if not path:
            raise CloudError(T("Koreň úložiska sa takto meniť nedá (treba cestu k súboru alebo priečinku)."))
        parent = path.rpartition("/")[0]
        target = join_path(parent, new_name)
        if target == path:
            return
        leaf = path.rpartition("/")[2]
        listing = self.list_dir(name, parent)
        want = _fold(new_name)
        # úložisko môže byť nerozlišujúce veľkosť písmen alebo normalizáciu Unicode (OneDrive, Dropbox, Google Drive): „Foo“ a „foo“ je
        # tam jeden objekt, takže presná zhoda nestačí. Zhoda s inou položkou ako zdrojom = odmietnuť.
        if any(_fold(entry["name"]) == want and entry["name"] != leaf for entry in listing["entries"]):
            raise CloudError(T("Cieľ „%s“ už existuje, nič sa neprepísalo.") % new_name)
        if _fold(leaf) == want:   # tá istá položka, mení sa len veľkosť písmen (alebo zápis znakov)
            if self.case_insensitive(name) is not False:
                raise CloudError(T("Zmena len veľkosti písmen sa v tomto úložisku nerobí (nerozlišuje ich, položka by sa mohla stratiť). Zvoľte iný názov."))
        elif listing["truncated"] and self.stat(name, target) is not None:   # výpis je neúplný: ešte presná kontrola
            raise CloudError(T("Cieľ „%s“ už existuje, nič sa neprepísalo.") % new_name)
        self.run_ok(["moveto", "--", remote_spec(name, path), remote_spec(name, target)])

    def delete(self, name: str, path: str, is_dir: bool) -> None:
        """Súbor: `deletefile`; priečinok: `purge` (aj s obsahom). Potvrdenie pýta volajúci. Koreň sa nikdy nemaže."""
        path = clean_path(path)
        if not path:
            raise CloudError(T("Koreň úložiska sa takto meniť nedá (treba cestu k súboru alebo priečinku)."))
        self.run_ok(["purge" if is_dir else "deletefile", "--", remote_spec(name, path)])

    def about(self, name: str, cancel=None) -> dict | None:
        """{total, used, free} (bajty, chýbajúce sú None) alebo None, keď ich služba nevie."""
        done = self.run(["about", "--json", "--", remote_spec(name, "")], cancel=cancel)
        if done.rc != 0:
            text = error_text(done.err_lines)
            if re.search(r"(?i)doesn't support|not support|unsupported", text):
                return None
            raise CloudError(text or T("rclone zlyhal (kód %d).") % done.rc)
        try:
            data = json.loads(done.out.decode("utf-8", "replace"))
        except ValueError:
            raise CloudError(T("rclone odpovedal neočakávane.")) from None
        if not isinstance(data, dict):
            raise CloudError(T("rclone odpovedal neočakávane."))

        def num(key):
            value = data.get(key)
            return value if isinstance(value, int) and not isinstance(value, bool) and value >= 0 else None
        return {"total": num("total"), "used": num("used"), "free": num("free")}

    def case_insensitive(self, name: str) -> bool | None:
        """Úložisko nerozlišuje veľkosť písmen (`backend features`: CaseInsensitive); None = nevedno zistiť."""
        done = self.run(["backend", "features", "--", remote_spec(name, "")])
        if done.rc != 0:
            return None
        try:
            data = json.loads(done.out.decode("utf-8", "replace"))
        except ValueError:
            return None
        value = data.get("CaseInsensitive") if isinstance(data, dict) else None
        return value if isinstance(value, bool) else None

    def hashes(self, name: str) -> list[str] | None:
        """Druhy kontrolných súčtov služby (`backend features`); None = nevedno zistiť."""
        done = self.run(["backend", "features", "--", remote_spec(name, "")])
        if done.rc != 0:
            return None
        try:
            data = json.loads(done.out.decode("utf-8", "replace"))
        except ValueError:
            return None
        value = data.get("Hashes") if isinstance(data, dict) else None
        if not isinstance(value, list):
            return None
        return [h for h in value if isinstance(h, str) and re.fullmatch(r"[A-Za-z0-9_.-]{1,30}", h)]

    # -- kopírovanie a overenie
    def copy(self, direction: str, local: str, name: str, path: str = "", overwrite: bool = False, verify: bool = True,
             on_progress=None, cancel: threading.Event | None = None) -> dict:
        """Skopíruje JEDNU položku (súbor alebo priečinok) `local` do priečinka `path` zdroja (up), alebo položku `path`
        zo zdroja do miestneho priečinka `local` (down). Neprepisuje (`--ignore-existing`), kým nie je `overwrite`.
        Vráti {bytes, files, verify: {state, detail}}; Cancelled pri zrušení."""
        if direction not in ("up", "down"):
            raise CloudError(T("Neplatná hodnota: %s") % "direction")
        self.require(name)
        base_flags = ["--use-json-log", "--stats", "1s", "--stats-log-level", "NOTICE"]
        if not overwrite:
            base_flags.append("--ignore-existing")
        if direction == "up":
            src_local = local_arg(local)
            if is_link(src_local):
                raise CloudError(T("Symbolický odkaz sa neprenáša: %s") % clean_text(os.path.basename(src_local), 80))
            if not os.path.lexists(src_local):
                raise CloudError(T("Zdroj „%s“ neexistuje na tomto počítači.") % clean_text(os.path.basename(src_local), 80))
            is_dir = os.path.isdir(src_local)
            item = os.path.basename(src_local)
            if "\\" in item:   # na POSIX je „\\“ platný znak názvu; cloud by z neho urobil iný objekt/priečinok, preto sa neprenáša
                raise CloudError(T("Názov „%s“ obsahuje „\\“, takýto súbor sa do cloudu nenahrá (cloud by ho čítal ako priečinok). Premenujte ho.")
                                 % clean_text(item, 80))
            dst_path = join_path(clean_path(path), item)
            src_arg, dst_arg = src_local, remote_spec(name, dst_path)
            src_parent, dst_parent = os.path.dirname(src_local), remote_spec(name, clean_path(path))
        else:
            src_path = clean_path(path)
            if not src_path:
                raise CloudError(T("Koreň úložiska sa takto meniť nedá (treba cestu k súboru alebo priečinku)."))
            dest_dir = local_arg(local)
            if not os.path.isdir(dest_dir):
                raise CloudError(T("Cieľový priečinok na tomto počítači neexistuje."))
            found = self.stat(name, src_path)
            if found is None:
                raise CloudError(T("Neplatná cesta v cloude."))
            is_dir = found["dir"]
            item = src_path.rpartition("/")[2]
            if bad_entry_name(item):
                raise CloudError(T("Neplatná cesta v cloude."))
            src_arg, dst_arg = remote_spec(name, src_path), local_child(dest_dir, item)   # po zložení overené: leží priamo v dest_dir
            if is_link(dst_arg) or os.path.realpath(os.path.dirname(dst_arg)) != os.path.realpath(dest_dir):
                raise CloudError(T("Cieľ „%s“ už existuje, nič sa neprepísalo.") % clean_text(item, 80))   # odkaz by smeroval mimo priečinka
            src_parent, dst_parent = remote_spec(name, src_path.rpartition("/")[0]), dest_dir
        state = {"last": None, "errors": [], "files": 0}

        def on_line(text: str) -> None:
            stats = parse_stats_line(text)
            if stats is not None:
                state["last"] = stats
                if on_progress is not None:
                    on_progress(stats)
                return
            message = log_message(text)
            if message and message[0] in ("error", "critical"):
                state["errors"].append(message[1])
        command = "copy" if is_dir else "copyto"
        done = self.run([command, *base_flags, "--", src_arg, dst_arg], timeout=24 * 3600.0, on_line=on_line, cancel=cancel)
        if done.rc != 0:
            raise CloudError(clean_text(" | ".join(dict.fromkeys(state["errors"][-3:])), 400) or error_text(done.err_lines)
                             or T("rclone zlyhal (kód %d).") % done.rc)
        if direction == "down" and is_dir:   # aj bez overenia: rclone nesmie zapísať nič mimo cieľa ani pod nebezpečným menom
            odd = audit_tree(dst_arg)
            if odd:
                raise CloudError(T("Po stiahnutí sú v priečinku položky, ktoré treba skontrolovať (odkaz mimo cieľa alebo nebezpečný názov): %s")
                                 % ", ".join(odd[:5]))
        last = state["last"] or {}
        result = {"bytes": last.get("bytes", 0), "files": last.get("files", 0), "verify": None}
        if verify:
            result["verify"] = self.verify(name, src_parent, dst_parent, src_arg, dst_arg, item, is_dir, cancel)
        return result

    def count_items(self, spec: str, cancel=None) -> tuple[int, int] | None:
        """(počet súborov, bajty) pod `spec` (`rclone size --json`); None = nevedno zistiť."""
        try:
            done = self.run(["size", "--json", "--", spec], timeout=3600.0, cancel=cancel)
        except Cancelled:
            raise
        except CloudError:
            return None
        if done.rc != 0:
            return None
        try:
            data = json.loads(done.out.decode("utf-8", "replace"))
        except ValueError:
            return None
        count, size = (data.get("count"), data.get("bytes")) if isinstance(data, dict) else (None, None)
        if all(isinstance(v, int) and not isinstance(v, bool) and v >= 0 for v in (count, size)):
            return count, size
        return None

    def remote_type(self, name: str) -> str | None:
        for entry in self.remotes():
            if entry["name"] == name:
                return entry["type"]
        return None

    def verify(self, name: str, src_parent: str, dst_parent: str, src_full: str, dst_full: str, item: str, is_dir: bool,
               cancel=None) -> dict:
        """Porovnanie po kopírovaní: `rclone check --one-way`. Výsledok:
        {"state": "verified" | "size_only" | "nothing" | "mismatch" | "error", "detail": text}.
        „verified“ len keď má služba kontrolné súčty, všetky súbory sú v zhode a ich počet je presne počet skopírovaných.
        Služby, ktorých súčet je len metadátum zapísané klientom (S3 pri viaczložkovom nahrávaní a pod.), sa porovnávajú
        sťahovaním dát späť (`--download`) do DOWNLOAD_VERIFY_LIMIT; väčšie dostanú poctivo „len veľkosť“."""
        hashes = self.hashes(name)
        expected = 1
        total_bytes: int | None = None
        counted = self.count_items(src_full, cancel)
        if is_dir:
            if counted is None:
                return {"state": "error", "detail": T("Overenie sa nepodarilo: %s") % T("nevedno zistiť počet súborov")}
            expected = counted[0]
            if expected == 0:
                return {"state": "nothing", "detail": T("V priečinku nie je žiadny súbor, nie je čo overovať.")}
        if counted is not None:
            total_bytes = counted[1]
        download = False
        if hashes is None:
            return {"state": "size_only", "detail": T("Kontrolné súčty služby sa nepodarilo zistiť: overená je len veľkosť.")}
        if not hashes:
            return {"state": "size_only", "detail": T("Služba nemá kontrolné súčty: overená je len veľkosť.")}
        if self.remote_type(name) in CLIENT_HASH_TYPES:
            if total_bytes is None or total_bytes > DOWNLOAD_VERIFY_LIMIT:
                return {"state": "size_only", "detail": T("Kontrolný súčet tejto služby zapisuje program, ktorý nahráva; pri takto veľkých dátach sa porovnáva len veľkosť.")}
            download = True
        list_file = None
        tail = ["check", "--one-way", "--stats", "0", "--use-json-log", "--combined", "-"]
        if download:
            tail.append("--download")
        try:
            if not is_dir:
                if bad_entry_name(item):
                    return {"state": "error", "detail": T("Overenie sa nepodarilo: %s") % T("Neplatná cesta v cloude.")}
                private_dir(self.dir)
                handle, list_file = tempfile.mkstemp(prefix="check-", suffix=".txt", dir=self.dir)
                with os.fdopen(handle, "wb") as out:
                    out.write(item.encode("utf-8", "surrogateescape") + b"\n")
                tail += ["--files-from-raw", list_file]
                tail += ["--", src_parent, dst_parent]
            else:
                tail += ["--", src_full, dst_full]
            notices: list[str] = []

            def on_line(text: str) -> None:
                message = log_message(text)
                if message and NO_HASH_NOTICE.search(message[1]):
                    notices.append(message[1])
            done = self.run(tail, timeout=24 * 3600.0, on_line=on_line, cancel=cancel, cap=8 << 20)
        except Cancelled:
            raise
        except CloudError as problem:
            return {"state": "error", "detail": T("Overenie sa nepodarilo: %s") % str(problem)}
        finally:
            if list_file:
                with contextlib.suppress(OSError):
                    os.remove(list_file)
        counts = parse_combined(done.out.decode("utf-8", "replace"))
        if done.rc == 0 and not counts["missing"] and not counts["differ"] and not counts["errors"]:
            if notices and not download:
                return {"state": "size_only", "detail": T("Služba nemá kontrolné súčty: overená je len veľkosť.")}
            if counts["equal"] != expected:
                return {"state": "error", "detail": T("Overenie sa nepodarilo: %s") % T("počet porovnaných súborov nesedí s počtom skopírovaných")}
            if download:
                return {"state": "verified", "detail": T("Súbory sa po skopírovaní zhodujú (dáta sa stiahli späť a porovnali).")}
            return {"state": "verified", "detail": T("Súbory sa po skopírovaní zhodujú (kontrolné súčty).")}
        if counts["missing"] or counts["differ"]:
            return {"state": "mismatch", "detail": T("Súbory sa po skopírovaní nezhodujú: %s")
                    % ("%d" % (counts["missing"] + counts["differ"]))}
        return {"state": "error", "detail": T("Overenie sa nepodarilo: %s") % (error_text(done.err_lines) or str(done.rc))}
