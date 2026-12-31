"""PDF nástroje bez Qt: spojenie rozsahov strán, rozdelenie, výber strán, otočenie, zámok a odomknutie heslom, zmenšenie
(Ghostscript). Spoločné pre okno Qt (rsync_commander.py) a pre `rscc pdf` (rscc.py); na macOS to isté robí PDFTools.swift.
Čistý Python bez Qt.

Zásady (bezpečnosť), nemeniť bez testov (linux/pdf_selftest.py, qt_selftest.py):
- originál sa nikdy neprepíše: výsledok vzniká vedľa neho s príponou v mene a pri obsadenom mene dostane číslo (place_free);
- heslo nikdy nejde na príkazový riadok: pypdf ho berie v procese, qpdf zo súboru s právami 0600 v súkromnom (0700) priečinku
  systémového /tmp; nový riadok a NUL v hesle sa odmietnu;
- Ghostscript dostane len súbor, ktorý je naozaj PDF (`%PDF-` na začiatku; PostScript by vykonal), beží s -dSAFER,
  v súkromnom pracovnom priečinku, s krátkymi menami a bez premenných GS_*; staré verzie sa odmietnu;
- výsledné súbory dostanú práva originálu; rozdelenie a zmenšenie kontrolujú voľné miesto.

Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_pdf.T = …), rovnako quoted a human_size.
"""
from __future__ import annotations

import contextlib
import errno
import glob
import ntpath
import os
import re
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
from typing import Callable

import rsc_paths
import rsc_toolupdates

T: Callable[[str], str] = lambda text: text  # noqa: E731
quoted: Callable[[str], str] = lambda text: f"„{text}“"  # noqa: E731

# Angličtina pre rscc (okno Qt má vlastný slovník EN v rsync_commander.py, ten istý obsah); pdf_selftest hlási text bez prekladu.
EN_TEXTS = {
    "Knižnica pypdf je príliš stará (treba 5.0 alebo novšiu). Aktualizujte ju príkazom pip install -U pypdf alebo nainštalujte qpdf.": "The pypdf library is too old (5.0 or newer is required). Update it with pip install -U pypdf or install qpdf.",
    "Na zamykanie a odomykanie PDF treba knižnicu cryptography (pre pypdf) alebo program qpdf (balík qpdf).": "Locking and unlocking PDFs needs the cryptography library (for pypdf) or the qpdf program (the qpdf package).",
    "Súbor sa nepodarilo uložiť do „%s“.": "The file could not be saved to “%s”.",
    "Zadajte strany, napríklad 1-3,7.": "Enter the pages, for example 1-3,7.",
    "„%s“ je zamknuté heslom. Najprv ho odomknite (PDF → Odomknúť…).": "“%s” is locked with a password. Unlock it first (PDF → Unlock…).",
    "„%s“ sa nedá otvoriť ako PDF.": "“%s” cannot be opened as a PDF.",
    "Heslo nesmie obsahovať nový riadok.": "The password must not contain a line break.",
    "Heslo nesmie začínať pomlčkou: táto verzia qpdf to nevie. Zvoľte iné heslo alebo aktualizujte qpdf (treba 11.7).": "The password must not start with a hyphen: this qpdf version cannot handle it. Choose another password or update qpdf (11.7 needed).",
    "Na úpravy PDF treba knižnicu pypdf alebo program qpdf (balík qpdf).": "Editing PDFs needs the pypdf library or the qpdf program (the qpdf package).",
    "Uhol môže byť 90, 180 alebo 270 °.": "The angle can be 90, 180 or 270 °.",
    "otočené": "rotated",
    "Heslo nesmie byť prázdne.": "The password must not be empty.",
    "zamknuté": "locked",
    "odomknuté": "unlocked",
    "Použil sa systémový Ghostscript %s. Odporúčame novší (10.03.1 alebo vyšší) – je bezpečnejší.": "The system Ghostscript %s was used. A newer one (10.03.1 or later) is recommended – it is safer.",
    "Neznáma kvalita zmenšenia.": "Unknown reduction quality.",
    "PDF sa nepodarilo zapísať do „%s“.": "The PDF could not be written to “%s”.",
    "Na disku nie je dosť voľného miesta na rozdelenie „%s“ (treba aspoň %s, voľné je %s).": "Not enough free space on the disk to split “%s” (at least %s needed, %s free).",
    "Priečinok sa nepodarilo vytvoriť.": "The folder could not be created.",
    "Ghostscript %s je príliš starý (treba %s alebo novší). Aktualizujte ho.": "Ghostscript %s is too old (%s or newer is required). Please update it.",
    "Súbor nie je PDF.": "The file is not a PDF.",
    "Ghostscript %s je pod odporúčanou najnižšou verziou %s. Aktualizujte ho.": "Ghostscript %s is below the recommended minimum version %s. Please update it.",
    "Na zmenšenie PDF treba Ghostscript. Nainštalujete ho príkazom:\n\n%s": "Reducing a PDF needs Ghostscript. Install it with this command:\n\n%s",
    "„%s“ nie je číslo strany ani rozsah (napríklad 1-3,7).": "“%s” is not a page number or a range (for example 1-3,7).",
    "Strana %d v dokumente nie je – dokument má strán: %d.": "Page %d is not in the document – the document has %d pages.",
    "Rozsah „%s“ je opačne – píšte od menšej strany k väčšej.": "The range “%s” is reversed – write it from the smaller page to the larger.",
    "„%s“ má %d strán. Rozdelením vznikne toľko súborov.": "“%s” has %d pages. Splitting creates that many files.",
    "Rozdelenie môže zabrať až ~%s, voľných je %s.": "Splitting may take up to ~%s, %s free.",
    "„%s“ nemá žiadne strany.": "“%s” has no pages.",
    "strany": "pages",
    "„%s“ je už zamknuté heslom.": "“%s” is already locked with a password.",
    "„%s“ nie je zamknuté heslom.": "“%s” is not locked with a password.",
    "„%s“: heslo nesedí.": "“%s”: the password is wrong.",
    "Na disku nie je dosť voľného miesta na zmenšenie „%s“ (treba aspoň %s, voľné je %s).": "Not enough free space on the disk to shrink “%s” (at least %s needed, %s free).",
    "„%s“ sa nezmenšilo (%d → %d bajtov), PDF je už optimalizované. Skúste menšiu kvalitu.": "“%s” did not get smaller (%d → %d bytes), the PDF is already optimized. Try a lower quality.",
    "Trvalo to viac ako 10 minút.": "It took more than 10 minutes.",
    "„%s“ sa nepodarilo zmenšiť (Ghostscript).": "“%s” could not be reduced (Ghostscript).",
    "zmenšené": "reduced",
    "Zrušené.": "Cancelled.",
    "Na disku došlo voľné miesto, úprava sa zastavila a čiastočný súbor sa zmazal.": "The disk ran out of free space, the edit was stopped and the partial file was deleted.",
}

ON_WINDOWS = sys.platform == "win32"
NO_WINDOW: dict = {"creationflags": 0x08000000} if ON_WINDOWS else {}


def human_size(size: int) -> str:
    """Veľkosť ako „1,5 MB“ (SI); okno Qt si nastaví vlastné formátovanie podľa jazyka (rsc_pdf.human_size = …)."""
    value, unit = float(size), "B"
    for unit in ("B", "kB", "MB", "GB", "TB"):
        if value < 1000 or unit == "TB":
            break
        value /= 1000
    return f"{int(value)} B" if unit == "B" else f"{value:.1f} {unit}"


def is_batch_file(path: str | None) -> bool:
    """Windows: dávkový súbor (.cmd, .bat)? Koncové bodky a medzery sa zahodia (code.cmd. sa spustí ako code.cmd)."""
    return bool(path) and ntpath.basename(path).rstrip(". ").lower().endswith((".cmd", ".bat"))


def which_safe(name: str, path: str | None = None, batch: bool = False) -> str | None:
    """Ako shutil.which, ale na Windowse len v položkách PATH s plnou cestou (bez aktuálneho priečinka a relatívnych
    položiek: podhodený program v otvorenom priečinku sa nespustí) a bez dávkových súborov. Inde je to shutil.which.
    (Rovnaké správanie ako which_safe v rsync_commander.py.)"""
    if path is None and not batch and (custom := rsc_paths.custom_for_name(name)):
        return custom   # vlastná cesta z Pomocných nástrojov (len keď prešla kontrolou), inak hľadanie ako doteraz
    if not ON_WINDOWS:
        return shutil.which(name, path=path)
    if not name or (not batch and is_batch_file(name)):
        return None

    def full(entry: str) -> bool:
        return bool(entry) and os.path.isabs(entry) and bool(os.path.splitdrive(entry)[0])
    known = (".exe", ".com", ".cmd", ".bat") if batch else (".exe", ".com")
    suffixes = ("",) if name.lower().endswith((".exe", ".com", ".cmd", ".bat")) else known
    if os.path.dirname(name) or os.path.isabs(name):
        if not full(name):
            return None
        for candidate in ([name] if os.path.splitext(name)[1] else []) + [name + suffix for suffix in suffixes if suffix]:
            if os.path.isfile(candidate) and (batch or not is_batch_file(candidate)):
                return os.path.abspath(candidate)
        return None
    for entry in (os.environ.get("PATH", "") if path is None else path).split(os.pathsep):
        entry = os.path.expandvars(entry.strip().strip('"'))
        if not full(entry):
            continue
        for suffix in suffixes:
            candidate = os.path.join(entry, name + suffix)
            if os.path.isfile(candidate) and (batch or not is_batch_file(candidate)):
                return os.path.abspath(candidate)
    return None


# ---------------------------------------------------------------- voľné meno, pracovné priečinky
def free_path(folder: str, base: str, ext: str) -> str:
    """„meno.ext“, inak „meno 2.ext“, „meno 3.ext“… ako na macOS."""
    candidate, n = os.path.join(folder, f"{base}.{ext}"), 2
    while os.path.lexists(candidate):
        candidate, n = os.path.join(folder, f"{base} {n}.{ext}"), n + 1
    return candidate


class PdfCancelled(RuntimeError):
    """Používateľ úlohu zrušil (rscc ui, Ctrl+C); čiastočné súbory sa už zmazali."""


def remove_tree(path: str) -> None:
    """Zmaže priečinok aj vtedy, keď počas mazania príde ďalší signál (druhé Ctrl+C, SIGTERM po prvom): mazanie sa
    dokončí a až potom sa prerušenie zopakuje. Odkaz sa nenasleduje (shutil.rmtree ho odmietne)."""
    interrupted = None
    for _ in range(50):
        try:
            shutil.rmtree(path, ignore_errors=True)
            break
        except KeyboardInterrupt as stop:
            interrupted = stop
    if interrupted is not None:
        raise interrupted


def _newest_mtime(path: str, info) -> float:
    """Najnovší čas zmeny priečinka a jeho priamych položiek (bez nasledovania odkazov): bežiaca úloha tam stále zapisuje."""
    newest = info.st_mtime
    try:
        with os.scandir(path) as scan:
            for entry in scan:
                with contextlib.suppress(OSError):
                    newest = max(newest, entry.stat(follow_symlinks=False).st_mtime)
    except OSError:
        pass
    return newest


def sweep_stale_secrets(max_age: float = 86400.0, now: float | None = None, folder: str | None = None) -> list[str]:
    """Zvyšky `rsc-pw-*` v systémovom dočasnom priečinku (súbor s heslom pre qpdf, keď appku zabil signál či pád) staršie ako
    `max_age` (deň, ako clean_stale_scripts v okne). Len skutočné priečinky vlastnené týmto používateľom, odkazy sa nenasledujú:
    POSIX cez deskriptory (O_NOFOLLOW), vnútri len obyčajné súbory; čokoľvek iné sa nechá. Vráti zmazané cesty."""
    folder = folder or tempfile.gettempdir()
    now = time.time() if now is None else now
    removed: list[str] = []
    try:
        names = [n for n in os.listdir(folder) if n.startswith("rsc-pw-")]
    except OSError:
        return removed
    if not names:
        return removed
    fd_ok = (not ON_WINDOWS) and os.unlink in os.supports_dir_fd and os.rmdir in os.supports_dir_fd and os.open in os.supports_dir_fd \
        and hasattr(os, "O_DIRECTORY") and hasattr(os, "O_NOFOLLOW")
    if not fd_ok:
        for name in names:
            path = os.path.join(folder, name)
            try:
                info = os.lstat(path)
                if not stat.S_ISDIR(info.st_mode) or now - _newest_mtime(path, info) < max_age:
                    continue
                with os.scandir(path) as scan:
                    items = list(scan)
                if not all(e.is_file(follow_symlinks=False) for e in items):
                    continue
                files = [e.name for e in items]
                for n in files:
                    os.unlink(os.path.join(path, n))
                os.rmdir(path)
                removed.append(path)
            except OSError:
                continue
        return removed
    try:
        pfd = os.open(folder, os.O_RDONLY | os.O_DIRECTORY | getattr(os, "O_CLOEXEC", 0))
    except OSError:
        return removed
    try:
        for name in names:
            try:
                dfd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | getattr(os, "O_CLOEXEC", 0), dir_fd=pfd)
            except OSError:
                continue
            try:
                info = os.fstat(dfd)
                if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid():
                    continue
                entries, newest = [], info.st_mtime
                with os.scandir(dfd) as scan:
                    for entry in scan:
                        if not entry.is_file(follow_symlinks=False):
                            entries = None
                            break
                        entries.append(entry.name)
                        newest = max(newest, entry.stat(follow_symlinks=False).st_mtime)
                if entries is None or now - newest < max_age:
                    continue
                for n in entries:
                    os.unlink(n, dir_fd=dfd)
            except OSError:
                continue
            finally:
                os.close(dfd)
            try:
                os.rmdir(name, dir_fd=pfd)
                removed.append(os.path.join(folder, name))
            except OSError:
                continue
    finally:
        os.close(pfd)
    return removed


def sweep_stale_work(folder: str) -> None:
    """Pracovné priečinky .rsc-pack-* a .rsc-rotate-* staršie ako deň: zvyšky rýchlych akcií, ktoré prerušilo
    ukončenie appky. Len priečinky (nie odkazy) vlastnené týmto používateľom; priečinok, do ktorého sa ešte zapisuje
    (najnovšia zmena priečinka alebo jeho položiek je čerstvá), sa nechá."""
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
        if stat.S_ISDIR(info.st_mode) and info.st_mtime < limit and (ON_WINDOWS or info.st_uid == os.getuid()) \
                and _newest_mtime(entry.path, info) < limit:
            remove_tree(entry.path)


def place_free(source: str, folder: str, base: str, ext: str) -> str:
    """Presunie hotový súbor na voľné meno tak, aby nič neprepísal (ani cez podstrčený odkaz s rovnakým menom):
    na Windowse rename prepisovať nevie, inde sa robí pevný odkaz a zdroj sa zmaže. Disk bez pevných odkazov
    (FAT, exFAT, niektoré sieťové) si meno zaistí vytvorením s O_EXCL a až na to presunie súbor."""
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
            # Disk bez pevných odkazov: meno sa najprv zaistí vytvorením (O_EXCL), potom sa naň súbor presunie.
            # Podstrčený odkaz alebo súbor, čo medzitým vznikol, tak ostane nedotknutý.
            try:
                os.close(os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600))
            except FileExistsError:
                continue
            try:
                os.replace(source, target)
            except OSError:
                with contextlib.suppress(OSError):
                    os.remove(target)
                raise
            return target
    raise RuntimeError(T("Súbor sa nepodarilo uložiť do „%s“.") % folder)



# ---------------------------------------------------------------- pypdf, verzie

PYPDF_MINIMUM = (5, 0)


def _version_tuple(text: str) -> tuple[int, ...]:
    """„10.03.1“ → (10, 3, 1); text za číslami („6.0.0rc1“) sa zahodí."""
    numbers = []
    for part in str(text).strip().split("."):
        match = re.match(r"\d+", part)
        if not match:
            break
        numbers.append(int(match.group()))
        if match.end() != len(part):
            break
    return tuple(numbers)


def pypdf_too_old() -> bool:
    """pypdf je nainštalované, ale staršie než PYPDF_MINIMUM (staré verzie mali chyby pri poškodených súboroch)."""
    try:
        import pypdf
    except ImportError:
        return False
    return _version_tuple(getattr(pypdf, "__version__", "0")) < PYPDF_MINIMUM


def pdf_library():
    """pypdf (pribalené na Windowse, kde pdfunite ani qpdf nie je); None, ak chýba alebo je príliš staré."""
    try:
        import pypdf
    except ImportError:
        return None
    if pypdf_too_old():
        return None
    return pypdf

# ---------------------------------------------------------------- PDF: strany, otočenie, heslo, zmenšenie
# Rovnaké správanie ako PDFTools.swift na macOS. Originál sa nikdy neprepíše: výsledok vzniká vedľa neho s príponou
# v mene („zmluva (strany 1-3).pdf“) a pri obsadenom mene dostane číslo. Prednosť má pypdf (v procese), inak qpdf.
# Heslo nikdy nejde na príkazový riadok (bolo by vidno v ps): pypdf ho berie v procese, qpdf zo súboru s právami 0600.
PDF_QUALITY = {"small": "/screen", "medium": "/ebook", "print": "/printer"}


def pdf_parse_pages(text: str, count: int) -> list[int]:
    """„1-3,7“ → indexy od nuly v zadanom poradí (opakovanie sa vynechá). Prísne: žiadne nuly, strany za koncom
    dokumentu, opačné rozsahy ani nečíselné texty."""
    if not text.strip():
        raise RuntimeError(T("Zadajte strany, napríklad 1-3,7."))

    def number(part: str, token: str) -> int:
        digits = part.strip()
        if not digits or len(digits) > 9 or not all(c in "0123456789" for c in digits):
            raise RuntimeError(T("„%s“ nie je číslo strany ani rozsah (napríklad 1-3,7).") % token)
        n = int(digits)
        if n < 1 or n > count:
            raise RuntimeError(T("Strana %d v dokumente nie je – dokument má strán: %d.") % (n, count))
        return n
    result: list[int] = []
    seen: set[int] = set()
    for raw in text.strip().split(","):
        token = raw.strip()
        ends = token.split("-")
        if len(ends) > 2:
            raise RuntimeError(T("„%s“ nie je číslo strany ani rozsah (napríklad 1-3,7).") % token)
        first = number(ends[0], token)
        last = number(ends[1], token) if len(ends) == 2 else first
        if first > last:
            raise RuntimeError(T("Rozsah „%s“ je opačne – píšte od menšej strany k väčšej.") % token)
        for n in range(first, last + 1):
            if n not in seen:
                seen.add(n)
                result.append(n - 1)
    return result


def pdf_pages_label(text: str) -> str:
    """Strany do mena súboru: „1-3,7“ (bez medzier)."""
    return "".join(text.split())


def ghostscript_tool() -> str | None:
    """gs (Linux), gswin64c/gswin32c (Windows, aj z Program Files\\gs). RSC_GS ho prebije (testy)."""
    forced = os.environ.get("RSC_GS")
    if forced is not None:
        return forced if os.path.isfile(forced) and os.access(forced, os.X_OK) else None
    if not ON_WINDOWS:
        return which_safe("gs")
    found = which_safe("gswin64c") or which_safe("gswin32c")
    if found:
        return found
    for variable in ("ProgramFiles", "ProgramFiles(x86)"):
        root = os.path.join(os.environ.get(variable, ""), "gs")
        for version in sorted(glob.glob(os.path.join(root, "gs*")), reverse=True) if os.environ.get(variable) else []:
            for name in ("gswin64c.exe", "gswin32c.exe"):
                candidate = os.path.join(version, "bin", name)
                if os.path.isfile(candidate):
                    return candidate
    return None


def pdf_tool_available() -> bool:
    return bool(pdf_library() or which_safe("qpdf"))


def pdf_tools_problem() -> str:
    """Prázdny text, keď sa dá s PDF pracovať; inak vysvetlenie, čo chýba (pre rscc; okno Qt ponúka doinštalovanie)."""
    if pdf_tool_available():
        return ""
    if pypdf_too_old():
        return T("Knižnica pypdf je príliš stará (treba 5.0 alebo novšiu). Aktualizujte ju príkazom pip install -U pypdf alebo nainštalujte qpdf.")
    return T("Na úpravy PDF treba knižnicu pypdf alebo program qpdf (balík qpdf).")


def _pdf_error_text(path: str, locked: bool = False) -> str:
    name = os.path.basename(path)
    return T("„%s“ je zamknuté heslom. Najprv ho odomknite (PDF → Odomknúť…).") % name if locked else T("„%s“ sa nedá otvoriť ako PDF.") % name


def _pdf_check_password(password: str) -> None:
    """Nový riadok alebo NUL v hesle by sa v súbore s argumentmi pre qpdf zmenil na ďalšie argumenty; odmietne sa vždy (rovnako ako na macOS)."""
    if any(c in password for c in "\n\r\0"):
        raise RuntimeError(T("Heslo nesmie obsahovať nový riadok."))


_QPDF_VERSIONS: dict[tuple, tuple[int, ...]] = {}


def qpdf_version() -> tuple[int, ...]:
    """Verzia qpdf (z `qpdf --version`), raz za beh pre daný program (cesta, čas zmeny, veľkosť); () keď sa nedá zistiť.
    Neúspešné zisťovanie sa nezapamätá: nabudúce sa skúsi znova."""
    qpdf = which_safe("qpdf")
    if not qpdf:
        return ()
    try:
        info = os.stat(qpdf)
        key = (qpdf, info.st_mtime_ns, info.st_size)
    except OSError:
        return ()
    if key not in _QPDF_VERSIONS:
        try:
            out = subprocess.run([qpdf, "--version"], capture_output=True, text=True, errors="replace", stdin=subprocess.DEVNULL,
                                 timeout=30, **NO_WINDOW).stdout
        except (OSError, subprocess.SubprocessError):
            return ()
        found = re.search(r"version\s+(\d+(?:\.\d+)*)", out)
        if not found:
            return ()
        _QPDF_VERSIONS[key] = _version_tuple(found.group(1))
    return _QPDF_VERSIONS[key]


def _qpdf_lock_arguments(password: str) -> list[str]:
    """Riadky súboru s argumentmi pre qpdf --encrypt (AES-256). Od qpdf 11.7 s pomenovanými voľbami (heslo môže začínať
    „-“ aj medzerou); staršie berú heslá ako pozície, tam sa heslo začínajúce „-“ odmietne."""
    if qpdf_version() >= (11, 7):
        return ["--encrypt", "--user-password=" + password, "--owner-password=" + password, "--bits=256", "--"]
    if password.startswith("-"):
        raise RuntimeError(T("Heslo nesmie začínať pomlčkou: táto verzia qpdf to nevie. Zvoľte iné heslo alebo aktualizujte qpdf (treba 11.7)."))
    return ["--encrypt", password, password, "256", "--"]


def _qpdf_run(arguments: list[str], password: str = "") -> subprocess.CompletedProcess:
    """qpdf; heslo ide cez súbor s právami 0600 v súkromnom priečinku v systémovom dočasnom priečinku (nie vedľa PDF: tam môže
    byť synchronizovaný alebo sieťový disk); po behu sa zmaže aj s priečinkom. Kód 3 (varovania) je v poriadku."""
    qpdf = which_safe("qpdf")
    if not qpdf:
        raise RuntimeError(T("Na úpravy PDF treba knižnicu pypdf alebo program qpdf (balík qpdf)."))
    secret_dir = None
    command = [qpdf]
    try:
        if password:
            _pdf_check_password(password)
            sweep_stale_secrets()   # zvyšky po zabitom procese (signál, pád)
            secret_dir = tempfile.mkdtemp(prefix="rsc-pw-")   # mkdtemp: práva 0700
            secret = os.path.join(secret_dir, "password")
            handle = os.open(secret, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(handle, "w", encoding="utf-8", newline="\n") as stream:
                stream.write(password + "\n")
            command.append("--password-file=" + secret)
        command += arguments
        return subprocess.run(command, capture_output=True, text=True, errors="replace", stdin=subprocess.DEVNULL, **NO_WINDOW)
    finally:
        if secret_dir:
            remove_tree(secret_dir)


def _qpdf_check(result: subprocess.CompletedProcess, path: str) -> None:
    if result.returncode not in (0, 3):
        message = (result.stderr or result.stdout).strip()
        if "invalid password" in message:
            raise RuntimeError(_pdf_error_text(path, locked=True))
        raise RuntimeError(T("„%s“ sa nedá otvoriť ako PDF.") % os.path.basename(path) + "\n\n" + message[-400:])


def _pypdf_reader(path: str, password: str | None = None):
    """pypdf čítač; zamknutý bez hesla (alebo so zlým) sa odmietne."""
    pypdf = pdf_library()
    try:
        reader = pypdf.PdfReader(path)
        if reader.is_encrypted and not reader.decrypt(password or ""):
            raise RuntimeError(_pdf_error_text(path, locked=True) if password is None else T("„%s“: heslo nesedí.") % os.path.basename(path))
        len(reader.pages)
    except RuntimeError:
        raise
    except Exception as error:  # noqa: BLE001 – poškodený alebo nepodporovaný súbor, chýbajúca knižnica na AES
        if type(error).__name__ == "DependencyError":
            raise
        raise RuntimeError(_pdf_error_text(path)) from error
    return reader


def pdf_page_count(path: str) -> int:
    """Počet strán; zamknuté PDF sa odmietne s radou."""
    if pdf_library():
        try:
            return len(_pypdf_reader(path).pages)
        except Exception as error:  # noqa: BLE001
            if type(error).__name__ != "DependencyError":
                raise
    result = _qpdf_run(["--show-npages", path])
    _qpdf_check(result, path)
    try:
        return int(result.stdout.strip())
    except ValueError as error:
        raise RuntimeError(_pdf_error_text(path)) from error


def pdf_info(path: str) -> dict:
    """Základné údaje o PDF bez zápisu: {"size": bajty, "encrypted": zamknuté heslom, "pages": počet strán alebo None, keď je
    zamknuté}. Súbor, čo nie je PDF, dá RuntimeError."""
    try:
        size = os.path.getsize(path)
    except OSError as error:
        raise RuntimeError(_pdf_error_text(path)) from error
    encrypted = _pdf_is_encrypted(path)
    return {"size": size, "encrypted": encrypted, "pages": None if encrypted else pdf_page_count(path)}


def _pdf_write(writer, target: str) -> None:
    with open(target, "wb") as stream:
        writer.write(stream)


def _pdf_pages_into(path: str, target: str, indexes: list[int], rotate: dict[int, int] | None = None, reader=None) -> None:
    """Zapíše vybrané strany (v poradí `indexes`) do `target`; `rotate` je index → stupne v smere hodín.
    `reader` je už otvorený pypdf čítač (rozdelenie ho otvorí raz pre všetky strany)."""
    if pdf_library():
        try:
            if reader is None:
                reader = _pypdf_reader(path)
            writer = pdf_library().PdfWriter()
            for index in indexes:
                writer.add_page(reader.pages[index])
            for position, index in enumerate(indexes):
                if rotate and index in rotate:
                    writer.pages[position].rotate(rotate[index])
            _pdf_write(writer, target)
            return
        except Exception as error:  # noqa: BLE001
            if type(error).__name__ != "DependencyError":
                with contextlib.suppress(OSError):
                    os.remove(target)
                if isinstance(error, RuntimeError):
                    raise
                if getattr(error, "errno", None) == errno.ENOSPC or looks_disk_full(error):
                    raise RuntimeError(T("Na disku došlo voľné miesto, úprava sa zastavila a čiastočný súbor sa zmazal.")) from error
                raise RuntimeError(T("PDF sa nepodarilo zapísať do „%s“.") % os.path.dirname(target) + f" {error}"[:200]) from error
    if rotate:
        # qpdf otáča strany vo výsledku: najprv sa vyberú, potom sa otočia podľa ich nového poradia.
        middle = target + ".tmp"
        try:
            _pdf_pages_into_qpdf(path, middle, indexes)
            arguments = [middle]
            for degrees in sorted(set(rotate.values())):
                chosen = [str(position + 1) for position, index in enumerate(indexes) if rotate.get(index) == degrees]
                arguments.append(f"--rotate=+{degrees}:" + ",".join(chosen))
            _qpdf_check(_qpdf_run(arguments + [target]), path)
        finally:
            with contextlib.suppress(OSError):
                os.remove(middle)
        return
    _pdf_pages_into_qpdf(path, target, indexes)


def _pdf_pages_into_qpdf(path: str, target: str, indexes: list[int]) -> None:
    _qpdf_check(_qpdf_run([path, "--pages", ".", ",".join(str(i + 1) for i in indexes), "--", target]), path)
    if not os.path.exists(target):
        raise RuntimeError(T("PDF sa nepodarilo zapísať do „%s“.") % os.path.dirname(target))


def _pdf_match_mode(original: str, result: str, directory: bool = False) -> None:
    """Výsledok dostane práva originálu (len čítanie a zápis, bez x), aby z privátneho súboru nevznikla otvorenejšia kópia;
    priečinok so stranami k tomu dostane x tam, kde je r, a majiteľ vždy rwx. Na Windowse sa nerobí."""
    if ON_WINDOWS:
        return
    try:
        mode = os.stat(original).st_mode & 0o666
        if directory:
            mode = ((mode | ((mode & 0o444) >> 2)) | 0o700) & 0o777   # majiteľ vždy rwx: inak by sa do priečinka nedalo zapisovať
        os.chmod(result, mode)
    except OSError:
        pass


PDF_SPLIT_CONFIRM_PAGES = 200


def pdf_split_space_state(size: int, count: int, free: int) -> str:
    """„refuse“: voľného miesta je menej než dvojnásobok originálu (pevná poistka); „warn“: v najhoršom prípade (počet strán ×
    veľkosť originálu, lebo spoločné zdroje sa kopírujú do každej strany) by miesta nebolo, ale zvyčajne stačí; inak „ok“."""
    if free < 2 * size:
        return "refuse"
    return "warn" if count * size > free else "ok"


# Údaj shutil.disk_usage na macOS (APFS) nepočíta „vyčistiteľné“ miesto, ktoré systém uvoľní na požiadanie: pri zdanlivo plnom
# disku by sa úprava zbytočne odmietla alebo zabila. Tam sa údaj nepovažuje za dôkaz (žiadna kontrola ani poistka) a rozhodne
# až chyba samotného nástroja. Testy si príznak prepínajú.
DISK_FIGURE_RELIABLE = sys.platform != "darwin"


def looks_disk_full(text: str) -> bool:
    """Text chyby nástroja (alebo strerror) hovorí o plnom disku: „No space left on device“."""
    low = str(text).lower()
    return "no space left" in low or os.strerror(errno.ENOSPC).lower() in low


def free_space(folder: str) -> int | None:
    """Voľné miesto v bajtoch, alebo None, keď nie je spoľahlivo známe: chyba, alebo pripojenie, ktoré hlási celkovú veľkosť 0
    (niektoré sieťové a virtuálne disky) – tam sa kontrola preskočí; na macOS vždy None (pozri DISK_FIGURE_RELIABLE).
    Celkom > 0 a voľné 0 je naozaj plný disk (0)."""
    if not DISK_FIGURE_RELIABLE:
        return None
    try:
        usage = shutil.disk_usage(folder)
    except OSError:
        return None
    return usage.free if usage.total > 0 else None


def pdf_split_space_check(path: str, count: int, folder: str) -> None:
    try:
        size = os.path.getsize(path)
    except OSError:
        return
    free = free_space(folder)
    if free is None:
        return
    if pdf_split_space_state(size, count, free) == "refuse":
        raise RuntimeError(T("Na disku nie je dosť voľného miesta na rozdelenie „%s“ (treba aspoň %s, voľné je %s).")
                           % (os.path.basename(path), human_size(2 * size), human_size(free)))


def pdf_split_warnings(paths: list[str]) -> list[str]:
    """Riadky pre potvrdenie rozdelenia: veľa strán, alebo v najhoršom prípade nedostatok miesta (rozdelenie sa tým nezakáže).
    Súbor, ktorý sa nedá prečítať, sa preskočí – chybu ohlási až samo rozdelenie."""
    lines = []
    for path in paths:
        try:
            count = pdf_page_count(path)
            size, free = os.path.getsize(path), free_space(os.path.dirname(path) or ".")
        except Exception:  # noqa: BLE001
            continue
        name = os.path.basename(path)
        if count > PDF_SPLIT_CONFIRM_PAGES:
            lines.append(T("„%s“ má %d strán. Rozdelením vznikne toľko súborov.") % (name, count))
        if free is not None and pdf_split_space_state(size, count, free) == "warn":
            lines.append(T("Rozdelenie môže zabrať až ~%s, voľných je %s.") % (human_size(count * size), human_size(free)))
    return lines


def _pdf_work(folder: str) -> str:
    sweep_stale_work(folder)
    return tempfile.mkdtemp(prefix=".rsc-pack-", dir=folder)


def _pdf_names(path: str) -> tuple[str, str]:
    return os.path.dirname(path), os.path.splitext(os.path.basename(path))[0]


def pdf_split(paths: list[str], cancel: threading.Event | None = None) -> list[str]:
    """Každá strana do súboru „zmluva 01.pdf“ v novom priečinku „zmluva – strany“ (pri obsadenom mene „… 2“).
    `cancel`: po jeho nastavení sa skončí pred ďalšou stranou, polovičný priečinok sa zmaže a vznikne PdfCancelled."""
    made = []
    for path in paths:
        count = pdf_page_count(path)
        if count < 1:
            raise RuntimeError(T("„%s“ nemá žiadne strany.") % os.path.basename(path))
        folder, name = _pdf_names(path)
        pdf_split_space_check(path, count, folder)
        target = ""
        for n in range(1, 1001):
            candidate = os.path.join(folder, name + " – " + T("strany") + ("" if n == 1 else f" {n}"))
            try:
                os.mkdir(candidate, 0o700)   # nikdy nepoužije existujúci priečinok (ani podstrčený odkaz); práva sa upravia na konci
            except FileExistsError:
                continue
            except OSError as error:
                raise RuntimeError(T("Priečinok sa nepodarilo vytvoriť.") + "\n\n" + str(error)) from error
            target = candidate
            break
        if not target:
            raise RuntimeError(T("Priečinok sa nepodarilo vytvoriť."))
        work = ""
        width = max(2, len(str(count)))
        try:
            work = _pdf_work(folder)   # v `try`: keď zlyhá, prázdny priečinok so stranami nezostane
            reader = None
            if pdf_library():
                try:
                    reader = _pypdf_reader(path)   # raz pre všetky strany (nie znova pri každej)
                except Exception as error:  # noqa: BLE001
                    if type(error).__name__ != "DependencyError":
                        raise
            for index in range(count):
                if cancel is not None and cancel.is_set():
                    raise PdfCancelled(T("Zrušené."))
                built = os.path.join(work, "page.pdf")
                _pdf_pages_into(path, built, [index], reader=reader)
                _pdf_match_mode(path, built)
                place_free(built, target, f"{name} {index + 1:0{width}d}", "pdf")
            _pdf_match_mode(path, target, directory=True)
        except BaseException:
            remove_tree(target)   # polovičný priečinok sa nenechá
            raise
        finally:
            if work:
                remove_tree(work)
        made.append(target)
    return made


def _pdf_single(path: str, suffix: str, build) -> str:
    folder, name = _pdf_names(path)
    work = _pdf_work(folder)
    try:
        built = os.path.join(work, "result.pdf")
        build(built)
        _pdf_match_mode(path, built)
        return place_free(built, folder, f"{name} ({suffix})", "pdf")
    finally:
        remove_tree(work)


def pdf_extract(paths: list[str], pages: str) -> list[str]:
    """Vybrané strany do nového PDF „zmluva (strany 1-3).pdf“. Rozsahy sa overia pre všetky súbory skôr, než sa čokoľvek zapíše."""
    jobs = []
    for path in paths:
        try:
            jobs.append((path, pdf_parse_pages(pages, pdf_page_count(path))))
        except RuntimeError as error:
            raise RuntimeError(f"{quoted(os.path.basename(path))}: {error}") from error
    label = pdf_pages_label(pages)
    return [_pdf_single(path, T("strany") + " " + label, lambda built, p=path, i=indexes: _pdf_pages_into(p, built, i)) for path, indexes in jobs]


def pdf_rotate(paths: list[str], degrees: int, pages: str = "") -> list[str]:
    """Otočí všetky strany (text prázdny) alebo vybrané o 90, 180 alebo 270 ° v smere hodín → „zmluva (otočené).pdf“."""
    if degrees not in (90, 180, 270):
        raise RuntimeError(T("Uhol môže byť 90, 180 alebo 270 °."))
    jobs = []
    for path in paths:
        count = pdf_page_count(path)
        if not pages.strip():
            chosen = list(range(count))
        else:
            try:
                chosen = pdf_parse_pages(pages, count)
            except RuntimeError as error:
                raise RuntimeError(f"{quoted(os.path.basename(path))}: {error}") from error
        jobs.append((path, count, chosen))
    return [_pdf_single(path, T("otočené"), lambda built, p=path, c=count, ch=chosen: _pdf_pages_into(p, built, list(range(c)), {i: degrees for i in ch}))
            for path, count, chosen in jobs]


def _pdf_is_encrypted(path: str) -> bool:
    if pdf_library():
        try:
            return bool(pdf_library().PdfReader(path).is_encrypted)
        except Exception as error:  # noqa: BLE001
            raise RuntimeError(_pdf_error_text(path)) from error
    result = _qpdf_run(["--is-encrypted", path])
    if result.returncode == 0:
        return True
    # Iný kód: nezamknuté, alebo chyba (verzie qpdf ich rozlišujú rôzne) – rozhodne až skutočné otvorenie.
    opened = _qpdf_run(["--show-npages", path])
    if opened.returncode in (0, 3):
        return False
    if "invalid password" in opened.stderr + opened.stdout:
        return True
    raise RuntimeError(_pdf_error_text(path))


def _pdf_crypto_missing() -> RuntimeError:
    return RuntimeError(T("Na zamykanie a odomykanie PDF treba knižnicu cryptography (pre pypdf) alebo program qpdf (balík qpdf)."))


def pdf_lock(paths: list[str], password: str) -> list[str]:
    """Nastaví heslo na otvorenie (AES-256) → „zmluva (zamknuté).pdf“."""
    if not password:
        raise RuntimeError(T("Heslo nesmie byť prázdne."))
    _pdf_check_password(password)
    for path in paths:
        if _pdf_is_encrypted(path):
            raise RuntimeError(T("„%s“ je už zamknuté heslom.") % os.path.basename(path))

    def build(path: str, built: str) -> None:
        if pdf_library():
            try:
                writer = pdf_library().PdfWriter(clone_from=pdf_library().PdfReader(path))
                writer.encrypt(user_password=password, owner_password=password, algorithm="AES-256")
                _pdf_write(writer, built)
                return
            except Exception as error:  # noqa: BLE001
                with contextlib.suppress(OSError):
                    os.remove(built)
                if isinstance(error, RuntimeError):
                    raise
                if type(error).__name__ != "DependencyError":
                    raise RuntimeError(_pdf_error_text(path)) from None
        if not which_safe("qpdf"):
            raise _pdf_crypto_missing()
        # Heslo ide v súbore s argumentmi (@súbor) s právami 0600; v ňom je len heslo, cesty idú ako obyčajné argumenty.
        lines = _qpdf_lock_arguments(password)   # pred súborom: odmietnuté heslo nenechá nič za sebou
        sweep_stale_secrets()
        secret_dir = tempfile.mkdtemp(prefix="rsc-pw-")   # súkromný (0700) priečinok v systémovom /tmp, nie vedľa PDF
        try:
            arguments = os.path.join(secret_dir, "args.txt")
            handle = os.open(arguments, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(handle, "w", encoding="utf-8", newline="\n") as stream:
                stream.write("\n".join(lines) + "\n")
            result = subprocess.run([which_safe("qpdf"), "@" + arguments, path, built], capture_output=True, text=True, errors="replace",
                                    stdin=subprocess.DEVNULL, **NO_WINDOW)
        finally:
            remove_tree(secret_dir)
        _qpdf_check(result, path)
    return [_pdf_single(path, T("zamknuté"), lambda built, p=path: build(p, built)) for path in paths]


def pdf_unlock(paths: list[str], password: str) -> list[str]:
    """Odomknutie známym heslom → „zmluva (odomknuté).pdf“ bez hesla."""
    _pdf_check_password(password)
    for path in paths:
        if not _pdf_is_encrypted(path):
            raise RuntimeError(T("„%s“ nie je zamknuté heslom.") % os.path.basename(path))

    def build(path: str, built: str) -> None:
        if pdf_library():
            try:
                reader = _pypdf_reader(path, password)
                writer = pdf_library().PdfWriter(clone_from=reader)
                _pdf_write(writer, built)
                return
            except Exception as error:  # noqa: BLE001
                with contextlib.suppress(OSError):
                    os.remove(built)
                # Staršie pypdf (napr. 4.0.2 v Ubuntu 24.04) neotvorí PDF zamknuté cez qpdf heslom s diakritikou a tvrdí, že
                # heslo nesedí – preto rozhodne qpdf, ak je.
                if isinstance(error, RuntimeError):
                    if str(error) != T("„%s“: heslo nesedí.") % os.path.basename(path) or not which_safe("qpdf"):
                        raise
                elif type(error).__name__ != "DependencyError":
                    raise RuntimeError(_pdf_error_text(path)) from None   # text chyby knižnice sa nikdy neprenáša (môže niesť heslo)
        if not which_safe("qpdf"):
            raise _pdf_crypto_missing()
        result = _qpdf_run(["--decrypt", path, built], password)
        if result.returncode not in (0, 3) and "invalid password" in (result.stderr + result.stdout):
            raise RuntimeError(T("„%s“: heslo nesedí.") % os.path.basename(path))
        _qpdf_check(result, path)
    return [_pdf_single(path, T("odomknuté"), lambda built, p=path: build(p, built)) for path in paths]


GS_MINIMUM = (10, 3, 1)
GS_DISTRO_MINIMUM = (9, 55)
GS_DISTRO_PATHS = ("/usr/bin/gs",)   # balík distribúcie na Linuxe: opravy sa tam spätne portujú, preto stačí staršie číslo


def is_distro_ghostscript(tool: str, linux: bool | None = None) -> bool:
    if linux is None:
        linux = sys.platform.startswith("linux")
    return linux and tool in GS_DISTRO_PATHS


def ghostscript_builtin_minimum(tool: str, linux: bool | None = None) -> tuple[int, ...]:
    """Zabudované minimum (dolná hranica): Linux: gs z balíka distribúcie (/usr/bin/gs) od 9.55 (LTS distribúcie opravy preberajú);
    inde (Homebrew, MacPorts, Windows, /usr/local, domovský priečinok) od 10.03.1."""
    return GS_DISTRO_MINIMUM if is_distro_ghostscript(tool, linux) else GS_MINIMUM


def ghostscript_minimum(tool: str, linux: bool | None = None) -> tuple[int, ...]:
    """Minimum, pod ktorým sa nepracuje: zabudované; podpísaný manifest vydania ho môže len zvýšiť, a len s block=true (inak je to
    len upozornenie v Pomocných nástrojoch). Pri gs z distribúcie sa zoznam z manifestu nepoužije (opravy sa tam spätne portujú)."""
    builtin = ghostscript_builtin_minimum(tool, linux)
    if is_distro_ghostscript(tool, linux):
        return builtin
    return rsc_toolupdates.blocking_minimum("ghostscript", builtin)


_GS_VERSIONS: dict[tuple, tuple[int, ...]] = {}


def _gs_environment() -> dict[str, str]:
    """Prostredie pre gs bez všetkých GS_* (GS_OPTIONS, GS_LIB, GS_DEVICE, GS_FONTPATH… by zmenili jeho správanie)."""
    return {key: value for key, value in os.environ.items() if not key.upper().startswith("GS_")}


def ghostscript_version(tool: str) -> tuple[int, ...]:
    """Verzia z `gs --version`, raz za beh pre daný program; () keď sa nedá zistiť."""
    try:
        info = os.stat(tool)
        key = (tool, info.st_mtime_ns, info.st_size)
    except OSError:
        return ()
    if key not in _GS_VERSIONS:
        try:
            out = subprocess.run([tool, "--version"], capture_output=True, text=True, errors="replace", stdin=subprocess.DEVNULL,
                                 timeout=60, env=_gs_environment(), **NO_WINDOW).stdout
        except (OSError, subprocess.SubprocessError):
            return ()   # neúspech sa nezapamätá: nabudúce sa skúsi znova
        if not out.strip():
            return ()
        _GS_VERSIONS[key] = _version_tuple(out.strip().splitlines()[0])
    return _GS_VERSIONS[key]


def ghostscript_check_version(tool: str) -> None:
    """Staré Ghostscripty majú známe diery v -dSAFER (spustenie príkazov z PDF); pod minimom sa nepracuje."""
    version = ghostscript_version(tool)
    minimum = ghostscript_minimum(tool)
    if version < minimum:
        needed = "10.03.1" if minimum == GS_MINIMUM else ("9.55" if minimum == GS_DISTRO_MINIMUM else ".".join(str(n) for n in minimum))
        raise RuntimeError(T("Ghostscript %s je príliš starý (treba %s alebo novší). Aktualizujte ho.")
                           % (".".join(str(n) for n in version) if version else "?", needed))


def ghostscript_note(tool: str) -> str:
    """Info po zmenšení, keď gs prešiel len pravidlom distribúcie (nižšie ako GS_MINIMUM); inak prázdny text."""
    version = ghostscript_version(tool)
    if version and version < GS_MINIMUM and version >= ghostscript_minimum(tool):
        return T("Použil sa systémový Ghostscript %s. Odporúčame novší (10.03.1 alebo vyšší) – je bezpečnejší.") % ".".join(str(n) for n in version)
    if version and tool not in GS_DISTRO_PATHS:
        # Podpísaný manifest vydania zvýšil minimum, ale bez zákazu (block): upozornenie raz za beh appky.
        entry = rsc_toolupdates.session_warning("ghostscript", version, GS_MINIMUM)
        if entry is not None:
            reason = rsc_toolupdates.reason_text(entry, "sk" if T("Súbor nie je PDF.") == "Súbor nie je PDF." else "en")
            return (T("Ghostscript %s je pod odporúčanou najnižšou verziou %s. Aktualizujte ho.")
                    % (".".join(str(n) for n in version), ".".join(str(n) for n in entry.version)) + (" " + reason if reason else ""))
    return ""


def pdf_check_header(path: str) -> None:
    """Do Ghostscriptu ide len súbor, ktorý je naozaj PDF: `%PDF-` hneď na začiatku. Súbor začínajúci `%!` je PostScript
    (alebo polyglot PostScript + PDF), ktorý by gs vykonal ako program."""
    try:
        with open(path, "rb") as stream:
            head = stream.read(1024)
    except OSError as error:
        raise RuntimeError(T("„%s“ sa nedá otvoriť ako PDF.") % os.path.basename(path)) from error
    if head.startswith(b"%!") or not head.startswith(b"%PDF-"):
        raise RuntimeError(quoted(os.path.basename(path)) + ": " + T("Súbor nie je PDF."))


def _windows_tool(name: str) -> str:
    """Nástroj v System32; priečinok Windows z GetSystemWindowsDirectoryW, nie z premennej prostredia (tú môže niekto prepísať)."""
    import ctypes
    buffer = ctypes.create_unicode_buffer(520)
    length = ctypes.windll.kernel32.GetSystemWindowsDirectoryW(buffer, 520)
    if not 0 < length < 520 or not buffer.value:
        raise OSError("the Windows directory was not found")
    return os.path.join(buffer.value, "System32", name)


def _kill_group(process: subprocess.Popen) -> None:
    """Zabije nástroj aj jeho podprocesy (POSIX: skupina, ktorú založil _run_tool). Tichý, ak už skončil a bol zobraný."""
    try:
        if process.returncode is not None:
            return
        if ON_WINDOWS:
            # Aj podprocesy (soffice.exe je len spúšťač pre soffice.bin); samotný kill() by ich nechal bežať.
            with contextlib.suppress(OSError, subprocess.SubprocessError):
                subprocess.run([_windows_tool("taskkill.exe"), "/F", "/T", "/PID", str(process.pid)], capture_output=True, timeout=15, **NO_WINDOW)
            process.kill()
        else:
            os.killpg(process.pid, signal.SIGKILL)
    except OSError:
        pass


def _run_tool(command: list[str], timeout: float, cancel: threading.Event | None = None, **options) -> subprocess.CompletedProcess:
    """Ako subprocess.run so zachytením výstupu, ale nástroj má vlastnú skupinu procesov: pri vypršaní času, zrušení
    (`cancel`) aj pri prerušení (Ctrl+C, SIGTERM v rscc) sa zabije celá skupina, nielen vedúci proces."""
    group = {} if ON_WINDOWS else {"start_new_session": True}
    process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                               errors="replace", **group, **NO_WINDOW, **options)
    box: dict = {}
    finished = threading.Event()   # nie Thread.join: v Pythone do 3.12 po prerušení označí bežiace vlákno za skončené

    def talk() -> None:
        try:
            box["output"] = process.communicate()
        finally:
            finished.set()
    reader = threading.Thread(target=talk, daemon=True)
    reader.start()
    end = time.monotonic() + timeout
    try:
        while not finished.wait(0.1):
            if cancel is not None and cancel.is_set():
                raise PdfCancelled(T("Zrušené."))
            if time.monotonic() > end:
                raise subprocess.TimeoutExpired(command, timeout)
    except BaseException:
        _kill_group(process)
        finished.wait(10)
        raise
    output, errors = box.get("output", ("", ""))
    return subprocess.CompletedProcess(command, process.returncode, output, errors)


def pdf_compress(paths: list[str], quality: str, cancel: threading.Event | None = None) -> list[str]:
    """Zmenší PDF cez Ghostscript → „zmluva (zmenšené).pdf“. Keď výsledok nie je menší, nevznikne nič a ohlási sa to.
    gs beží v súkromnom pracovnom priečinku a s krátkymi menami (source.pdf → result.pdf): meno s „%“ sa nevezme za
    formát výstupu a na Windowse nezáleží na kódovej stránke."""
    tool = ghostscript_tool()
    if not tool:
        raise RuntimeError(T("Na zmenšenie PDF treba Ghostscript. Nainštalujete ho príkazom:\n\n%s")
                           % ("winget install ArtifexSoftware.GhostScript" if ON_WINDOWS else "sudo apt install ghostscript"))
    if quality not in PDF_QUALITY:
        raise RuntimeError(T("Neznáma kvalita zmenšenia."))
    ghostscript_check_version(tool)
    made = []
    for path in paths:
        if cancel is not None and cancel.is_set():
            raise PdfCancelled(T("Zrušené."))
        name = os.path.basename(path)
        pdf_check_header(path)   # PostScript (aj polyglot) sa odmietne skôr, než ho čokoľvek otvorí
        pdf_page_count(path)   # zamknuté alebo pokazené PDF sa odmietne s jasnou správou
        folder, base = _pdf_names(path)
        try:
            original_size, free = os.path.getsize(path), free_space(folder)
        except OSError:
            original_size, free = 0, None
        if free is not None and free < 2 * original_size:
            raise RuntimeError(T("Na disku nie je dosť voľného miesta na zmenšenie „%s“ (treba aspoň %s, voľné je %s).")
                               % (name, human_size(2 * original_size), human_size(free)))
        work = _pdf_work(folder)
        try:
            source = os.path.join(work, "source.pdf")
            shutil.copyfile(path, source)   # obsah (odkazy sa nasledujú) do nového súboru v súkromnom priečinku
            pdf_check_header(source)
            built = os.path.join(work, "result.pdf")
            command = [tool, "-q", "-dNOPAUSE", "-dBATCH", "-dSAFER", "-sDEVICE=pdfwrite", "-dCompatibilityLevel=1.5",
                       "-dPDFSETTINGS=" + PDF_QUALITY[quality], "-dDetectDuplicateImages=true", "-sOutputFile=result.pdf", "-f", "source.pdf"]
            try:
                done = _run_tool(command, 600, cancel, cwd=work, env=_gs_environment())
            except subprocess.TimeoutExpired as error:
                raise RuntimeError(T("„%s“ sa nepodarilo zmenšiť (Ghostscript).") % name + "\n\n" + T("Trvalo to viac ako 10 minút.")) from error
            after = os.path.getsize(built) if os.path.isfile(built) else 0
            if done.returncode != 0 or after <= 0:
                detail = (done.stderr or done.stdout).strip()[:400]
                if looks_disk_full(detail):
                    raise RuntimeError(T("Na disku došlo voľné miesto, úprava sa zastavila a čiastočný súbor sa zmazal."))
                raise RuntimeError(T("„%s“ sa nepodarilo zmenšiť (Ghostscript).") % name + ("\n\n" + detail if detail else ""))
            before = os.path.getsize(source)
            if after >= before:
                raise RuntimeError(T("„%s“ sa nezmenšilo (%d → %d bajtov), PDF je už optimalizované. Skúste menšiu kvalitu.") % (name, before, after))
            _pdf_match_mode(path, built)
            made.append(place_free(built, folder, f"{base} ({T('zmenšené')})", "pdf"))
        finally:
            remove_tree(work)
    return made
