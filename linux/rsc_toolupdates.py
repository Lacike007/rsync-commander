"""Verzie pomocných nástrojov, ich minimá a aktualizácia správcom balíkov, ktorým boli nainštalované (Linux: apt, Windows: winget).

Bez Qt: dá sa testovať samostatne (linux/toolupdates_selftest.py). Nič sa tu neaktualizuje samo: modul len zistí verziu, správcu
balíkov a zloží presný príkaz; okno ho ukáže a spustí až po potvrdení. Tabuľka SPECS je rozšíriteľná (nový nástroj = jeden záznam).
"""
from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
import threading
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
    reject: str | None = None       # výstup zodpovedajúci výrazu nie je tento nástroj (napr. openrsync z macOS)


SPECS: dict[str, Spec] = {s.name: s for s in (
    Spec("rsync", ("--version",), r"(?m)^rsync\s+version\s+v?(\d+(?:\.\d+)+)", url="https://rsync.samba.org/download.html",
         reject=r"(?mi)^openrsync\b"),
    Spec("Ghostscript", ("--version",), r"^\s*(\d+(?:\.\d+)+)", minimum=(10, 3, 1),
         reason="staré verzie majú známe diery v -dSAFER (appka s nimi nepracuje)",
         url="https://ghostscript.com/releases/gsdnld.html", winget="ArtifexSoftware.GhostScript"),
    Spec("qpdf", ("--version",), r"qpdf version (\d+(?:\.\d+)+)", url="https://github.com/qpdf/qpdf/releases"),
    Spec("ffmpeg", ("-version",), r"ffmpeg version n?(\d+(?:\.\d+)+)", url="https://ffmpeg.org/download.html", winget="Gyan.FFmpeg"),
    Spec("7-Zip", ("i",), r"7-Zip[^\n]*?(\d+(?:\.\d+)+)", url="https://www.7-zip.org/download.html", winget="7zip.7zip"),
    Spec("MKVToolNix", ("--version",), r"\bv(\d+(?:\.\d+)+)", url="https://mkvtoolnix.download/downloads.html",
         winget="MoritzBunkus.MKVToolNix"),
    Spec("rclone", ("version",), r"(?m)^rclone\s+v?(\d+(?:\.\d+)+)", minimum=(1, 65),
         url="https://rclone.org/downloads/", winget="Rclone.Rclone"),
    Spec("tesseract", ("--version",), r"(?m)^tesseract\s+v?(\d+(?:\.\d+)+)", url="https://github.com/tesseract-ocr/tesseract"),
)}


def is_openrsync(output: str) -> bool:
    """openrsync (macOS, OpenBSD) sa predstavuje ako „openrsync: protocol version 29 / rsync version 2.6.9 compatible“.
    Nie je to rsync 2.6.9: rozpozná sa ako openrsync a za „príliš starý rsync“ sa nehlási."""
    return re.search(r"(?mi)^openrsync\b", output or "") is not None


def parse_version(output: str, pattern: str, reject: str | None = None) -> tuple[int, ...]:
    """Číslo verzie z výstupu nástroja; () keď sa nedá vyčítať (alebo je výraz chybný, alebo je to iný program: `reject`)."""
    try:
        if reject and re.search(reject, output):
            return ()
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
OUTPUT_CAP = 64 * 1024
_ENV_KEEP = (("PATH", "SystemRoot", "windir", "TEMP", "TMP", "PATHEXT", "COMSPEC") if ON_WINDOWS
             else ("PATH", "LANG", "LC_ALL", "TMPDIR"))


def safe_environment() -> dict[str, str]:
    """Najmenšie prostredie pre `--version`: bez GS_*, LD_PRELOAD, PYTHONPATH a pod.; HOME ukazuje na prázdny súkromný priečinok."""
    env = {k: v for k, v in os.environ.items() if k in _ENV_KEEP}
    if not ON_WINDOWS:
        env["HOME"] = "/nonexistent"
        env.setdefault("LC_ALL", "C")
    return env


def safe_cwd() -> str:
    """Pracovný priečinok pre cudzie programy: nikdy priečinok používateľa (podhodený súbor vedľa programu)."""
    if ON_WINDOWS:
        return os.environ.get("SystemRoot") or "C:\\Windows"
    return "/"


def run_bounded(command: list[str], timeout: float, cap: int = OUTPUT_CAP) -> str:
    """Spustí program bez shellu, s prázdnym vstupom a prostredím `safe_environment()`; výstup (stdout + stderr) sa
    načíta najviac do `cap` bajtov – pri väčšom aj po uplynutí `timeout` sa celá skupina procesov ukončí (SIGKILL).
    Vyhodí OSError, keď sa program nespustí."""
    kwargs: dict = dict(NO_WINDOW)
    if not ON_WINDOWS:
        kwargs["start_new_session"] = True
    process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               env=safe_environment(), cwd=safe_cwd(), **kwargs)
    chunks: list[bytes] = []
    size = 0
    overflow = threading.Event()

    def kill() -> None:
        try:
            if ON_WINDOWS:
                process.kill()
            else:
                os.killpg(process.pid, 9)
        except (OSError, ProcessLookupError):
            pass

    def pump() -> None:
        nonlocal size
        try:
            while True:
                data = process.stdout.read(4096) if process.stdout else b""
                if not data:
                    return
                if size < cap:
                    chunks.append(data[:cap - size])
                size += len(data)
                if size > cap:
                    overflow.set()
                    kill()
                    return
        except (OSError, ValueError):
            return

    reader = threading.Thread(target=pump, daemon=True)
    reader.start()
    reader.join(timeout)
    if reader.is_alive():
        kill()
        reader.join(2)
    kill()   # aj potomkovia, čo držia rúru, keď rodič už skončil
    try:
        process.wait(timeout=2)
    except subprocess.TimeoutExpired:
        pass
    try:
        if process.stdout:
            process.stdout.close()
    except OSError:
        pass
    return b"".join(chunks).decode("utf-8", "replace")


def _file_key(path: str) -> tuple | None:
    try:
        info = os.stat(path)
    except OSError:
        return None
    return (path, info.st_mtime_ns, info.st_size)


def installed_version(spec: Spec, path: str, timeout: float = 8.0, cache: dict | None = None) -> tuple[int, ...]:
    """Verzia nástroja na `path`: spustí ho bez shellu, s časovým limitom; chýbajúci, zaseknutý alebo nezmyselný nástroj = ().
    `cache`: slovník na zapamätanie aj neúspechu (pre jedno okno); bez neho sa pamätá len úspech v module."""
    key = _file_key(path)
    if key is None:
        return ()
    key = (*key, spec.name)
    store = cache if cache is not None else _CACHE
    if key in store:
        return store[key]
    try:
        output = run_bounded([path, *spec.args], timeout)
    except (OSError, subprocess.SubprocessError):
        version = ()
    else:
        version = parse_version(output[:4000], spec.pattern, spec.reject)
    if version or cache is not None:
        store[key] = version
    return version


def versions_for(items: list[tuple[Spec, str]], timeout: float = 8.0, cache: dict | None = None) -> list[tuple[int, ...]]:
    """Verzie viacerých nástrojov súbežne (najviac `timeout` na nástroj)."""
    if not items:
        return []
    with ThreadPoolExecutor(max_workers=min(8, len(items))) as pool:
        return list(pool.map(lambda item: installed_version(item[0], item[1], timeout, cache), items))


class Info:
    """Čo sa o nástroji zistilo na pozadí: verzia, balík apt (Linux), je z wingetu (Windows)."""
    __slots__ = ("version", "package", "winget_listed")

    def __init__(self, version: tuple[int, ...] = (), package: str | None = None, winget_listed: bool = False) -> None:
        self.version, self.package, self.winget_listed = version, package, winget_listed


class LookupCache:
    """Pamäť jedného okna Pomocných nástrojov: verzie, balíky apt a výsledky wingetu podľa cesta + čas zmeny, aj neúspechy,
    aby sa pomalý alebo zaseknutý nástroj pri každom obnovení nepýtal znova."""

    def __init__(self) -> None:
        self.versions: dict = {}
        self.packages: dict = {}
        self.winget: dict = {}
        self.lock = threading.Lock()

    def gather(self, items: list[tuple[Spec, str]], winget: str | None = None, timeout: float = 8.0,
               run=subprocess.run) -> list[Info]:
        """Pomalé zisťovanie (spúšťa programy): volať z vlákna na pozadí, nie z okna."""
        versions = versions_for(items, timeout, self.versions)

        def one(index: int) -> Info:
            spec, path = items[index]
            info = Info(versions[index])
            key = _file_key(path)
            if ON_WINDOWS:
                if spec.winget and winget:
                    wkey = (spec.winget, winget)
                    with self.lock:
                        known = wkey in self.winget
                    if not known:
                        value = winget_listed(spec.winget, winget, run)
                        with self.lock:
                            self.winget[wkey] = value
                    info.winget_listed = self.winget[wkey]
            elif key is not None:
                with self.lock:
                    known = key in self.packages
                if not known:
                    package = apt_package_of(path, run)
                    with self.lock:
                        self.packages[key] = package
                info.package = self.packages[key]
            return info

        if not items:
            return []
        with ThreadPoolExecutor(max_workers=min(8, len(items))) as pool:
            return list(pool.map(one, range(len(items))))


# --- správca balíkov -------------------------------------------------------------------------------------------------

def valid_package(name: str) -> bool:
    """Platný názov balíka apt; nie cesta (bez „/“) ani súbor `.deb` (to by `apt install` nainštaloval z disku)."""
    name = name or ""
    return "/" not in name and not name.lower().endswith(".deb") and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9+.-]*", name) is not None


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


def apt_update_command(package: str, pkexec: str = "pkexec") -> list[str] | None:
    """Príkaz, ktorý sa ukáže používateľovi: je to presne ten, ktorý sa spustí (pkexec apt-get …, bez odstraňovania balíkov)."""
    if not valid_package(package):
        return None
    return [pkexec, "apt-get", "install", "--only-upgrade", "--no-remove", "-y", package]


def apt_run_command(package: str, pkexec: str, apt_get: str = "/usr/bin/apt-get") -> list[str] | None:
    """Príkaz pre pkexec (grafické okno na heslo); plné cesty, nič z PATH. `--no-remove`: aktualizácia nič potichu neodstráni."""
    if not valid_package(package):
        return None
    return [pkexec, apt_get, "install", "--only-upgrade", "--no-remove", "-y", package]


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
