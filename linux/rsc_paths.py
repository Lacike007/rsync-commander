"""Prenosná verzia Rsync Commandera: kde ležia dáta appky.

Bežná inštalácia ukladá nastavenia, logy a cache do profilu používateľa (%LOCALAPPDATA%, ~/.config, ~/.local/state …).
Prenosná verzia (zip pre Windows, tar.gz pre Linux spustený na mieste) má vedľa programu súbor `portable.txt` a všetko
drží v `<priečinok appky>/data`, aby na cudzom počítači nenechala stopy a nastavenia cestovali s ňou:

    data/config   nastavenia okna (INI namiesto registrov), vlastné príklady premenovania, rscc-tui.json
    data/logs     logy prenosov (jadro, okno, rscc mcp)
    data/cache    dočasné kópie pri úpravách, prenos server → server cez tento počítač, pycache
    data/models   modely na prepis reči

Súbory, ktoré sa SPÚŠŤAJÚ (askpass), ani značky behu sem nepatria: na kľúči s exFAT sa spustiť nedajú a nemajú cestovať –
ostávajú v súkromnom dočasnom priečinku systému.

Podprocesy (rscc, jadro) dostanú koreň v premennej RSC_PORTABLE_DIR, aby zapisovali na to isté miesto, aj keď ležia inde.
Značku `portable.txt` dáva len balík prenosnej verzie; inštalátor ani balíky .deb ju nikdy nemajú.
"""
from __future__ import annotations

import contextlib
import os
import stat
import re
import sys
from pathlib import Path

MARKER = "portable.txt"
ENV = "RSC_PORTABLE_DIR"   # priečinok prenosnej appky (ten so značkou), odovzdáva sa podprocesom
_cache: list[Path | None] = []


def _program_dirs() -> list[Path]:
    """Priečinky, kde môže ležať značka: priečinok spusteného programu (zabalená appka pre Windows: Rsync Commander.exe,
    rscc.exe) a priečinok skriptov; pri tar.gz sú skripty v <priečinok>/lib, značka v <priečinok>."""
    # Bez resolve(): mapovaný sieťový disk či subst vo Windowse by sa zmenil na UNC/iný disk a obľúbené na X:\\ by
    # sa s koreňom nezhodovali.
    folders = []
    if getattr(sys, "frozen", False):
        folders.append(Path(os.path.abspath(sys.executable)).parent)
    here = Path(os.path.abspath(__file__)).parent
    folders.append(here)
    if here.name == "lib" and (here.parent / MARKER).is_file():
        folders.append(here.parent)
    return folders


def portable_root() -> Path | None:
    """Priečinok prenosnej appky (ten so značkou portable.txt), inak None. Zistí sa raz za beh."""
    if _cache:
        return _cache[0]
    root = None
    if sys.platform == "darwin":
        # Na Macu prenosná verzia nie je (appka je balík .app s nastaveniami v defaults a heslami v Kľúčenke).
        _cache.append(None)
        return None
    given = os.environ.get(ENV, "")
    # Od rodiča (okno → rscc, jadro): platí len absolútna cesta, kde značka naozaj je.
    if given and os.path.isabs(given) and (Path(given) / MARKER).is_file():
        root = Path(given)
    else:
        for folder in _program_dirs():
            if (folder / MARKER).is_file():
                root = folder
                break
    _cache.append(root)
    return root


def portable() -> bool:
    return portable_root() is not None


def tag() -> str:
    """Krátka značka koreňa prenosnej appky (do mien zámkov a pomocných súborov, aby sa dve kópie nebili), inak ""."""
    root = portable_root()
    if root is None:
        return ""
    import hashlib
    return hashlib.sha256(os.path.normcase(os.path.abspath(root)).encode("utf-8", "surrogatepass")).hexdigest()[:10]


def data_root() -> Path | None:
    """<priečinok appky>/data v prenosnej verzii, inak None."""
    root = portable_root()
    return root / "data" if root else None


def folder(kind: str) -> Path | None:
    """Podpriečinok dát prenosnej verzie (config, logs, cache, models), inak None – volajúci použije bežné miesto."""
    if kind not in ("config", "logs", "cache", "models"):
        raise ValueError(kind)
    base = data_root()
    return base / kind if base else None


TOKEN = "<portable>"   # v uložených cestách: disk (kľúč), na ktorom leží prenosná appka – na inom počítači môže byť iné písmeno


def volume() -> Path | None:
    """Koreň disku s prenosnou appkou (E:\\, /media/anna/KLUC), inak None. Systémový disk sa neráta – cesty na ňom
    sa ukladajú celé (token by na inom počítači ukazoval na jeho systémový disk)."""
    root = portable_root()
    if root is None:
        return None
    root = Path(os.path.abspath(root))
    if sys.platform == "win32":
        anchor = Path(root.anchor)
        system = (os.environ.get("SystemDrive") or "C:").rstrip("\\/") + "\\"
        return None if not root.drive or str(anchor).lower() == system.lower() else anchor
    folder = root
    while not os.path.ismount(folder) and folder.parent != folder:
        folder = folder.parent
    if folder == folder.parent:
        return None
    # Disk s domovským priečinkom (oddelený /home, podzväzok btrfs) nie je kľúč: cesty na ňom sa ukladajú celé.
    try:
        home = Path(os.path.abspath(Path.home()))
    except (RuntimeError, KeyError, OSError):
        return None
    if home == folder or folder in home.parents:
        return None
    return folder


def expand(path: str) -> str:
    """<portable>/Fotky → E:\\Fotky (len v prenosnej verzii; inak sa cesta nemení)."""
    if not isinstance(path, str) or not (path == TOKEN or path.startswith((TOKEN + "/", TOKEN + "\\"))):
        return path
    base = volume()
    if base is None:
        # Appka neleží na kľúči (systémový disk, disk s domovom): token sa nedá rozumne doplniť, cesta ostane, ako je.
        return path
    rest = path[len(TOKEN):].lstrip("/\\")
    # Len cesta pod koreňom disku: žiadne „..“ ani iný disk či koreň v zvyšku (inak sa nič nemení).
    if os.path.splitdrive(rest)[0] or rest.startswith(("/", "\\")) or ".." in re.split(r"[/\\]", rest):
        return path
    return str(base / rest) if rest else str(base)


def contract(path: str) -> str:
    """Opak expand: miestna cesta na disku s prenosnou appkou sa uloží s tokenom, aby fungovala aj pod iným písmenom."""
    base = volume()
    if base is None or not isinstance(path, str) or not os.path.isabs(path):
        return path
    text, prefix = os.path.normpath(path), os.path.normpath(str(base))
    same = (lambda a, b: a.lower() == b.lower()) if sys.platform == "win32" else (lambda a, b: a == b)
    if same(text, prefix):
        return TOKEN
    head = prefix if prefix.endswith(os.sep) else prefix + os.sep
    if same(text[:len(head)], head):
        return TOKEN + "/" + text[len(head):].replace(os.sep, "/")
    return path


def engine_copy(engine: Path) -> str:
    """Linux, prenosná verzia na kľúči s FAT32 (alebo s noexec): jadro vedľa skriptu sa nedá spustiť. Skopíruje sa do
    súkromného priečinka behu ($XDG_RUNTIME_DIR, len pre tohto používateľa, po odhlásení zmizne) a spustí sa odtiaľ;
    kópia s tým istým obsahom sa použije znova. Inak "" (volajúci jadro nenašiel)."""
    if sys.platform in ("win32", "darwin") or portable_root() is None or not engine.is_file() or os.access(engine, os.X_OK):
        return ""
    runtime = os.environ.get("XDG_RUNTIME_DIR", "")
    if not (runtime and os.path.isabs(runtime)):
        # Bez XDG_RUNTIME_DIR (napr. cez ssh): vlastný súkromný priečinok v profile (ako runtime_dir okna a rscc).
        cache = os.environ.get("XDG_CACHE_HOME", "")
        if not os.path.isabs(cache):
            cache = os.path.join(os.path.expanduser("~"), ".cache")
        runtime = os.path.join(cache, "rsync-commander", "run")
        try:
            os.makedirs(runtime, mode=0o700, exist_ok=True)
        except OSError:
            return ""
    try:
        info = os.lstat(runtime)
    except OSError:
        return ""
    if not os.path.isdir(runtime) or os.path.islink(runtime) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        return ""
    import hashlib
    try:
        data = engine.read_bytes()
    except OSError:
        return ""
    target = Path(runtime) / f"rsynccommander-portable-{hashlib.sha256(data).hexdigest()[:20]}"
    try:
        if not (target.is_file() and not target.is_symlink() and target.read_bytes() == data):
            temporary = target.with_name(target.name + f".{os.getpid()}.part")
            if os.path.lexists(temporary):
                os.unlink(temporary)   # zvyšok po starom behu s tým istým číslom procesu
            descriptor = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0), 0o700)
            try:
                with os.fdopen(descriptor, "wb") as handle:
                    handle.write(data)
                os.replace(temporary, target)
            except BaseException:
                with contextlib.suppress(OSError):
                    os.unlink(temporary)
                raise
    except OSError:
        return ""
    return str(target) if os.access(target, os.X_OK) else ""


def program_items() -> list[Path]:
    """Čo patrí k programu a nesmie sa prepísať (rscc mcp, pevné dno): priečinky programu a pri prenosnej verzii jej
    priečinok. Keď prenosná appka leží priamo v koreni kľúča, chránia sa len jej položky, nie celý kľúč."""
    root = portable_root()
    at_volume_root = root is not None and (os.path.ismount(root) or Path(os.path.abspath(root)).parent == Path(os.path.abspath(root)))
    items = [folder for folder in _program_dirs() if not (at_volume_root and Path(os.path.abspath(folder)) == Path(os.path.abspath(root)))]
    if root is not None:
        if at_volume_root:
            items += [root / name for name in (MARKER, "data", "lib", "rsync-commander", "rscc", "_internal", "engine",
                                               "Rsync Commander.exe", "rscc.exe")]
        else:
            items.append(root)
    return items


def child_environment(env: dict) -> dict:
    """Prostredie pre podproces: v prenosnej verzii s RSC_PORTABLE_DIR (rscc a jadro tak zapisujú na to isté miesto)."""
    root = portable_root()
    if root:
        env[ENV] = str(root)
    return env


def _forget() -> None:
    """Len pre testy: zabudne zistený koreň (ďalšie volanie ho zistí znova)."""
    _cache.clear()


# --- Druh balíka (ako sa appka dostala do počítača) ---------------------------------------------------------------
# AppImage: spúšťač AppRun nastaví APPDIR (priečinok pripojeného obrazu) a runtime APPIMAGE (cesta k súboru .AppImage).
# Premenné samotné nestačia (zdedené z cudzieho procesu by klamali): AppImage je to len vtedy, keď skripty appky
# naozaj ležia v APPDIR a APPIMAGE je existujúci súbor.
APPIMAGE_VARIABLES = ("APPIMAGE", "APPDIR", "ARGV0", "OWD")


def _is_appimage_file(path: str) -> bool:
    """Skutočný AppImage typu 2: bežný súbor (nie odkaz na zariadenie ani priečinok), na začiatku ELF a na posunutí 8 „AI\\x02“."""
    try:
        if not stat.S_ISREG(os.stat(path).st_mode):
            return False
        with open(path, "rb") as handle:
            head = handle.read(11)
    except OSError:
        return False
    return len(head) == 11 and head[:4] == b"\x7fELF" and head[8:11] == b"AI\x02"


def package_kind(here: Path | None = None, environ=None, flatpak_info: str = "/.flatpak-info") -> str:
    """"flatpak", "appimage", "portable", "deb" (skripty v /usr/lib/rsync-commander) alebo "manual" (ostatné)."""
    environ = os.environ if environ is None else environ
    here = Path(os.path.realpath(here if here is not None else Path(__file__).parent))
    if os.path.exists(flatpak_info):
        return "flatpak"
    appdir, image = environ.get("APPDIR", ""), environ.get("APPIMAGE", "")
    if appdir and image and os.path.isabs(appdir) and os.path.isabs(image) and _is_appimage_file(image):
        root = Path(os.path.realpath(appdir))
        # APPDIR musí byť skutočne pripojený obraz: má AppRun (bežný súbor), inak ho nikto nepodvrhol cez prostredie.
        apprun = root / "AppRun"
        if (here == root or root in here.parents) and apprun.is_file() and not apprun.is_symlink():
            return "appimage"
    if portable():
        return "portable"
    if here == Path("/usr/lib/rsync-commander"):
        return "deb"
    return "manual"


def appimage_file(environ=None) -> str | None:
    """Cesta k súboru .AppImage, z ktorého appka beží (len keď package_kind() == "appimage")."""
    environ = os.environ if environ is None else environ
    return environ.get("APPIMAGE") or None


def forget_appimage_variables(environ=None) -> None:
    """Odstráni premenné AppImage z prostredia: podprocesy (rsync, ssh, terminál, prehliadač, ďalšie appky) ich nezdedia.
    Volá sa po tom, čo si appka druh balíka zistila a zapamätala."""
    environ = os.environ if environ is None else environ
    for name in APPIMAGE_VARIABLES:
        environ.pop(name, None)
