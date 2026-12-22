"""Verzie pomocných nástrojov, ich minimá a aktualizácia správcom balíkov, ktorým boli nainštalované (Linux: apt, Windows: winget).

Bez Qt: dá sa testovať samostatne (linux/toolupdates_selftest.py). Nič sa tu neaktualizuje samo: modul len zistí verziu, správcu
balíkov a zloží presný príkaz; okno ho ukáže a spustí až po potvrdení. Tabuľka SPECS je rozšíriteľná (nový nástroj = jeden záznam).
"""
from __future__ import annotations

import base64
import json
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


def format_version(version: tuple[int, ...], name: str = "") -> str:
    """`name`: 7-Zip píše druhé číslo na dve miesta (23.01, nie 23.1)."""
    return ".".join(f"{n:02}" if name == "7-Zip" and i == 1 else str(n) for i, n in enumerate(version))


def is_too_old(version: tuple[int, ...], minimum: tuple[int, ...] | None) -> bool:
    """Pod minimom? Neznáma verzia sa za starú nepovažuje (len ju nevieme ukázať)."""
    return bool(minimum) and bool(version) and version < minimum


_CACHE: dict[tuple, tuple[int, ...]] = {}
OUTPUT_CAP = 64 * 1024
_ENV_KEEP = (("PATH", "SystemRoot", "windir", "TEMP", "TMP", "PATHEXT", "COMSPEC") if ON_WINDOWS
             else ("PATH", "LANG", "LC_ALL", "TMPDIR"))


def safe_environment(extra_keep: tuple[str, ...] = (), override: dict[str, str] | None = None) -> dict[str, str]:
    """Najmenšie prostredie pre `--version`: bez GS_*, LD_PRELOAD, PYTHONPATH a pod.; HOME ukazuje na prázdny súkromný priečinok.
    `extra_keep`: ďalšie premenné, ktoré správca balíkov nutne potrebuje (winget: LOCALAPPDATA…); `override`: pevné hodnoty."""
    env = {k: v for k, v in os.environ.items() if k in _ENV_KEEP or k in extra_keep}
    if not ON_WINDOWS:
        env["HOME"] = "/nonexistent"
        env.setdefault("LC_ALL", "C")
    env.update(override or {})
    return env


def safe_cwd() -> str:
    """Pracovný priečinok pre cudzie programy: nikdy priečinok používateľa (podhodený súbor vedľa programu)."""
    if ON_WINDOWS:
        return os.environ.get("SystemRoot") or "C:\\Windows"
    return "/"


def run_bounded(command: list[str], timeout: float, cap: int = OUTPUT_CAP) -> str:
    """Ako `run_bounded_rc`, ale vráti len výstup."""
    return run_bounded_rc(command, timeout, cap)[1]


def run_bounded_rc(command: list[str], timeout: float, cap: int = OUTPUT_CAP, env: dict[str, str] | None = None) -> tuple[int | None, str]:
    """Spustí program bez shellu, s prázdnym vstupom a prostredím `safe_environment()` (alebo `env`); výstup (stdout + stderr) sa
    načíta najviac do `cap` bajtov – pri väčšom aj po uplynutí `timeout` sa celá skupina procesov ukončí (SIGKILL).
    Vráti (návratový kód alebo None pri limite času či výstupu, výstup). Vyhodí OSError, keď sa program nespustí."""
    kwargs: dict = dict(NO_WINDOW)
    if not ON_WINDOWS:
        kwargs["start_new_session"] = True
    process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               env=env if env is not None else safe_environment(), cwd=safe_cwd(), **kwargs)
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
    timed_out = reader.is_alive()
    if timed_out:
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
    code = None if timed_out or overflow.is_set() else process.returncode
    return code, b"".join(chunks).decode("utf-8", "replace")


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


# --- novšie verzie podľa správcu balíkov ------------------------------------------------------------------------------
# Pýta sa len ten správca, ktorým bol nástroj nainštalovaný (apt: apt-cache policy z lokálnych zoznamov, bez roota a bez
# `apt update`; winget: winget upgrade). Nič sa nesťahuje ani neinštaluje. Výsledok je „je novšia verzia X“, „aktuálne“ alebo
# „nedá sa zistiť“; ručne nainštalovaný nástroj je vždy „nedá sa zistiť“.

WEEK_SECONDS = 7 * 24 * 3600
LATEST_CAP = 256 * 1024          # winget vypíše pri chybe aj dlhé hlásenia; viac sa nečíta
SHOWN_VERSION = re.compile(r"[0-9][A-Za-z0-9.+~_-]{0,39}")
APT_VERSION = re.compile(r"[A-Za-z0-9][A-Za-z0-9.+~:_-]{0,79}")
WINGET_KEEP = ("LOCALAPPDATA", "APPDATA", "USERPROFILE", "ProgramData", "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432",
               "USERNAME", "COMPUTERNAME", "ALLUSERSPROFILE", "PROCESSOR_ARCHITECTURE")
WINGET_NO_UPGRADE = 0x8A15002B   # APPINSTALLER_CLI_ERROR_UPDATE_NOT_APPLICABLE: nainštalované a nie je novšie (z dokumentácie wingetu)


def weekly_due(last: object, now: float, interval: float = WEEK_SECONDS) -> bool:
    """Má sa raz týždenne kontrola spustiť? Čistá funkcia kvôli testom. Neznámy alebo nezmyselný čas poslednej kontroly
    (nič, text, záporné, NaN) = áno; posledná kontrola „v budúcnosti“ (hodiny sa vrátili späť) = áno, aby sa kontrola
    nikdy nezasekla na večnosť."""
    if isinstance(last, bool) or not isinstance(last, (int, float)) or last != last or last <= 0:
        return True
    if last > now + 3600:
        return True
    return now - last >= interval


@dataclass(frozen=True)
class Latest:
    """Výsledok kontroly jedného nástroja: kind = "newer" (version je dostupná novšia), "current" alebo "unknown"."""
    kind: str = "unknown"
    version: str = ""


UNKNOWN = Latest()


def clean_shown(version: object) -> str:
    """Verzia z cudzieho výstupu na zobrazenie: len bežné znaky a rozumná dĺžka, inak prázdny text."""
    return version if isinstance(version, str) and SHOWN_VERSION.fullmatch(version) else ""


def apt_upstream(version: str) -> str:
    """Verzia balíka apt bez epochy a debianovej revízie (`1:9.55.0~dfsg1-0ubuntu5.10` → `9.55.0~dfsg1`) na zobrazenie."""
    version = re.sub(r"^\d+:", "", version)
    if "-" in version:
        version = version.rsplit("-", 1)[0]
    return clean_shown(version)


def parse_apt_policy(text: str) -> tuple[str | None, str | None]:
    """Z výstupu `apt-cache policy <balík>` (nainštalovaná, kandidát); „(none)“ a nezmysel = None. Číta sa len pár prvých
    riadkov hlavičky balíka, tabuľka zdrojov sa ignoruje."""
    installed = candidate = None
    for line in (text or "").splitlines()[:12]:
        match = re.match(r"^\s{1,4}(Installed|Candidate):\s*(\S+)\s*$", line)
        if not match:
            continue
        value = match.group(2)
        value = value if APT_VERSION.fullmatch(value) else None
        if match.group(1) == "Installed" and installed is None:
            installed = value
        elif match.group(1) == "Candidate" and candidate is None:
            candidate = value
    return installed, candidate


def apt_latest(package: str, run_rc=run_bounded_rc) -> Latest:
    """Linux: novšia verzia balíka podľa lokálnych zoznamov apt (bez root a bez `apt update`; je aktuálna toľko, koľko sú zoznamy).
    `run_rc(príkaz, limit, max. výstup, prostredie)` → (kód, výstup)."""
    if not valid_package(package):
        return UNKNOWN
    env = safe_environment(override={"LC_ALL": "C", "LANGUAGE": "C"})
    try:
        code, text = run_rc(["apt-cache", "policy", package], 15, 64 * 1024, env)
    except (OSError, subprocess.SubprocessError):
        return UNKNOWN
    if code != 0:
        return UNKNOWN
    installed, candidate = parse_apt_policy(text)
    if not installed or not candidate:
        return UNKNOWN
    if installed == candidate:
        return Latest("current")
    try:
        code, _ = run_rc(["dpkg", "--compare-versions", candidate, "gt", installed], 5, 4096, env)
    except (OSError, subprocess.SubprocessError):
        return UNKNOWN
    if code == 0:
        shown = apt_upstream(candidate)
        return Latest("newer", shown) if shown else UNKNOWN
    return Latest("current") if code == 1 else UNKNOWN


def parse_winget_upgrade(text: str, package_id: str) -> Latest | None:
    """Z výpisu `winget upgrade --id X`: riadok tabuľky s týmto id („Názov  Id  Verzia  Dostupná  Zdroj“, stĺpce za id sú
    nezávislé od jazyka). None = riadok s id tam nie je alebo sa nedá prečítať. Znaky „<“, „>“ pred verziou sa preskočia."""
    wanted = (package_id or "").lower()
    for line in (text or "").splitlines()[:200]:
        tokens = line.split()
        lowered = [t.lower() for t in tokens]
        if wanted not in lowered:
            continue
        rest = [t for t in tokens[lowered.index(wanted) + 1:] if t not in ("<", ">", "…")]
        if len(rest) >= 2 and SHOWN_VERSION.fullmatch(rest[0]) and SHOWN_VERSION.fullmatch(rest[1]):
            have = tuple(int(n) for n in re.findall(r"\d+", rest[0])[:8])
            new = tuple(int(n) for n in re.findall(r"\d+", rest[1])[:8])
            if new > have:
                return Latest("newer", rest[1])
            return Latest("current")
    return None


def winget_latest(package_id: str, winget: str, run_rc=run_bounded_rc) -> Latest:
    """Windows: novšia verzia podľa wingetu (len pre nástroj, ktorý je cez winget nainštalovaný). Bez riadka s id sa za
    „aktuálne“ berie len kód 0 alebo kód „nič novšie“ z dokumentácie wingetu; inak (zlyhanie siete, zdroja…) „nedá sa zistiť“."""
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.+-]*", package_id or "") or not os.path.isabs(winget):
        return UNKNOWN
    command = [winget, "upgrade", "--id", package_id, "-e", "--source", "winget", "--accept-source-agreements", "--disable-interactivity"]
    env = safe_environment(WINGET_KEEP)
    try:
        code, text = run_rc(command, 90, LATEST_CAP, env)
    except (OSError, subprocess.SubprocessError):
        return UNKNOWN
    found = parse_winget_upgrade(text, package_id)
    if found is not None:
        return found
    if code is not None and (code & 0xFFFFFFFF) in (0, WINGET_NO_UPGRADE):
        return Latest("current")
    return UNKNOWN


def latest_for(entries: list[dict], winget: str | None = None, run_rc=run_bounded_rc) -> dict[str, Latest]:
    """Kontrola novších verzií naraz (volať z vlákna na pozadí, nie z okna). `entries`: {"name", "apt_package" | "winget_id"}.
    Ručne nainštalované nástroje (bez balíka) = „nedá sa zistiť“. Pomalý správca zdrží len svoj riadok."""
    def one(entry: dict) -> Latest:
        try:
            if entry.get("apt_package") and not ON_WINDOWS:
                return apt_latest(entry["apt_package"], run_rc)
            if entry.get("winget_id") and ON_WINDOWS and winget:
                return winget_latest(entry["winget_id"], winget, run_rc)
        except Exception:  # noqa: BLE001 – jeden nástroj nesmie zhodiť kontrolu ostatných
            return UNKNOWN
        return UNKNOWN
    if not entries:
        return {}
    with ThreadPoolExecutor(max_workers=min(4, len(entries))) as pool:
        return {entry["name"]: result for entry, result in zip(entries, pool.map(one, entries))}


def check_installed_latest(items: list[tuple["Spec", str]], winget: str | None = None, timeout: float = 8.0, cache: "LookupCache | None" = None,
                           run_rc=run_bounded_rc) -> tuple[dict[str, Latest], dict[str, str]]:
    """Celá kontrola pre týždenný beh na pozadí: zistí verzie a správcu balíkov nástrojov `items` ([(Spec, cesta)]) a opýta sa ho
    na novšie verzie. Vráti (výsledky podľa názvu, nainštalované verzie podľa názvu). Volať z vlákna na pozadí."""
    cache = cache or LookupCache()
    infos = cache.gather(items, winget=winget, timeout=timeout)
    entries = [{"name": spec.name, "apt_package": info.package, "winget_id": spec.winget if info.winget_listed else None}
               for (spec, _path), info in zip(items, infos)]
    installed = {spec.name: format_version(info.version, spec.name) for (spec, _path), info in zip(items, infos) if info.version}
    results = latest_for(entries, winget, run_rc)
    return {name: (result if name in installed else UNKNOWN) for name, result in results.items()}, installed


def serialize_latest(results: dict[str, Latest], installed: dict[str, str], now: float) -> str:
    """Posledný výsledok kontroly na uloženie do nastavení (JSON); pamätá aj nainštalovanú verziu, pri ktorej platí."""
    tools = {name: {"kind": r.kind, "version": r.version, "installed": installed.get(name, "")}
             for name, r in results.items() if r.kind in ("newer", "current", "unknown")}
    return json.dumps({"checked": now, "tools": tools}, ensure_ascii=True)


def parse_latest(text: object) -> tuple[float, dict[str, Latest], dict[str, str]]:
    """Uložený výsledok späť: (čas kontroly, výsledky, nainštalované verzie). Poškodené alebo cudzie údaje = prázdny výsledok."""
    try:
        data = json.loads(text) if isinstance(text, str) and len(text) <= 64 * 1024 else None
    except ValueError:
        data = None
    if not isinstance(data, dict) or not isinstance(data.get("tools"), dict):
        return 0.0, {}, {}
    checked = data.get("checked")
    checked = float(checked) if isinstance(checked, (int, float)) and not isinstance(checked, bool) and checked == checked else 0.0
    results: dict[str, Latest] = {}
    installed: dict[str, str] = {}
    for name, item in list(data["tools"].items())[:64]:
        if not isinstance(name, str) or not isinstance(item, dict) or len(name) > 40 or item.get("kind") not in ("newer", "current", "unknown"):
            continue
        shown = clean_shown(item.get("version")) if item["kind"] == "newer" else ""
        if item["kind"] == "newer" and not shown:
            continue
        results[name] = Latest(item["kind"], shown)
        installed[name] = item.get("installed") if isinstance(item.get("installed"), str) and len(item["installed"]) <= 40 else ""
    return checked, results, installed


def visible_latest(results: dict[str, Latest], installed_then: dict[str, str], name: str, installed_now: str) -> Latest:
    """Uložený výsledok sa ukáže len vtedy, keď je nástroj stále v tej verzii, pri ktorej sa kontrolovalo (po aktualizácii
    by „je novšia verzia“ klamalo)."""
    result = results.get(name)
    if result is None or not installed_now or installed_then.get(name) != installed_now:
        return UNKNOWN
    return result


# --- najnižšie bezpečné verzie z podpísaného manifestu -----------------------------------------------------------------
# Zabudované minimá (Spec.minimum) ostávajú dolnou hranicou. Podpísaný manifest vydania (rsync-commander-update.json, Ed25519)
# môže niesť voliteľné pole "tool_minimums", ktoré ich len ZVÝŠI: platí max(zabudované, z manifestu). Čítajú sa len z
# manifestu s platným podpisom a prísne overené; staré appky pole ignorujú (nepoznajú ho).

PUBLIC_KEY = "9bbca8eb2b5735f6ece3b524115ad201f64504799a8eaeca9372c02846c87d52"   # rovnaký ako SelfUpdate.PUBLIC_KEY
MANIFEST_NAME = "rsync-commander-update.json"
MANIFEST_LIMIT = 64 * 1024
# id v manifeste → názov riadka v SPECS
TOOL_IDS = {"ghostscript": "Ghostscript", "qpdf": "qpdf", "ffmpeg": "ffmpeg", "7zip": "7-Zip", "mkvtoolnix": "MKVToolNix",
            "libreoffice": "LibreOffice", "tesseract": "tesseract", "rsync": "rsync", "rclone": "rclone"}
# Nástroje, ktoré otvárajú cudzie súbory: len pri nich smie manifest zakázať prácu (block). Inde je block len upozornenie.
BLOCKABLE = frozenset({"ghostscript", "qpdf", "ffmpeg", "7zip", "mkvtoolnix", "libreoffice", "tesseract"})
MINIMUM_PATTERN = re.compile(r"[0-9]{1,4}(?:\.[0-9]{1,4}){0,3}")
REASON_MAX = 160
MAX_MINIMUMS = 32


@dataclass(frozen=True)
class Minimum:
    version: tuple[int, ...]
    reason_sk: str = ""
    reason_en: str = ""
    block: bool = False


def _plain_reason(value: object) -> str:
    """Dôvod z manifestu: obyčajný text do 160 znakov bez riadiacich znakov a značiek (<, >, &); inak prázdny."""
    if not isinstance(value, str) or len(value) > REASON_MAX or not value.isprintable() or re.search(r"[<>&]", value):
        return ""
    return value.strip()


def parse_tool_minimums(data: object) -> dict[str, Minimum]:
    """Prísne prečíta pole "tool_minimums" z už overeného manifestu. Neznáme id nástroja, zlé číslo verzie alebo iný tvar
    záznamu = záznam sa zahodí (ostatné platia). block sa zachová len pri nástrojoch z BLOCKABLE."""
    if not isinstance(data, dict):
        return {}
    result: dict[str, Minimum] = {}
    for tool_id, entry in list(data.items())[:MAX_MINIMUMS]:
        if tool_id not in TOOL_IDS or not isinstance(entry, dict):
            continue
        number = entry.get("min")
        if not isinstance(number, str) or not MINIMUM_PATTERN.fullmatch(number):
            continue
        version = tuple(int(n) for n in number.split("."))
        block = entry.get("block") is True and tool_id in BLOCKABLE
        result[tool_id] = Minimum(version, _plain_reason(entry.get("reason_sk")), _plain_reason(entry.get("reason_en")), block)
    return result


def merge_minimum(tool_id: str, builtin: tuple[int, ...] | None, extra: dict[str, Minimum] | None) -> tuple[tuple[int, ...] | None, Minimum | None]:
    """(účinné minimum, záznam z manifestu, ktorý ho zvýšil alebo None). Manifest minimum len zvyšuje: nižšie alebo rovné
    než zabudované sa ignoruje."""
    entry = (extra or {}).get(tool_id)
    if entry is None or (builtin and entry.version <= tuple(builtin)):
        return builtin, None
    return entry.version, entry


ID_OF = {name: tool_id for tool_id, name in TOOL_IDS.items()}
_manifest_minimums: dict[str, Minimum] = {}
_session_warned: set[str] = set()


def set_manifest_minimums(minimums: dict[str, Minimum] | None) -> None:
    """Nastaví overené minimá z manifestu pre tento beh appky (volá okno po overení podpisu)."""
    _manifest_minimums.clear()
    _manifest_minimums.update(minimums or {})


def manifest_minimum(tool_id: str) -> Minimum | None:
    return _manifest_minimums.get(tool_id)


def effective_minimum(tool_id: str, builtin: tuple[int, ...] | None) -> tuple[tuple[int, ...] | None, Minimum | None]:
    return merge_minimum(tool_id, builtin, _manifest_minimums)


def blocking_minimum(tool_id: str, builtin: tuple[int, ...]) -> tuple[int, ...]:
    """Minimum, pod ktorým sa pri práci s cudzími súbormi nepracuje: zabudované, alebo vyššie z manifestu, ak má block."""
    version, entry = effective_minimum(tool_id, builtin)
    return version if entry is not None and entry.block and version else builtin


def reason_text(entry: Minimum, language: str) -> str:
    """Dôvod z manifestu v jazyku appky (sk → slovenský, inak anglický; chýbajúci sa nahradí druhým)."""
    return (entry.reason_sk or entry.reason_en) if language == "sk" else (entry.reason_en or entry.reason_sk)


def session_warning(tool_id: str, installed: tuple[int, ...], builtin: tuple[int, ...] | None = None) -> Minimum | None:
    """Pri použití funkcie: záznam z manifestu, keď je nainštalovaná verzia pod zvýšeným minimom – ale len raz za beh appky
    pre daný nástroj (potom None). Pod zabudovaným minimom sa to rieši inde (zablokovanie / upozornenie v okne)."""
    version, entry = effective_minimum(tool_id, builtin)
    if entry is None or not installed or not is_too_old(installed, version) or tool_id in _session_warned:
        return None
    _session_warned.add(tool_id)
    return entry


def _b64(data: bytes) -> bytes:
    return base64.b64decode(data.strip(), validate=True)


def verify_signature(manifest: bytes, signature: bytes, key_hex: str) -> bool:
    """Ed25519: sedí podpis (base64) na tieto bajty manifestu? Použije `cryptography`, ak je, inak vlastné overenie podľa RFC 8032
    (len overovanie verejným kľúčom; nič tajné sa tu nespracúva)."""
    try:
        raw, key = _b64(signature), bytes.fromhex(key_hex)
    except ValueError:
        return False
    if len(raw) != 64 or len(key) != 32:
        return False
    try:
        from cryptography.exceptions import InvalidSignature
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
    except ImportError:
        return _ed25519_verify(key, raw, manifest)
    try:
        Ed25519PublicKey.from_public_bytes(key).verify(raw, manifest)
    except (InvalidSignature, ValueError):
        return False
    return True


_P = 2 ** 255 - 19
_Q = 2 ** 252 + 27742317777372353535851937790883648493
_D = -121665 * pow(121666, _P - 2, _P) % _P
_I = pow(2, (_P - 1) // 4, _P)


def _xrecover(y: int) -> int | None:
    xx = (y * y - 1) * pow(_D * y * y + 1, _P - 2, _P) % _P
    x = pow(xx, (_P + 3) // 8, _P)
    if (x * x - xx) % _P:
        x = x * _I % _P
    if (x * x - xx) % _P:
        return None
    return _P - x if x % 2 else x


def _edwards_add(a: tuple[int, int], b: tuple[int, int]) -> tuple[int, int]:
    x1, y1 = a
    x2, y2 = b
    t = _D * x1 * x2 * y1 * y2 % _P
    return ((x1 * y2 + x2 * y1) * pow(1 + t, _P - 2, _P) % _P, (y1 * y2 + x1 * x2) * pow(1 - t, _P - 2, _P) % _P)


def _scalar_mult(point: tuple[int, int], scalar: int) -> tuple[int, int]:
    result, addend = (0, 1), point
    while scalar:
        if scalar & 1:
            result = _edwards_add(result, addend)
        addend = _edwards_add(addend, addend)
        scalar >>= 1
    return result


def _decode_point(data: bytes) -> tuple[int, int] | None:
    y = int.from_bytes(data, "little") & ((1 << 255) - 1)
    if y >= _P:
        return None
    x = _xrecover(y)
    if x is None:
        return None
    if x == 0 and data[31] >> 7:
        return None   # RFC 8032: x = 0 so znamienkovým bitom 1 nie je platné kódovanie
    if x & 1 != data[31] >> 7:
        x = _P - x
    point = (x, y)
    if (-x * x + y * y - 1 - _D * x * x * y * y) % _P:
        return None
    return point


_BY = 4 * pow(5, _P - 2, _P) % _P
_BASE = (_xrecover(_BY), _BY)


def _ed25519_verify(public_key: bytes, signature: bytes, message: bytes) -> bool:
    """Overenie podpisu Ed25519 podľa RFC 8032 (pomalé, ale na jeden malý manifest stačí; len záloha, keď chýba `cryptography`)."""
    import hashlib
    r_point, a_point = _decode_point(signature[:32]), _decode_point(public_key)
    s = int.from_bytes(signature[32:], "little")
    if r_point is None or a_point is None or s >= _Q:
        return False
    for point in (r_point, a_point):   # bod malého rádu (8 × bod = identita) sa odmieta
        if _scalar_mult(point, 8) == (0, 1):
            return False
    h = int.from_bytes(hashlib.sha512(signature[:32] + public_key + message).digest(), "little") % _Q
    return _scalar_mult(_BASE, s) == _edwards_add(r_point, _scalar_mult(a_point, h))


def minimums_from_manifest(manifest: bytes, signature: bytes, key_hex: str = PUBLIC_KEY) -> tuple[str, dict[str, Minimum]] | None:
    """(verzia vydania, minimá) z manifestu, ak podpis sedí a je to manifest tejto appky; inak None. Chýbajúce pole = prázdne minimá."""
    if len(manifest) > MANIFEST_LIMIT or not verify_signature(manifest, signature, key_hex):
        return None
    try:
        data = json.loads(manifest.decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        return None
    version = data.get("version") if isinstance(data, dict) else None
    if not isinstance(data, dict) or data.get("app") != "rsync-commander" or not isinstance(version, str) \
            or not re.fullmatch(r"[0-9]{1,4}(?:\.[0-9]{1,4}){1,3}", version):
        return None
    return version, parse_tool_minimums(data.get("tool_minimums"))


def pack_manifest(manifest: bytes, signature: bytes) -> str:
    """Overený manifest + podpis na uloženie do nastavení (jeden text)."""
    return json.dumps({"m": base64.b64encode(manifest).decode("ascii"), "s": signature.strip().decode("ascii", "replace")})


def unpack_manifest(text: object, key_hex: str = PUBLIC_KEY) -> tuple[str, dict[str, Minimum]] | None:
    """Uložený text späť na minimá; podpis sa pri KAŽDOM načítaní overí znova, takže upravený súbor v nastaveniach nič nezmení."""
    try:
        data = json.loads(text) if isinstance(text, str) and len(text) <= 200 * 1024 else None
        if not isinstance(data, dict) or not isinstance(data.get("m"), str) or not isinstance(data.get("s"), str):
            return None
        return minimums_from_manifest(_b64(data["m"].encode("ascii")), data["s"].encode("ascii"), key_hex)
    except (ValueError, UnicodeError):
        return None


def refresh_minimums(base: str, fetch, stored: object, key_hex: str = PUBLIC_KEY) -> str | None:
    """Stiahne manifest posledného vydania (`fetch(url, limit)` → bajty; sieť rieši volajúci, len https), overí ho a vráti
    nový text na uloženie – alebo None (nepodarilo sa, zlý podpis, alebo je starší než už uložený: vrátený manifest staršieho
    vydania by minimá znova znížil)."""
    try:
        manifest = fetch(f"{base}/latest/download/{MANIFEST_NAME}", MANIFEST_LIMIT)
        signature = fetch(f"{base}/latest/download/{MANIFEST_NAME}.sig", 4 * 1024)
    except Exception:  # noqa: BLE001 – sieť či zlá odpoveď: staré minimá ostávajú
        return None
    fresh = minimums_from_manifest(manifest, signature, key_hex)
    if fresh is None:
        return None
    old = unpack_manifest(stored, key_hex)
    if old is not None and tuple(int(n) for n in fresh[0].split(".")) < tuple(int(n) for n in old[0].split(".")):
        return None
    return pack_manifest(manifest, signature)
