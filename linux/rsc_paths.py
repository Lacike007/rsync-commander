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
import errno
import json
import os
import stat
import re
import sys
import threading
import time
import unicodedata
from pathlib import Path

ON_WINDOWS = sys.platform == "win32"
MARKER = "portable.txt"
ENV = "RSC_PORTABLE_DIR"   # priečinok prenosnej appky (ten so značkou), odovzdáva sa podprocesom
_cache: list[Path | None] = []


def login_shell(command: str) -> str:
    """Príkaz pre server cez „sh -c“: prihlasovací shell tam môže byť csh, tcsh či fish. Apostrof, spätná lomka aj „!“
    idú vždy mimo apostrofov (fish berie v nich lomku, tcsh výkričník), takže to všetky shelly čítajú rovnako."""
    special = {"'": "'\\''", "\\": "'\\\\'", "!": "'\\!'"}
    return "sh -c '" + "".join(special.get(c, c) for c in command) + "'"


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


# --- Dôveryhodnosť spustiteľných súborov (rclone, Ollama, vlastné cesty k pomocným programom) -------------------------
ADMIN_GID = 80   # macOS: skupina „admin“ – jej členovia sú správcovia (smú sudo), takže zápis pre ňu nie je zápis „cudzieho“


class Problem(str):
    """Dôvod odmietnutia: slovenská šablóna (so %s) a prvok, ktorý zlyhal (cesta). Zobrazí sa cez `render(problem, T)`; porovnáva sa ako text."""
    element: str = ""


def problem_of(template: str, element: str = "") -> Problem:
    result = Problem(template)
    result.element = element
    return result


def render(problem, translate=lambda text: text) -> str:
    """Preložený dôvod s dosadeným prvkom (obyčajný text; nikdy sa nevkladá do značiek bez escapovania)."""
    text = translate(str(problem))
    element = getattr(problem, "element", "")
    return text % element if element and "%s" in text else text


R_DIR = "Priečinok %s je zapisovateľný pre skupinu alebo ostatných."
R_FILE = "Súbor %s je zapisovateľný pre skupinu alebo ostatných."
R_OWNER = "%s nepatrí vám ani rootovi."
R_UNTRUSTED = "súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)"
HOPS = 40


IS_MAC = sys.platform == "darwin"   # testy ho prepisujú


LOCAL_FILE_CAP = 2_000_000
_ID = re.compile(r"[0-9]{1,10}")   # uid/gid: len ASCII číslice (nie „+5“ ani cudzie číslice); Swift má to isté


def _read_local(path: str) -> str | None:
    try:
        with open(path, "rb") as handle:
            data = handle.read(LOCAL_FILE_CAP + 1)
    except OSError:
        return None
    return None if len(data) > LOCAL_FILE_CAP else data.decode("utf-8", "replace")


def _id_of(text: str) -> int | None:
    return int(text) if _ID.fullmatch(text) else None


def _private_group(gid: int, me: int, passwd: str | None = None, group: str | None = None) -> bool:
    """Linux: moja vlastná skupina (používateľ-súkromná skupina z umask 002). Vyžaduje sa POZITÍVNY dôkaz z LOKÁLNYCH súborov
    (/etc/passwd, /etc/group): môj riadok v passwd má túto skupinu ako primárnu, riadok skupiny s týmto gid sa volá rovnako ako ja
    a nemá iných členov, a žiadny iný riadok v passwd ju nemá ako primárnu. Účty z adresárovej služby (LDAP/SSSD/AD) sa pri
    `pwd.getpwall()` nemusia vypísať, takže „nikoho iného som nenašiel“ nič nedokazuje – ak účet alebo skupina nie sú v lokálnych
    súboroch, skupina nie je súkromná. Na macOS súkromné skupiny neexistujú (staff je spoločná), tam nikdy. `passwd`/`group` = obsah
    súborov (pre testy). Riadky sa delia na \\n (koncové \\r sa odstráni), členovia sa orežú."""
    if ON_WINDOWS or IS_MAC:
        return False
    try:
        passwd = _read_local("/etc/passwd") if passwd is None else passwd
        group = _read_local("/etc/group") if group is None else group
        if passwd is None or group is None:
            return False
        mine = None
        for line in passwd.split("\n"):
            line = line.rstrip("\r")
            fields = line.split(":")
            if len(fields) < 4 or line.startswith("#"):
                continue
            uid_of, gid_of = _id_of(fields[2]), _id_of(fields[3])
            if uid_of is None or gid_of is None:
                continue
            if gid_of == gid and uid_of != me:
                return False
            if uid_of == me:
                if mine is not None:
                    return False   # dva riadky pre mňa: nejasné
                mine = fields
        if mine is None or _id_of(mine[3]) != gid:
            return False
        found = False
        for line in group.split("\n"):
            line = line.rstrip("\r")
            fields = line.split(":")
            if len(fields) < 4 or line.startswith("#") or _id_of(fields[2]) != gid:
                continue
            members = {name.strip() for name in fields[3].split(",") if name.strip()}
            if found or fields[0] != mine[0] or members - {mine[0]}:
                return False
            found = True
        return found
    except Exception:  # noqa: BLE001 – nejasné = nie je súkromná
        return False


def _group_write_ok(info: os.stat_result, uid: int) -> bool:
    """Zápis pre skupinu sa prijme: pri root-vlastnenom priečinku (napr. /usr/local/bin root:admin 775; takto sa skupine dôveruje ako
    správcovia), na macOS pri mojom priečinku skupiny admin (Homebrew na Apple Silicon: /opt/homebrew/bin ja:admin 775) a pri
    mojej súkromnej skupine (umask 002: ~/tools 775). Inak nie."""
    if not info.st_mode & 0o020:
        return True
    if info.st_uid == 0:
        return True
    if sys.platform == "darwin" and info.st_uid == uid and info.st_gid == ADMIN_GID:
        return True
    return info.st_uid == uid and _private_group(info.st_gid, uid)


# --- ACL (macOS: rozšírené ACL, Linux: POSIX ACL) ---------------------------------------------------------------------
# Unixové práva nehovoria všetko: `chmod +a "everyone allow write"` pustí zapisovať aj pri 755. Zrkadlí ToolPaths.aclProblem v Swifte.
MAC_ACL_EXTENDED = 0x100
MAC_ACL_ALLOW, MAC_ACL_DENY = 1, 2
MAC_ACL_ONLY_INHERIT = 1 << 8
# zápis dát/add_file (1<<2), delete (1<<4), append/add_subdirectory (1<<5), delete_child (1<<6), writesecurity (1<<12), chown (1<<13)
MAC_ACL_DANGEROUS = (1 << 2) | (1 << 4) | (1 << 5) | (1 << 6) | (1 << 12) | (1 << 13)
_NO_ACL_ERRORS = frozenset(code for code in (errno.ENOENT, getattr(errno, "ENODATA", None), getattr(errno, "ENOTSUP", None),
                                             getattr(errno, "EOPNOTSUPP", None)) if code is not None)


def _mac_acl(path: str, follow: bool = True) -> list[tuple[int, bool, int, str | None, int]]:
    """Záznamy rozšíreného ACL: (typ, len na dedenie, práva, "user"/"group"/None = nedá sa zistiť komu, uid/gid). Bez ACL prázdny
    zoznam; iná chyba = OSError (volajúci odmietne). Volá sa až po úspešnom stat/lstat, takže ENOENT tu znamená „bez ACL“."""
    import ctypes
    libc = ctypes.CDLL(None, use_errno=True)

    def bind(name: str, result, *arguments):
        function = getattr(libc, name)
        function.restype, function.argtypes = result, list(arguments)
        return function

    pointer, out = ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)
    get = bind("acl_get_file" if follow else "acl_get_link_np", pointer, ctypes.c_char_p, ctypes.c_int)
    entry_at = bind("acl_get_entry", ctypes.c_int, pointer, ctypes.c_int, out)
    tag_of = bind("acl_get_tag_type", ctypes.c_int, pointer, ctypes.POINTER(ctypes.c_int))
    mask_of = bind("acl_get_permset_mask_np", ctypes.c_int, pointer, ctypes.POINTER(ctypes.c_uint64))
    flagset_of = bind("acl_get_flagset_np", ctypes.c_int, pointer, out)
    flag_of = bind("acl_get_flag_np", ctypes.c_int, pointer, ctypes.c_int)
    qualifier_of = bind("acl_get_qualifier", pointer, pointer)
    free = bind("acl_free", ctypes.c_int, pointer)
    id_of = bind("mbr_uuid_to_id", ctypes.c_int, pointer, ctypes.POINTER(ctypes.c_uint32), ctypes.POINTER(ctypes.c_int))
    ctypes.set_errno(0)
    acl = get(os.fsencode(path), MAC_ACL_EXTENDED)
    if not acl:
        code = ctypes.get_errno()
        if code in _NO_ACL_ERRORS:
            return []
        raise OSError(code, "acl", path)
    try:
        entries: list[tuple[int, bool, int, str | None, int]] = []
        entry, which = ctypes.c_void_p(), 0   # ACL_FIRST_ENTRY
        while entry_at(acl, which, ctypes.byref(entry)) == 0:
            which = -1                        # ACL_NEXT_ENTRY
            tag, mask, flags = ctypes.c_int(), ctypes.c_uint64(), ctypes.c_void_p()
            if tag_of(entry, ctypes.byref(tag)) or mask_of(entry, ctypes.byref(mask)) or flagset_of(entry, ctypes.byref(flags)):
                raise OSError(ctypes.get_errno(), "acl", path)
            inherit_only = flag_of(flags, MAC_ACL_ONLY_INHERIT)
            if inherit_only < 0:
                raise OSError(ctypes.get_errno(), "acl", path)
            kind, number = None, 0
            qualifier = qualifier_of(entry)
            if qualifier:
                value, id_type = ctypes.c_uint32(), ctypes.c_int()
                if id_of(qualifier, ctypes.byref(value), ctypes.byref(id_type)) == 0 and id_type.value in (0, 1):
                    kind, number = ("user" if id_type.value == 0 else "group"), value.value
                free(qualifier)
            entries.append((tag.value, bool(inherit_only), mask.value, kind, number))
        return entries
    finally:
        free(acl)


def _linux_acl(path: str) -> bool:
    """Má súbor alebo priečinok POSIX ACL (xattr system.posix_acl_access)? Iná chyba než „nemá / nepodporuje“ = OSError."""
    if not hasattr(os, "getxattr"):
        return False
    try:
        os.getxattr(path, "system.posix_acl_access")
    except OSError as problem:
        if problem.errno in _NO_ACL_ERRORS:
            return False
        raise
    return True


mac_acl_of = [_mac_acl]       # testy ich nahrádzajú
linux_acl_of = [_linux_acl]


def _mac_acl_allows_others(entries, me: int, admin_ok: bool) -> bool:
    """Dáva niektorý povoľovací záznam nebezpečné právo niekomu inému než mne, rootovi (a, ak `admin_ok`, skupine admin)?
    Zamietacie záznamy („everyone deny delete“ na domovskom priečinku) a záznamy len na dedenie sa na objekt nevzťahujú."""
    for tag, inherit_only, mask, kind, number in entries:
        if tag == MAC_ACL_DENY or inherit_only or not mask & MAC_ACL_DANGEROUS:
            continue
        if kind == "user" and number in (0, me):
            continue
        if kind == "group" and number == ADMIN_GID and admin_ok:
            continue
        return True
    return False


def _acl_problem(path: str, info: os.stat_result, me: int, template: str, follow: bool = True) -> Problem | None:
    """Pustí ACL zapisovať aj niekoho iného? Skupine admin sa dôveruje len tam, kde už teraz: pri priečinku roota alebo mojom.
    Linux: ACL spolu so zápisom pre skupinu (maska ACL) znamená, že zapisovať smie aj niekto menovaný – výnimka pre súkromnú
    skupinu ani pre priečinok roota vtedy neplatí."""
    try:
        if IS_MAC:
            admin_ok = not stat.S_ISREG(info.st_mode) and info.st_uid in (0, me)
            unsafe = _mac_acl_allows_others(mac_acl_of[0](path, follow), me, admin_ok)
        else:
            unsafe = bool(follow and info.st_mode & 0o020) and linux_acl_of[0](path)
    except Exception:  # noqa: BLE001 – ACL sa nedá prečítať = nedôveryhodné
        return problem_of(R_UNTRUSTED)
    return problem_of(template, path) if unsafe else None


def _dir_problem(folder: str, me: int, strict: bool) -> Problem | None:
    """Priečinok patrí rootovi alebo mne a nikto iný doň nezapíše. `strict`: ani „sticky“ priečinok root-a (/tmp) nestačí; inak sa
    root-vlastnený sticky priečinok prijme (cudzí v ňom cudzí podpriečinok nepremenuje)."""
    try:
        info = os.stat(folder)
    except (OSError, ValueError):
        return problem_of(R_UNTRUSTED)
    if not stat.S_ISDIR(info.st_mode):
        return problem_of(R_UNTRUSTED)
    if info.st_uid not in (0, me):
        return problem_of(R_OWNER, folder)
    if info.st_mode & 0o002 and (strict or not (info.st_mode & 0o1000 and info.st_uid == 0)):
        return problem_of(R_DIR, folder)
    if not _group_write_ok(info, me):
        return problem_of(R_DIR, folder)
    return _acl_problem(folder, info, me, R_DIR)


def _dir_trusted(folder: str, uid: int) -> bool:
    return _dir_problem(folder, uid, True) is None


def _ancestors_problem(folder: str, me: int) -> Problem | None:
    current = folder
    while True:
        problem = _dir_problem(current, me, False)
        if problem:
            return problem
        parent = os.path.dirname(current)
        if parent == current:
            return None
        current = parent


def _ancestors_trusted(folder: str, uid: int) -> bool:
    return _ancestors_problem(folder, uid) is None


def _chain_problem(path: str, me: int) -> tuple[Problem | None, str]:
    """Prejde KAŽDÝ článok cesty od koreňa (aj odkazy na priečinky v ľubovoľnej hĺbke, aj vnorené odkazy; najviac HOPS skokov):
    každý priečinok na ceste musí byť dôveryhodný, každý odkaz musí patriť rootovi alebo mne a ležať v prísne dôveryhodnom priečinku
    (inak by ho ten, kto doň smie zapisovať, mohol prepísať na iný cieľ po overení); ten priečinok tiež nesmie byť na disku bez
    vlastníkov alebo sieťovom (práva tam nič nezaručujú). Vráti (dôvod alebo None, skutočná cesta)."""
    resolved, hops = "/", 0
    stack = list(reversed(path.split("/"))) if path.startswith("/") else None
    if stack is None:
        return problem_of(R_UNTRUSTED), path
    while stack:
        part = stack.pop()
        if part in ("", "."):
            continue
        problem = _dir_problem(resolved, me, False)
        if problem:
            return problem, resolved
        if part == "..":
            resolved = os.path.dirname(resolved)
            continue
        candidate = os.path.join(resolved, part)
        try:
            info = os.lstat(candidate)
        except (OSError, ValueError):
            return problem_of(R_UNTRUSTED), candidate
        if stat.S_ISLNK(info.st_mode):
            hops += 1
            if hops > HOPS:
                return problem_of(R_UNTRUSTED), candidate
            problem = _dir_problem(resolved, me, True)
            if problem:
                return problem, candidate
            if info.st_uid not in (0, me):
                return problem_of(R_OWNER, candidate), candidate
            problem = _acl_problem(candidate, info, me, R_FILE, follow=False)
            if problem:
                return problem, candidate
            if no_owner_detector[0](resolved):
                return problem_of(R_NOOWNERS), candidate
            try:
                target = os.readlink(candidate)
            except (OSError, ValueError):
                return problem_of(R_UNTRUSTED), candidate
            if target.startswith("/"):
                resolved = "/"
            stack.extend(reversed(target.split("/")))
        else:
            resolved = candidate
    return None, resolved


def _link_chain_trusted(path: str, uid: int) -> bool:
    return _chain_problem(os.path.abspath(path) if not path.startswith("/") else path, uid)[0] is None


def _windows_trusted(real: str) -> bool:
    """Windows (bez kontroly ACL, tá sa z čistého Pythonu nedá): dôveryhodné sú len miesta, kam bežný používateľ nezapíše (%ProgramFiles%,
    %ProgramFiles(x86)%) a vlastný profil používateľa (%LOCALAPPDATA%, %USERPROFILE%: WinGet, Scoop; zapisuje doň len on sám a
    správca, ostatní používatelia nie). Inde (napr. C:\\tools, ktoré býva zapisovateľné pre všetkých) sa program neprijme."""
    roots = [os.environ.get(v) for v in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA", "USERPROFILE")]
    target = os.path.normcase(os.path.realpath(real))
    for root in roots:
        if not root:
            continue
        base = os.path.normcase(os.path.realpath(root))
        try:
            if os.path.commonpath([base, target]) == base and target != base:
                return True
        except ValueError:   # iný disk
            continue
    return False


def trust_problem(path: str, uid: int | None = None) -> Problem | None:
    """Prečo sa súbor nemá spustiť (alebo None). POSIX: obyčajný spustiteľný súbor, ktorý patrí rootovi alebo mne, nie je zapisovateľný
    pre skupinu ani ostatných (výnimka: moja súkromná skupina) a KAŽDÝ článok cesty vrátane odkazov na priečinky je dôveryhodný
    (pozri _chain_problem). Windows: pozri _windows_trusted. `uid` len pre testy (predstiera iného používateľa)."""
    try:
        if ON_WINDOWS:
            real = os.path.realpath(path)
            ok = os.path.isfile(real) and _windows_trusted(real)
            return None if ok else problem_of(R_UNTRUSTED)
        me = os.getuid() if uid is None else uid
        absolute = path if path.startswith("/") else os.path.join(os.getcwd(), path)
        problem, real = _chain_problem(absolute, me)
        if problem:
            return problem
        if no_owner_detector[0](real):   # aj pre programy nájdené automaticky (rclone, Ollama): vlastník a práva tam nič nezaručujú
            return problem_of(R_NOOWNERS)
        info = os.stat(real)
        if not stat.S_ISREG(info.st_mode) or not os.access(real, os.X_OK):
            return problem_of(R_UNTRUSTED)
        problem = _dir_problem(os.path.dirname(real), me, True)
        if problem:
            return problem
        if info.st_uid not in (0, me):
            return problem_of(R_OWNER, real)
        if info.st_mode & 0o002 or (info.st_mode & 0o020 and not (info.st_uid == me and _private_group(info.st_gid, me))):
            return problem_of(R_FILE, real)
        return _acl_problem(real, info, me, R_FILE)
    except (OSError, ValueError):
        return problem_of(R_UNTRUSTED)


def trusted_executable(path: str, uid: int | None = None) -> bool:
    """Obyčajný spustiteľný súbor, ktorý nemohol podhodiť niekto iný (rclone, Ollama): pozri trust_problem."""
    return trust_problem(path, uid) is None


# --- Vlastná cesta k pomocnému programu („Vybrať cestu…“ v Pomocných nástrojoch, rscc tools path) ----------------------
# Nastavenie `toolPaths` (JSON: {id nástroja: absolútna cesta}) je spoločné pre okno macOS, okno Qt a rscc. Bez nastavenej cesty sa
# nič nemení: každé hľadanie programu sa najprv opýta `custom_tool(id)`, a keď vráti None, hľadá ako doteraz.
# Cesta sa použije LEN ako argv[0] (bez shellu, bez argumentov) a LEN keď prejde kontrolou nižšie; inak sa ticho ignoruje.
# Hodnota môže byť aj {"path": …, "shared": true}: používateľ potvrdil program v priečinku zapisovateľnom aj pre iných (Windows).
SETTING_KEY = "toolPaths"
MAX_SETTING = 64 * 1024   # väčšie nastavenie sa ignoruje
MAX_PATH = 4096

# id nástroja → mená súboru, ktoré sú pre ten nástroj prijateľné (bez .exe, malými písmenami); rovnaké mená hľadá bežné hľadanie.
# whisper-cli: len mená whisper.cpp (whisper-cli, whisper-cpp); „whisper“ je zvyčajne Python openai-whisper s inými argumentmi.
TOOL_NAMES: dict[str, tuple[str, ...]] = {
    "ffmpeg": ("ffmpeg",), "ffprobe": ("ffprobe",), "mkvmerge": ("mkvmerge",), "mkvextract": ("mkvextract",),
    "qpdf": ("qpdf",), "gs": ("gs", "gswin64c", "gswin32c"), "pdftotext": ("pdftotext",), "pdftoppm": ("pdftoppm",),
    "pdfinfo": ("pdfinfo",), "pdfunite": ("pdfunite",), "tesseract": ("tesseract",),
    "whisper-cli": ("whisper-cli", "whisper-cpp"), "rclone": ("rclone",), "ollama": ("ollama",), "git": ("git",),
    "soffice": ("soffice", "libreoffice"), "7z": ("7zz", "7z", "7za"), "bsdtar": ("bsdtar",),
}
# Spoločníci: nástroj, ktorý vždy leží vedľa iného (MKVToolNix, ffmpeg). Bez vlastnej cesty sa berie súbor v tom istom priečinku.
COMPANIONS: dict[str, str] = {"mkvextract": "mkvmerge", "ffprobe": "ffmpeg"}
_BY_NAME = {name: tool for tool, names in TOOL_NAMES.items() for name in names}
_reader = [None]   # funkcia kľúč → uložená hodnota (okno: Prefs, rscc: Settings.value); bez nej sa nič nenastaví

R_UNKNOWN = "neznámy nástroj"
R_RELATIVE = "cesta musí byť úplná (absolútna)"
R_MISSING = "súbor neexistuje"
R_NOTFILE = "nie je to obyčajný súbor (priečinok ani balík .app sa nedá použiť; vyberte program vo vnútri)"
R_NOEXEC = "súbor nie je spustiteľný"
R_NAME = "názov súboru nezodpovedá programu"
R_NETWORK = "program na sieťovom disku sa nepoužije"
R_CHARS = "cesta obsahuje nepovolené znaky"
R_LONG = "cesta je príliš dlhá"
R_EXE = "program musí mať príponu .exe"
R_FIXED = "program musí ležať na pevnom disku tohto počítača (program na vymeniteľnom alebo sieťovom disku by sa dal podmeniť)"
R_LINK = "cesta teraz vedie cez odkaz – vyberte ju znova"
R_NOOWNERS = "Disk bez vlastníkov súborov alebo sieťový disk: program na ňom by sa dal podmeniť. Skopírujte si ho na miestny disk."
R_SHARED = "Do tohto priečinka môžu zapisovať aj iní používatelia tohto počítača a mohli by program vymeniť. Použiť ho aj tak?"
NOTE_SHARED = "priečinok je zapisovateľný aj pre iných"


def set_settings_reader(reader) -> None:
    """Zdroj nastavení pre `custom_tool` (okno Qt, rscc, testy). `reader(key)` vráti text JSON alebo slovník, inak None."""
    _reader[0] = reader
    _acl_cache.clear()


def _byte_length(text: str) -> int:
    """Dĺžka v bajtoch UTF-8 (aj s osamelým surrogátom); rovnako ju počíta Swift (`utf8.count`)."""
    return len(text.encode("utf-8", "surrogatepass"))


def _entries() -> dict[str, tuple[str, bool]]:
    """Uložené vlastné cesty {id: (cesta, potvrdené ako zdieľané)}. Čokoľvek pokazené (zlý JSON, príliš veľké, výnimka zo zdroja) = žiadne cesty."""
    reader = _reader[0]
    if reader is None:
        return {}
    try:
        raw = reader(SETTING_KEY)
        if isinstance(raw, str):
            if _byte_length(raw) > MAX_SETTING:
                return {}
            raw = json.loads(raw)
        if not isinstance(raw, dict):
            return {}
        result: dict[str, tuple[str, bool]] = {}
        for tool, value in raw.items():
            shared = False
            if isinstance(value, dict):
                shared = value.get("shared") is True
                value = value.get("path")
            if tool in TOOL_NAMES and isinstance(value, str) and value.strip():
                result[tool] = (value, shared)
        return result
    except Exception:  # noqa: BLE001 – aj RecursionError z hlboko vnoreného JSON: pokazené nastavenie = žiadne cesty
        return {}


def tool_paths() -> dict[str, str]:
    """Uložené vlastné cesty {id: cesta}."""
    return {tool: path for tool, (path, _shared) in _entries().items()}


def _on_network(path: str) -> bool:
    """Windows: cesta UNC alebo disk, ktorý je sieťový (GetDriveTypeW == DRIVE_REMOTE)."""
    if path.startswith(("\\\\", "//")):
        return True
    drive = os.path.splitdrive(path)[0]
    return bool(drive) and _drive_type(drive) == 4


def _drive_type(drive: str) -> int:
    """GetDriveTypeW: 3 = pevný disk, 4 = sieťový, 2 = vymeniteľný, 5 = CD, 6 = RAM, 0/1 = neznámy."""
    try:
        import ctypes
        kernel = ctypes.WinDLL("kernel32")  # type: ignore[attr-defined]
        kernel.GetDriveTypeW.argtypes = [ctypes.c_wchar_p]
        kernel.GetDriveTypeW.restype = ctypes.c_uint
        return int(kernel.GetDriveTypeW(drive.rstrip("\\/") + "\\"))
    except (AttributeError, OSError):
        return 0


def _base_name(path: str) -> str:
    name = os.path.basename(path.replace("\\", "/") if ON_WINDOWS else path).lower()
    return name[:-4] if ON_WINDOWS and name.endswith(".exe") else name


# --- Disk bez vlastníkov súborov a sieťový disk (FAT, exFAT, NTFS, SMB, NFS, sshfs …) ---------------------------------
NO_OWNER_FS = frozenset({
    # disky bez skutočných vlastníkov súborov
    "vfat", "exfat", "ntfs", "ntfs3", "fuseblk", "msdos",
    # sieťové a vzdialené
    "cifs", "smb3", "smbfs", "nfs", "nfs4", "9p", "afpfs", "webdav", "davfs", "fuse.davfs2", "ceph", "glusterfs", "lustre", "afs",
    # FUSE a zdieľané priečinky virtuálnych strojov
    "fuse.sshfs", "fusefs", "macfuse", "fuse.rclone", "fuse.gvfsd-fuse", "virtiofs", "vboxsf", "fuse.vmhgfs-fuse", "prl_fs",
})
# FUSE: zlyhá „do zatvoreného“ – každý typ `fuse`, `fuseblk` a `fuse.*` sa berie ako disk bez vlastníkov/sieťový (sshfs, rclone, gvfs, ceph-fuse,
# glusterfs, vmhgfs …), okrem malého výslovného zoznamu miestnych FUSE, ktoré skutočné vlastníctvo zachovávajú.
LOCAL_FUSE_FS = frozenset({"fuse.gocryptfs", "fuse.encfs", "fuse.cryfs", "fuse.securefs"})
MNT_IGNORE_OWNERSHIP = 0x00200000
MNT_LOCAL = 0x00001000


def fs_without_owners(kind: str | None) -> bool:
    """Je to typ súborového systému bez skutočných vlastníkov súborov alebo sieťový/FUSE? (Linux: typ z mountinfo; macOS: fstypename)"""
    if not kind:
        return False
    kind = kind.lower()
    if kind in LOCAL_FUSE_FS:
        return False
    return kind in NO_OWNER_FS or kind == "fuse" or kind.startswith("fuse.")


def _mac_statfs(path: str) -> tuple[int, str] | None:
    """macOS: (f_flags, názov súborového systému) cez statfs so skutočnou štruktúrou (nie surové posuny); None, ak sa nedá zistiť.
    Na Intel macOS je holé `statfs` staré rozloženie s 32-bitovými inode, preto sa hľadá `statfs$INODE64` (na arm64 neexistuje a holé
    `statfs` je už 64-bitové). Obe rozloženia majú pole f_flags na tom istom mieste; buffer je dosť veľký pre obe."""
    import ctypes

    class StatFs(ctypes.Structure):
        _fields_ = [("f_bsize", ctypes.c_uint32), ("f_iosize", ctypes.c_int32), ("f_blocks", ctypes.c_uint64), ("f_bfree", ctypes.c_uint64),
                    ("f_bavail", ctypes.c_uint64), ("f_files", ctypes.c_uint64), ("f_ffree", ctypes.c_uint64), ("f_fsid", ctypes.c_int32 * 2),
                    ("f_owner", ctypes.c_uint32), ("f_type", ctypes.c_uint32), ("f_flags", ctypes.c_uint32), ("f_fssubtype", ctypes.c_uint32),
                    ("f_fstypename", ctypes.c_char * 16), ("f_mntonname", ctypes.c_char * 1024), ("f_mntfromname", ctypes.c_char * 1024),
                    ("f_flags_ext", ctypes.c_uint32), ("f_reserved", ctypes.c_uint32 * 7)]

    libc = ctypes.CDLL(None, use_errno=True)
    function = getattr(libc, "statfs$INODE64", None) or libc.statfs
    function.argtypes = [ctypes.c_char_p, ctypes.POINTER(StatFs)]
    function.restype = ctypes.c_int
    info = StatFs()
    if function(os.fsencode(path), ctypes.byref(info)) != 0:
        return None
    return int(info.f_flags), info.f_fstypename.decode("ascii", "replace")


def _linux_fstype(real: str, mountinfo: str = "/proc/self/mountinfo") -> str | None:
    best, kind = "", None
    try:
        with open(mountinfo, encoding="utf-8", errors="replace") as handle:
            for line in handle:
                left, _, right = line.partition(" - ")
                fields = left.split()
                if len(fields) < 5 or not right:
                    continue
                point = re.sub(r"\\([0-7]{3})", lambda m: chr(int(m.group(1), 8)), fields[4])
                if (real == point or real.startswith(point.rstrip("/") + "/")) and len(point) >= len(best):
                    best, kind = point, right.split()[0]
    except OSError:
        return None
    return kind


def _default_no_owner(real: str) -> bool:
    """True, keď súbor leží na disku bez skutočných vlastníkov (macOS: MNT_IGNORE_OWNERSHIP) alebo na sieťovom/FUSE disku."""
    try:
        if sys.platform == "darwin":
            info = _mac_statfs(real)
            # bez vlastníkov súborov, nie miestny (MNT_LOCAL chýba: osxfuse, fuse-t, smbfs, čokoľvek sieťové) alebo známy typ
            return bool(info) and (bool(info[0] & MNT_IGNORE_OWNERSHIP) or not info[0] & MNT_LOCAL or fs_without_owners(info[1]))
        return fs_without_owners(_linux_fstype(real))
    except Exception:  # noqa: BLE001 – nezistené = bežný disk
        return False


no_owner_detector = [_default_no_owner]   # testy ho nahrádzajú


# --- Windows: ACL bez pywin32 (ctypes + SDDL) -------------------------------------------------------------------------
TRUSTED_INSTALLER = "S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464"
# Dobre známe skratky SDDL → úplné SID (porovnáva sa vždy v úplnom tvare).
_SID_ALIASES = {"SY": "S-1-5-18", "BA": "S-1-5-32-544", "CO": "S-1-3-0", "OW": "S-1-3-4", "WD": "S-1-1-0", "AU": "S-1-5-11",
                "BU": "S-1-5-32-545", "IU": "S-1-5-4", "NU": "S-1-5-2", "AN": "S-1-5-7", "LS": "S-1-5-19", "NS": "S-1-5-20",
                "PU": "S-1-5-32-547", "BG": "S-1-5-32-546", "SU": "S-1-5-6", "RC": "S-1-5-12",
                "CG": "S-1-3-1", "SO": "S-1-5-32-549", "AC": "S-1-15-2-1", "LU": "S-1-5-32-559", "DU": "S-1-5-32-555", "RD": "S-1-5-32-555"}
_BASE_TRUSTED = frozenset({"S-1-5-18", "S-1-5-32-544", TRUSTED_INSTALLER, "S-1-3-0", "S-1-3-4"})   # SYSTEM, Administrators, TrustedInstaller, CREATOR OWNER, OWNER RIGHTS
_RIGHT_CODES = {"CC": 0x1, "DC": 0x2, "LC": 0x4, "SW": 0x8, "RP": 0x10, "WP": 0x20, "DT": 0x40, "LO": 0x80, "CR": 0x100, "SD": 0x10000,
                "RC": 0x20000, "WD": 0x40000, "WO": 0x80000, "GA": 0x10000000, "GX": 0x20000000, "GW": 0x40000000, "GR": 0x80000000,
                "FA": 0x1F01FF, "FR": 0x120089, "FW": 0x120116, "FX": 0x1200A0}
_GENERIC = 0x40000000 | 0x10000000
# Zápis do súboru: zápis dát (0x2), pripojenie (0x4), zápis rozšírených atribútov (0x10), zmazanie, zmena práv, zmena vlastníka, GENERIC_WRITE/ALL.
# (Zápis atribútov 0x100 nie je nebezpečný, preto tam nie je.)
_FILE_WRITE_BITS = 0x2 | 0x4 | 0x10 | 0x10000 | 0x40000 | 0x80000 | _GENERIC
_DIR_WRITE_BITS = _FILE_WRITE_BITS | 0x40   # priečinok navyše: zmazanie potomka
_WRITE_BITS = _DIR_WRITE_BITS               # (staré meno)
# Pri nadradených priečinkoch len to, čím sa dá priečinok alebo súbor v ňom vymeniť (nový súbor či podpriečinok existujúci nenahradí).
_REPLACE_BITS = 0x40 | 0x10000 | 0x40000 | 0x80000 | _GENERIC

_current_sid_cache: list = []


def normalize_sid(sid: str) -> str:
    sid = sid.strip().upper()
    return _SID_ALIASES.get(sid, sid)


def _rights_mask(text: str) -> int:
    text = text.strip()
    try:
        if text[:2].lower() == "0x":
            return int(text, 16)
        if text.isascii() and text.isdigit():
            return int(text)
    except ValueError:
        return 0xFFFFFFFF   # nečitateľná maska = všetky práva (konzervatívne)
    mask = 0
    for index in range(0, len(text) - 1, 2):
        mask |= _RIGHT_CODES.get(text[index:index + 2].upper(), 0)
    return mask


def _current_sid() -> str | None:
    """SID prihláseného používateľa (token procesu) – len Windows; None, ak sa nedá zistiť."""
    if _current_sid_cache:
        return _current_sid_cache[0]
    try:
        import ctypes
        from ctypes import wintypes
        advapi = ctypes.WinDLL("advapi32", use_last_error=True)  # type: ignore[attr-defined]
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)  # type: ignore[attr-defined]
        kernel.GetCurrentProcess.restype = ctypes.c_void_p
        kernel.CloseHandle.argtypes = [ctypes.c_void_p]
        kernel.LocalFree.argtypes = [ctypes.c_void_p]
        kernel.LocalFree.restype = ctypes.c_void_p
        advapi.OpenProcessToken.argtypes = [ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(ctypes.c_void_p)]
        advapi.OpenProcessToken.restype = wintypes.BOOL
        advapi.GetTokenInformation.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
        advapi.GetTokenInformation.restype = wintypes.BOOL
        advapi.ConvertSidToStringSidW.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
        advapi.ConvertSidToStringSidW.restype = wintypes.BOOL
        token = ctypes.c_void_p()
        if not advapi.OpenProcessToken(kernel.GetCurrentProcess(), 0x8, ctypes.byref(token)):   # TOKEN_QUERY
            return None
        try:
            size = wintypes.DWORD(0)
            advapi.GetTokenInformation(token, 1, None, 0, ctypes.byref(size))   # TokenUser
            buffer = ctypes.create_string_buffer(size.value)
            if not advapi.GetTokenInformation(token, 1, buffer, size, ctypes.byref(size)):
                return None
            sid_pointer = ctypes.c_void_p.from_buffer(buffer).value
            text = ctypes.c_void_p()
            if not sid_pointer or not advapi.ConvertSidToStringSidW(sid_pointer, ctypes.byref(text)):
                return None
            try:
                _current_sid_cache.append(normalize_sid(ctypes.wstring_at(text.value)))
            finally:
                kernel.LocalFree(text)
        finally:
            kernel.CloseHandle(token)
    except (AttributeError, OSError, ValueError):
        return None
    return _current_sid_cache[0] if _current_sid_cache else None


_SDDL_HEAD = re.compile(r"(?:O:(S-[0-9-]+|[A-Z]{2}))?D:((?:P|AI|AR)*)")


def parse_sddl(sddl: str) -> tuple[str | None, list[str]] | None:
    """Rozloží SDDL tvaru [O:vlastník]D:[príznaky](ace)(ace)… na (vlastník, [telá ACE]). Zátvorky v úvodzovkách (podmienené ACE, atribúty
    zdroja) sa nepočítajú. Čokoľvek, čo nie je presne tento tvar – nevyvážené zátvorky, neuzavretá úvodzovka, text medzi ACE alebo za nimi,
    časť G:/S: (nebola požadovaná) – vráti None; volajúci to berie ako „zdieľané“ (zlyhá sa do zatvoreného)."""
    head = _SDDL_HEAD.match(sddl)
    if not head:
        return None
    rest = sddl[head.end():]
    aces: list[str] = []
    index = 0
    while index < len(rest):
        if rest[index] != "(":
            return None
        depth, quoted, begin = 0, False, index + 1
        while index < len(rest):
            char = rest[index]
            if char == '"':
                quoted = not quoted
            elif not quoted and char == "(":
                depth += 1
            elif not quoted and char == ")":
                depth -= 1
                if depth == 0:
                    break
            index += 1
        if depth != 0 or quoted or index >= len(rest):
            return None
        aces.append(rest[begin:index])
        index += 1
    return head.group(1), aces


_DENY_TYPES = frozenset({"D", "OD", "XD", "ZD"})   # zamietacie ACE sa ignorujú (konzervatívne)


def sddl_grants_shared_write(sddl: str | None, bits: int = _DIR_WRITE_BITS, me: str | None = None, check_owner: bool = True) -> bool:
    """Povoľovací zoznam: je objekt zapisovateľný aj pre niekoho iného než SYSTEM, Administrators, TrustedInstaller, mňa (`me` = moje SID)
    a CREATOR OWNER? Takýmto „iným“ je akékoľvek ďalšie SID (iný používateľ, vlastná skupina, Domain Users, Everyone, Users…), ktoré má
    povoľovacie ACE s právami zo `bits`. Vlastník objektu musí byť tiež z dôveryhodnej množiny. NULL DACL (D:NO_ACCESS_CONTROL = všetci
    majú plný prístup), chýbajúci DACL a nečitateľné = áno (radšej sa opýtať). ACE „len dedí“ (IO) sa na samotný objekt nevzťahuje.
    Zamietacie ACE (D, OD, XD, ZD) sa ignorujú. Podmienené (XA) a ostatné povoľovacie či neznáme typy ACE sa berú ako povoľovacie pre
    svoje SID (konzervatívne); poškodené ACE bez SID = áno."""
    if sddl is None or "NO_ACCESS_CONTROL" in sddl:
        return True
    parsed = parse_sddl(sddl)
    if parsed is None:
        return True
    owner, aces = parsed
    trusted = set(_BASE_TRUSTED)
    if me:
        mine = normalize_sid(me)
        trusted.add(mine)
        if mine.endswith("-500"):
            trusted.add("LA")   # SDDL píše vstavaného Administrátora (RID 500) skratkou LA, nie úplným SID
    if check_owner and (owner is None or normalize_sid(owner) not in trusted):
        return True
    for body in aces:
        fields = body.split(";")
        if fields[0] in _DENY_TYPES:
            continue
        if len(fields) < 6 or not fields[5].strip():
            return True
        flags = [fields[1][i:i + 2] for i in range(0, len(fields[1]), 2)]
        if "IO" in flags:
            continue
        if normalize_sid(fields[5]) not in trusted and _rights_mask(fields[2]) & bits:
            return True
    return False


def _windows_sddl(path: str) -> str | None:
    """Vlastník a DACL súboru alebo priečinka ako SDDL; None = nedá sa prečítať (volajúci to berie ako „zdieľané“)."""
    try:
        import ctypes
        from ctypes import wintypes
        advapi = ctypes.WinDLL("advapi32", use_last_error=True)  # type: ignore[attr-defined]
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)  # type: ignore[attr-defined]
        kernel.LocalFree.argtypes = [ctypes.c_void_p]
        kernel.LocalFree.restype = ctypes.c_void_p
        advapi.GetNamedSecurityInfoW.argtypes = [wintypes.LPCWSTR, ctypes.c_uint, wintypes.DWORD, ctypes.c_void_p, ctypes.c_void_p,
                                                 ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
        advapi.GetNamedSecurityInfoW.restype = wintypes.DWORD
        advapi.ConvertSecurityDescriptorToStringSecurityDescriptorW.argtypes = [ctypes.c_void_p, wintypes.DWORD, wintypes.DWORD,
                                                                                ctypes.POINTER(ctypes.c_void_p), ctypes.c_void_p]
        advapi.ConvertSecurityDescriptorToStringSecurityDescriptorW.restype = wintypes.BOOL
        descriptor = ctypes.c_void_p()
        info = 1 | 4   # OWNER_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION
        if advapi.GetNamedSecurityInfoW(path, 1, info, None, None, None, None, ctypes.byref(descriptor)) != 0:   # SE_FILE_OBJECT
            return None
        try:
            text = ctypes.c_void_p()
            if not advapi.ConvertSecurityDescriptorToStringSecurityDescriptorW(descriptor, 1, info, ctypes.byref(text), None):
                return None
            try:
                return ctypes.wstring_at(text.value)
            finally:
                kernel.LocalFree(text)
        finally:
            kernel.LocalFree(descriptor)
    except (AttributeError, OSError, ValueError):
        return None


def windows_shared_writable(real: str, sddl_of=None, me: str | None = None) -> bool:
    """Môže do súboru, jeho priečinka (zápis) alebo do niektorého nadradeného priečinka (výmena) zapisovať aj niekto iný než SYSTEM,
    správcovia, TrustedInstaller a ja – a patrí súbor aj každý nadradený priečinok týmto dôveryhodným? Nečitateľné ACL = áno."""
    read = sddl_of or _windows_sddl
    me = me if me is not None else (_current_sid() if sddl_of is None else None)
    if sddl_of is None and me is None:
        return True   # nepoznám svoje SID: radšej sa opýtať
    if sddl_grants_shared_write(read(real), _FILE_WRITE_BITS, me):
        return True
    folder = os.path.dirname(real)
    first = True
    while folder:
        if sddl_grants_shared_write(read(folder), _DIR_WRITE_BITS if first else _REPLACE_BITS, me):
            return True
        first = False
        parent = os.path.dirname(folder)
        if parent == folder:
            break
        folder = parent
    return False


realpath_of = [os.path.realpath]   # jediné miesto, kde sa pri vlastnej ceste vo Windowse rieši cesta; testy ho nahrádzajú a počítajú volania


def _in_trusted_roots(real: str) -> bool:
    """Leží už vyriešená cesta pod %ProgramFiles% alebo vo vlastnom profile? (Na ceste samotnej sa nerieši nič, korene prostredia áno.)"""
    target = os.path.normcase(real)
    for variable in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA", "USERPROFILE"):
        root = os.environ.get(variable)
        if not root:
            continue
        base = os.path.normcase(os.path.realpath(root))
        try:
            if os.path.commonpath([base, target]) == base and target != base:
                return True
        except ValueError:   # iný disk
            continue
    return False


def _windows_own(tool: str, path: str, accepted: bool, stored: bool, out: list) -> Problem | None:
    """Vlastná cesta vo Windowse. Cesta sa vyrieši RAZ (`realpath_of`) a všetko sa overuje a vracia už len na tomto výsledku (`out`):
    pevný lokálny disk, súbor .exe so správnym menom, v Program Files a vo vlastnom profile bez ďalších otázok, inak ACL + vlastník
    (povoľovací zoznam) pre súbor aj každý nadradený priečinok. Uložená cesta (`stored`) nesmie viesť cez odkaz ani spojenie na žiadnej
    úrovni: musí sa rovnať svojmu vyriešenému tvaru. Pri výbere sa ukladá vyriešená cesta."""
    real = realpath_of[0](path)
    out.append(real)
    if stored and os.path.normcase(real) != os.path.normcase(os.path.abspath(path)):
        return problem_of(R_LINK)
    verdict = path_verdict(real)
    if verdict != "ok":
        return problem_of(R_LONG if verdict == "long" else R_CHARS)
    for candidate in (path, real):
        if candidate.startswith(("\\\\", "//")) or _on_network(candidate):
            return problem_of(R_NETWORK)
        if _drive_type(os.path.splitdrive(candidate)[0]) != 3:
            return problem_of(R_FIXED)
    try:
        info = os.stat(real)
    except OSError:
        return problem_of(R_MISSING)
    if not stat.S_ISREG(info.st_mode):
        return problem_of(R_NOTFILE)
    if not real.lower().endswith(".exe"):
        return problem_of(R_EXE)
    if _base_name(real) not in TOOL_NAMES[tool]:
        return problem_of(R_NAME)
    if accepted or _in_trusted_roots(real):
        return None
    return problem_of(R_SHARED) if windows_shared_writable(real) else None


# Jediné pravidlo pre znaky v ceste, rovnaké v Pythone aj v Swifte (výslovné množiny, nie kategórie knižnice): odmietnuté sú riadiace znaky
# (C0, DEL, C1), oddeľovače riadku a odseku (U+2028/2029) a riadiace znaky smeru písma (U+061C, U+200E/F, U+202A–202E, U+2066–2069), ktorými sa
# dá cesta v okne „sfalšovať“. Povolené ostávajú ZWJ/ZWNJ, U+00AD a selektory variantov (emoji, perčina, indické písma v názvoch priečinkov).
# Zrkadlí ToolPaths.badChars v Swifte; kontrolu drží rovnaká tabuľka v oboch testoch (toolupdates_selftest, ToolPathsTests).
_BAD_RANGES = ((0x0000, 0x001F), (0x007F, 0x009F), (0x061C, 0x061C), (0x200E, 0x200F), (0x2028, 0x2029), (0x202A, 0x202E), (0x2066, 0x2069))


def _bad_chars(text: str) -> bool:
    try:
        text.encode("utf-8")
    except UnicodeEncodeError:
        return True
    return any(low <= ord(ch) <= high for ch in text for low, high in _BAD_RANGES)


def path_verdict(text: str) -> str:
    """„long“ (viac ako MAX_PATH bajtov UTF-8), „chars“ (nepovolené znaky) alebo „ok“; v tomto poradí. Swift: ToolPaths.pathVerdict.
    Rovnaká tabuľka prípadov je v toolupdates_selftest.py aj v ToolPathsTests.swift, aby sa obe pravidlá nerozišli."""
    if _byte_length(text) > MAX_PATH:
        return "long"
    return "chars" if _bad_chars(text) else "ok"


def tool_path_problem(tool: str, path: str, uid: int | None = None, accepted: bool = False, stored: bool = False, resolved: list | None = None) -> Problem | None:
    """Prečo sa vlastná cesta nedá použiť (slovenský text so %s; zobraz cez `render(problem, T)`), alebo None, keď je v poriadku.
    Windows: ak je priečinok zapisovateľný aj pre iných, vráti sa `R_SHARED` (pýta sa raz; `accepted` = už potvrdené)."""
    try:
        if tool not in TOOL_NAMES:
            return problem_of(R_UNKNOWN)
        if not isinstance(path, str) or not path:
            return problem_of(R_RELATIVE)
        verdict = path_verdict(path)
        if verdict != "ok":
            return problem_of(R_LONG if verdict == "long" else R_CHARS)
        if ON_WINDOWS:
            if path.upper().startswith("\\\\?\\UNC\\"):
                return problem_of(R_NETWORK)
            if path.startswith("\\\\?\\") and os.path.splitdrive(path[4:])[0]:
                path = path[4:]
            if path.startswith("\\\\.\\") or path.startswith("\\\\?\\"):
                return problem_of(R_CHARS)
            if path.startswith(("\\\\", "//")):
                return problem_of(R_NETWORK)
        if not os.path.isabs(path) or (ON_WINDOWS and not os.path.splitdrive(path)[0]):
            return problem_of(R_RELATIVE)
        if ON_WINDOWS and not path.lower().endswith(".exe"):
            return problem_of(R_EXE)
        if ON_WINDOWS:
            return _windows_own(tool, path, accepted, stored, resolved if resolved is not None else [])
        try:
            info = os.stat(path)
        except OSError:
            return problem_of(R_MISSING)
        if not stat.S_ISREG(info.st_mode):
            return problem_of(R_NOTFILE)
        real = os.path.realpath(path)
        if not stat.S_ISREG(os.stat(real).st_mode):
            return problem_of(R_NOTFILE)
        if _base_name(path) not in TOOL_NAMES[tool]:
            return problem_of(R_NAME)
        if not os.access(path, os.X_OK):
            return problem_of(R_NOEXEC)
        if no_owner_detector[0](real):
            return problem_of(R_NOOWNERS)
        return trust_problem(path, uid)
    except (OSError, ValueError):
        return problem_of(R_MISSING)
    except Exception:  # noqa: BLE001 – napr. ctypes.ArgumentError: nikdy výnimka do volajúceho (okno, rscc); všeobecný dôvod
        return problem_of(R_UNTRUSTED)


def _check(tool: str, path: str, uid: int | None = None, accepted: bool = False, stored: bool = False) -> tuple[str, Problem | None]:
    """(cesta na vykonanie, dôvod). Windows: cesta je vyriešená raz a je to presne tá, ktorá sa overila; inde je to cesta tak, ako je."""
    out: list = []
    reason = tool_path_problem(tool, path, uid, accepted, stored, out)
    return (out[0] if out else path), reason


_acl_cache: dict = {}


def custom_status(tool: str, uid: int | None = None) -> tuple[str | None, Problem | str | None]:
    """(cesta, dôvod): cesta, ktorá sa použije (alebo None), a dôvod, prečo nastavená cesta neplatí (alebo None, ak nie je nastavená
    alebo platí). Nikdy nevyhodí výnimku."""
    try:
        entries = _entries()
        chosen = entries.get(tool)
        if chosen is None and tool in COMPANIONS and COMPANIONS[tool] in entries:
            # Spoločník (mkvextract k mkvmerge, ffprobe k ffmpeg): súbor vo vlastnom priečinku hlavného programu; chýba ⇒ bežné hľadanie.
            main, shared = entries[COMPANIONS[tool]]
            chosen = (os.path.join(os.path.dirname(main), tool + (".exe" if ON_WINDOWS else "")), shared)
            chosen = (chosen[0], chosen[1])
            companion_key = (tool, chosen, uid)
            if ON_WINDOWS and companion_key in _acl_cache and time.monotonic() - _acl_cache[companion_key][0] < 5:
                return _acl_cache[companion_key][1]
            used, why = _check(tool, chosen[0], uid, chosen[1], stored=True)
            result = (None, None) if why else (used, None)
            if ON_WINDOWS:
                _acl_cache[companion_key] = (time.monotonic(), result)
            return result
        if chosen is None:
            return None, None
        key = (tool, chosen, uid)
        if ON_WINDOWS and key in _acl_cache and time.monotonic() - _acl_cache[key][0] < 5:   # ACL sa nečíta pri každom hľadaní
            return _acl_cache[key][1]
        used, reason = _check(tool, chosen[0], uid, chosen[1], stored=True)
        # Vráti sa presne ten reťazec, ktorý prešiel kontrolou (Windows: jediná vyriešená cesta); nikde sa neriešia znova.
        result = (None, reason) if reason else (used, None)
        if ON_WINDOWS:
            _acl_cache[key] = (time.monotonic(), result)
        return result
    except Exception:  # noqa: BLE001 – hľadanie programu nesmie zhodiť výnimka z nastavenia
        return None, None


def custom_shared(tool: str) -> bool:
    """Používa sa vlastná cesta, ktorú používateľ potvrdil napriek priečinku zapisovateľnému aj pre iných? (Windows)"""
    entries = _entries()
    entry = entries.get(tool)
    if entry is None and tool in COMPANIONS:
        entry = entries.get(COMPANIONS[tool])   # spoločník (ffprobe, mkvextract) preberá potvrdenie hlavného programu
    return bool(entry and entry[1] and custom_status(tool)[0])


def custom_tool(tool: str) -> str | None:
    """Vlastná cesta k nástroju, ak je nastavená a prejde kontrolou; inak None (volajúci hľadá ako doteraz)."""
    return custom_status(tool)[0]


def custom_for_name(name: str) -> str | None:
    """Ako `custom_tool`, ale podľa mena programu, ktoré hľadá volajúci (7zz, libreoffice, gswin64c…); holé meno bez priečinka."""
    try:
        if not name or os.path.dirname(name.replace("\\", "/")):
            return None
        tool = _BY_NAME.get(_base_name(name))
    except Exception:  # noqa: BLE001
        return None
    return custom_tool(tool) if tool else None


def tool_id_for_name(name: str) -> str | None:
    return _BY_NAME.get(_base_name(name))


def choose_tool_path(tool: str, path: str | None, uid: int | None = None, accept_shared: bool = False,
                     resolved: bool = False) -> tuple[str | None, Problem | None, str | None]:
    """Ako `changed_tool_paths`, ale vráti aj cestu, ktorá sa vyhodnotila (Windows: skutočná cesta po odkazoch; inde tá istá). `resolved=True`:
    `path` je už vyriešená cesta z predchádzajúceho volania (potvrdenie používateľa); musí byť sama sebou, takže sa neriešia nové odkazy.
    Nikdy nevyhodí výnimku (napr. ctypes.ArgumentError z kontroly ACL sa zmení na všeobecný dôvod)."""
    try:
        if tool not in TOOL_NAMES:
            return None, problem_of(R_UNKNOWN), None
        current: dict = {k: ({"path": p, "shared": True} if shared else p) for k, (p, shared) in _entries().items()}
        used = path
        if path is None:
            current.pop(tool, None)
        else:
            used, reason = _check(tool, path, uid, False, stored=resolved)
            shared = False
            if reason == R_SHARED and accept_shared:   # (R_SHARED vzniká len vo Windowse)
                shared, reason = True, None
            if reason:
                return None, reason, used
            # Windows: ukladá sa vyriešená cesta (nikdy cesta cez odkaz); cesta bez zmeny inde.
            current[tool] = {"path": used, "shared": True} if shared else used
        return json.dumps(current, ensure_ascii=True, sort_keys=True), None, used
    except Exception:  # noqa: BLE001
        return None, problem_of(R_UNTRUSTED), None


def changed_tool_paths(tool: str, path: str | None, uid: int | None = None, accept_shared: bool = False,
                       resolved: bool = False) -> tuple[str | None, Problem | None]:
    """Nový obsah nastavenia po zmene: (text JSON na uloženie, None) alebo (None, dôvod odmietnutia). `path` None = vrátiť predvolené.
    Cesta sa overí hneď; neplatná sa neuloží. Dôvod `R_SHARED` znamená „opýtať sa používateľa“; po potvrdení sa zavolá znova s
    `accept_shared=True` (a `resolved=True` s vyriešenou cestou z `choose_tool_path`) a potvrdenie sa uloží ako {"path": …, "shared": true}.
    Ostatné uložené cesty ostanú. JSON je čisto ASCII."""
    packed, reason, _used = choose_tool_path(tool, path, uid, accept_shared, resolved)
    return packed, reason


def stored_path(packed: str | None, tool: str) -> str | None:
    """Cesta, ktorá je pre nástroj v (práve vytvorenom) nastavení – po vyriešení odkazov (Windows)."""
    try:
        value = json.loads(packed or "{}").get(tool)
        return value if isinstance(value, str) else (value.get("path") if isinstance(value, dict) else None)
    except Exception:  # noqa: BLE001
        return None


# --- Windows: job object s „ukončiť pri zatvorení“ (spoločné pre rsc_translate a rsc_cloud) -----------------------------
def job_limits(job, kill_on_close: bool) -> bool:
    import ctypes
    from ctypes import wintypes

    class Basic(ctypes.Structure):
        _fields_ = [("PerProcessUserTimeLimit", ctypes.c_longlong), ("PerJobUserTimeLimit", ctypes.c_longlong), ("LimitFlags", wintypes.DWORD),
                    ("MinimumWorkingSetSize", ctypes.c_size_t), ("MaximumWorkingSetSize", ctypes.c_size_t), ("ActiveProcessLimit", wintypes.DWORD),
                    ("Affinity", ctypes.c_size_t), ("PriorityClass", wintypes.DWORD), ("SchedulingClass", wintypes.DWORD)]

    class Extended(ctypes.Structure):
        _fields_ = [("Basic", Basic), ("IoInfo", ctypes.c_ulonglong * 6), ("ProcessMemoryLimit", ctypes.c_size_t),
                    ("JobMemoryLimit", ctypes.c_size_t), ("PeakProcessMemoryUsed", ctypes.c_size_t), ("PeakJobMemoryUsed", ctypes.c_size_t)]
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
    kernel.SetInformationJobObject.restype = wintypes.BOOL
    info = Extended()
    info.Basic.LimitFlags = 0x2000 if kill_on_close else 0   # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    return bool(kernel.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info)))   # ExtendedLimitInformation


def kill_on_close_job(process):
    """Windows: job, ktorý ukončí proces (Ollamu s bežcami modelov, rclone rcd) aj s potomkami, keď appka zanikne akokoľvek. None = nepodarilo sa (nevadí)."""
    if os.name != "nt":
        return None
    try:
        import ctypes
        from ctypes import wintypes
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.CreateJobObjectW.argtypes = [ctypes.c_void_p, wintypes.LPCWSTR]
        kernel.CreateJobObjectW.restype = wintypes.HANDLE
        kernel.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
        kernel.AssignProcessToJobObject.restype = wintypes.BOOL
        job = kernel.CreateJobObjectW(None, None)
        if not job:
            return None
        if job_limits(job, True) and kernel.AssignProcessToJobObject(job, wintypes.HANDLE(int(process._handle))):
            return job
        close_job(job, leave=True)
    except (OSError, ValueError, AttributeError):
        pass
    return None


def close_job(job, leave: bool) -> None:
    """leave=True: najprv sa zruší „ukončiť pri zatvorení“, takže proces ostane bežať."""
    if not job:
        return
    with contextlib.suppress(OSError, ValueError, AttributeError):
        import ctypes
        from ctypes import wintypes
        if leave and not job_limits(job, False):
            return
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.CloseHandle.argtypes = [wintypes.HANDLE]
        kernel.CloseHandle(job)


# --- Dva prenosy a jedno miesto v cieli (okno aj rscc ui; na macOS DestinationWrites v Overwrite.swift) ---

PLACE_WAIT, PLACE_KEEP = 0.4, 3.0
_places: dict[str, dict] = {}


def real_place(path: str) -> str:
    """Skutočná cesta miestneho cieľa. Pýta sa vedľajšie vlákno: disk, ktorý neodpovedá, nesmie zastaviť okno. Čaká sa
    najviac PLACE_WAIT a kým odpoveď nepríde, na tú istú cestu sa už znova nepýta; dovtedy platí posledná známa odpoveď,
    inak cesta podľa textu. Ako RealPlace na macOS."""
    if len(_places) > 2000:
        for old in [p for p, e in _places.items() if e["thread"] is None or not e["thread"].is_alive()]:
            del _places[old]
    entry = _places.setdefault(path, {"known": None, "at": -PLACE_KEEP, "thread": None})
    busy = entry["thread"] is not None and entry["thread"].is_alive()
    if not busy and (entry["known"] is None or time.monotonic() - entry["at"] >= PLACE_KEEP):
        def work() -> None:
            with contextlib.suppress(OSError, ValueError):
                entry["known"] = os.path.realpath(os.path.expanduser(path))
                entry["at"] = time.monotonic()
        entry["thread"] = threading.Thread(target=work, daemon=True)
        entry["thread"].start()
        entry["thread"].join(PLACE_WAIT)
    return entry["known"] or os.path.abspath(os.path.expanduser(path))


def place_of(path: str, remote: bool) -> tuple[str, bool, list[str]]:
    """(server, absolútna cesta, časti cesty) na porovnávanie cieľov; bez ohľadu na veľkosť písmen a tvar diakritiky."""
    def names(text: str) -> list[str]:
        return [n for n in unicodedata.normalize("NFC", text).lower().split("/") if n]
    if remote:
        host, _, inner = path.partition(":")
        # Bez mena používateľa: „srv:/data“ a „me@srv:/data“ sú to isté miesto (radšej kontrola navyše).
        return host.rsplit("@", 1)[-1].lower(), inner.startswith("/"), [n for n in names(inner) if n not in (".", "~")]
    return "", True, names(real_place(path).replace("\\", "/"))


def places_overlap(a: tuple, b: tuple) -> bool:
    """Ten istý priečinok, alebo jeden leží v druhom; pri pochybnosti (relatívna cesta na serveri) áno."""
    return a[0] == b[0] and (a[1] != b[1] or all(x == y for x, y in zip(a[2], b[2])))


def _written_places(sources: list[str], flags: list[str], destination: list[str], is_remote) -> set[tuple]:
    """Kam prenos zapisuje: každá položka výberu pod svojím názvom, alebo celý cieľ (obsah priečinka, zoznam súborov,
    `-R` a zdroj, z ktorého sa názov v cieli nedá povedať)."""
    whole = {tuple(destination)}
    if "--contents" in flags or "--files-from" in flags:
        return whole
    extra = flags[flags.index("--extra-args") + 1] if "--extra-args" in flags[:-1] else ""
    for word in re.sub("[\"']", "", extra).split():
        if word == "--relative" or word.startswith("--files-from") or re.match(r"-[^-]*R", word):
            return whole
    out = set()
    for source in sources:
        remote = is_remote(source)
        if remote and (source.lower().startswith("rsync://") or "::" in source.split("/", 1)[0]):
            return whole   # démon: môže to byť celý modul
        inner = source.partition(":")[2] if remote else source.replace("\\", "/") if ON_WINDOWS else source
        name = inner.rstrip("/").rsplit("/", 1)[-1]
        if name in ("", ".", "..", "~") or (remote and re.search(r"[*?\[]", name)):
            return whole
        out.add((*destination, unicodedata.normalize("NFC", name).lower()))
    return out


def transfers_collide(first, second, is_remote) -> bool:
    """Mohli by dva prenosy písať do toho istého súboru, keby bežali naraz? Každý si cieľ kontroluje pred štartom, takže
    súbor, ktorý druhý vytvorí až potom, by prepísal bez opýtania. Rôzne položky v jednom priečinku si neprekážajú.
    Prenos je (režim, zdroje, cieľ, voľby jadra)."""
    if any(mode == "verify" or "--dry-run" in flags for mode, _s, _d, flags in (first, second)):
        return False
    a, b = (place_of(d, is_remote(d)) for _m, _s, d, _f in (first, second))
    if not places_overlap(a, b):
        return False
    if a[1] != b[1]:
        return True
    x, y = (_written_places(t[1], t[3], place[2], is_remote) for t, place in ((first, a), (second, b)))

    def beginnings(places: set) -> set:
        return {place[:n] for place in places for n in range(len(place) + 1)}
    return bool(beginnings(x) & y or beginnings(y) & x)
