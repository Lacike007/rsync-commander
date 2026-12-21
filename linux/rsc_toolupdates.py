"""Verzie pomocných nástrojov, ich minimá a aktualizácia správcom balíkov, ktorým boli nainštalované (Linux: apt, Windows: winget).

Bez Qt: dá sa testovať samostatne (linux/toolupdates_selftest.py). Nič sa tu neaktualizuje samo: modul len zistí verziu, správcu
balíkov a zloží presný príkaz; okno ho ukáže a spustí až po potvrdení. Tabuľka SPECS je rozšíriteľná (nový nástroj = jeden záznam).
"""
from __future__ import annotations

import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

ON_WINDOWS = sys.platform == "win32"
NO_WINDOW: dict = {"creationflags": 0x08000000} if ON_WINDOWS else {}
APT_PREFIXES = ("/usr/", "/bin/", "/sbin/", "/lib/", "/opt/")


@dataclass(frozen=True)
class Spec:
    """Ako zistiť verziu nástroja a čím sa dá aktualizovať."""
    name: str                       # názov riadka v Pomocných nástrojoch
    args: tuple[str, ...]           # argumenty, ktorými nástroj vypíše verziu
    pattern: str                    # regulárny výraz s jednou skupinou: číslo verzie
    minimum: tuple[int, ...] | None = None
    reason: str | None = None       # prečo je minimum také (ukáže sa používateľovi; slovenský zdroj, v okne cez T())
    url: str = ""                   # stránka na stiahnutie pre ručne nainštalovaný nástroj (https)
    winget: str | None = None       # id balíka vo wingete


SPECS: dict[str, Spec] = {s.name: s for s in (
    Spec("rsync", ("--version",), r"(?m)^rsync\s+version\s+v?(\d+(?:\.\d+)+)", url="https://rsync.samba.org/download.html"),
    Spec("Ghostscript", ("--version",), r"^\s*(\d+(?:\.\d+)+)", minimum=(10, 3, 1),
         reason="staré verzie majú známe diery v -dSAFER (appka s nimi nepracuje)",
         url="https://ghostscript.com/releases/gsdnld.html", winget="ArtifexSoftware.GhostScript"),
    Spec("qpdf", ("--version",), r"qpdf version (\d+(?:\.\d+)+)", url="https://github.com/qpdf/qpdf/releases"),
    Spec("ffmpeg", ("-version",), r"ffmpeg version n?(\d+(?:\.\d+)+)", url="https://ffmpeg.org/download.html", winget="Gyan.FFmpeg"),
    Spec("7-Zip", ("i",), r"7-Zip[^\n]*?(\d+(?:\.\d+)+)", url="https://www.7-zip.org/download.html", winget="7zip.7zip"),
    Spec("MKVToolNix", ("--version",), r"\bv(\d+(?:\.\d+)+)", url="https://mkvtoolnix.download/downloads.html",
         winget="MoritzBunkus.MKVToolNix"),
    Spec("tesseract", ("--version",), r"(?m)^tesseract\s+v?(\d+(?:\.\d+)+)", url="https://github.com/tesseract-ocr/tesseract"),
)}


def parse_version(output: str, pattern: str) -> tuple[int, ...]:
    """Číslo verzie z výstupu nástroja; () keď sa nedá vyčítať (alebo je výraz chybný)."""
    try:
        match = re.search(pattern, output)
    except re.error:
        return ()
    if not match or not match.group(1):
        return ()
    return tuple(int(n) for n in re.findall(r"\d+", match.group(1)))


def format_version(version: tuple[int, ...]) -> str:
    return ".".join(str(n) for n in version)


def is_too_old(version: tuple[int, ...], minimum: tuple[int, ...] | None) -> bool:
    """Pod minimom? Neznáma verzia sa za starú nepovažuje (len ju nevieme ukázať)."""
    return bool(minimum) and bool(version) and version < minimum


_CACHE: dict[tuple, tuple[int, ...]] = {}


def installed_version(spec: Spec, path: str, timeout: float = 8.0) -> tuple[int, ...]:
    """Verzia nástroja na `path`: spustí ho bez shellu, s časovým limitom; chýbajúci, zaseknutý alebo nezmyselný nástroj = ()."""
    try:
        info = os.stat(path)
    except OSError:
        return ()
    key = (path, info.st_mtime_ns, info.st_size, spec.name)
    if key in _CACHE:
        return _CACHE[key]
    env = {k: v for k, v in os.environ.items() if not (spec.name == "Ghostscript" and k.upper().startswith("GS_"))}
    try:
        result = subprocess.run([path, *spec.args], capture_output=True, text=True, errors="replace", stdin=subprocess.DEVNULL,
                                timeout=timeout, env=env, **NO_WINDOW)
    except (OSError, subprocess.SubprocessError):
        return ()   # neúspech sa nezapamätá
    version = parse_version((result.stdout + "\n" + result.stderr)[:4000], spec.pattern)
    if version:
        _CACHE[key] = version
    return version


def versions_for(items: list[tuple[Spec, str]], timeout: float = 8.0) -> list[tuple[int, ...]]:
    """Verzie viacerých nástrojov súbežne (dialóg sa neotvára dlhšie ako najpomalší z nich, najviac `timeout`)."""
    if not items:
        return []
    with ThreadPoolExecutor(max_workers=min(8, len(items))) as pool:
        return list(pool.map(lambda item: installed_version(item[0], item[1], timeout), items))


# --- správca balíkov -------------------------------------------------------------------------------------------------

def valid_package(name: str) -> bool:
    return re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9+.-]*", name or "") is not None


def parse_dpkg_search(output: str) -> str | None:
    """Z výstupu `dpkg -S <cesta>` („ghostscript: /usr/bin/gs“, „libfoo:amd64: /usr/lib/…“) názov balíka; None = nepatrí žiadnemu."""
    for line in output.splitlines():
        match = re.match(r"^([A-Za-z0-9][A-Za-z0-9+.-]*)(?::[A-Za-z0-9]+)?(?:, [^:]+)*: /", line)
        if match and valid_package(match.group(1)):
            return match.group(1)
    return None


def apt_package_of(path: str, run=subprocess.run) -> str | None:
    """Linux: balík apt, ktorému patrí program (dpkg -S na ceste aj na skutočnej ceste); None = nie je z apt (ručne, snap, flatpak…)."""
    real = os.path.realpath(path)
    if not real.startswith(APT_PREFIXES) or "/snap/" in real or "/flatpak/" in real:
        return None
    for candidate in dict.fromkeys((path, real)):
        try:
            result = run(["dpkg", "-S", candidate], capture_output=True, text=True, errors="replace", timeout=15,
                         stdin=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            return None
        if result.returncode == 0:
            package = parse_dpkg_search(result.stdout)
            if package:
                return package
    return None


def apt_update_command(package: str) -> list[str] | None:
    """Presný príkaz, ktorý sa ukáže používateľovi (spustí sa cez pkexec, vidno ho ako sudo)."""
    if not valid_package(package):
        return None
    return ["sudo", "apt", "install", "--only-upgrade", package]


def apt_run_command(package: str, pkexec: str, apt_get: str = "/usr/bin/apt-get") -> list[str] | None:
    """Ten istý príkaz pre pkexec (grafické okno na heslo); plné cesty, nič z PATH."""
    if not valid_package(package):
        return None
    return [pkexec, apt_get, "install", "--only-upgrade", "-y", package]


def winget_listed(package_id: str, winget: str, run=subprocess.run) -> bool:
    """Windows: je balík nainštalovaný cez winget? (`winget list --id <id> -e`: kód 0 a id vo výpise)."""
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+-]*", package_id or ""):
        return False
    try:
        result = run([winget, "list", "--id", package_id, "-e", "--accept-source-agreements", "--disable-interactivity"],
                     capture_output=True, text=True, errors="replace", timeout=60, stdin=subprocess.DEVNULL, **NO_WINDOW)
    except (OSError, subprocess.SubprocessError):
        return False
    return result.returncode == 0 and package_id.lower() in result.stdout.lower()


def winget_update_command(package_id: str, winget: str) -> list[str] | None:
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+-]*", package_id or "") or not os.path.isabs(winget):
        return None
    return [winget, "upgrade", "--id", package_id, "-e", "--source", "winget",
            "--accept-package-agreements", "--accept-source-agreements"]


def command_text(command: list[str]) -> str:
    """Príkaz na zobrazenie: argumenty s medzerou alebo špeciálnymi znakmi v úvodzovkách."""
    return " ".join(part if re.fullmatch(r"[\w@%+=:,./\\-]+", part) else '"' + part.replace('"', '\\"') + '"' for part in command)


def https_only(url: str) -> bool:
    return url.startswith("https://")
