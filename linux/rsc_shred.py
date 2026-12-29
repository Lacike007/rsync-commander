"""„Prepísať a zmazať“: súbory sa pred zmazaním prepíšu náhodnými dátami, aby ich bežné záchranné programy
neobnovili. Spoločné pre okno Qt (rsync_commander.py), dvojpanelové rozhranie rscc (rscc_tui.py) a príkaz
rscc rm – čistý Python bez Qt. To isté robí Shred.swift v okne na macOS.

Zásady (bezpečnosť):
- odkazy (symlinky) sa nikdy nesledujú – zmaže sa len samotný odkaz, cieľ ostane;
- súbor s viacerými menami (pevný odkaz, nlink > 1) sa neprepíše – prepísali by sa aj dáta pod druhým menom;
  zmaže sa len toto meno a hlási sa to;
- do iného súborového systému (pripojený disk vnútri priečinka) sa nevstupuje;
- súbor sa otvára bez sledovania odkazu a pred zápisom sa overí, že je to stále ten istý súbor (zariadenie + inode),
  ktorý bol v pláne – podstrčený odkaz alebo výmena súboru medzi plánom a zápisom sa neprepíše;
- jeden prechod náhodnými dátami + fsync, skrátenie na 0, premenovanie na náhodné meno, zmazanie;
  priečinky sa po vyprázdnení tiež premenujú a zmažú.
Úprimne: na SSD, copy-on-write súborových systémoch (APFS, btrfs, ZFS), so snapshotmi, v cloude a na sieťových
diskoch prepísanie nezaručuje nič – disk_info() to rozpozná, aby to okno mohlo povedať.

Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_shred.T = …).
"""
from __future__ import annotations

import contextlib
import errno
import os
import secrets
import shutil
import stat
import subprocess
import sys
from dataclasses import dataclass, field, replace
from pathlib import Path
from typing import Callable

from rsc_trash import unstable_inodes

ON_WINDOWS = sys.platform == "win32"
ON_MAC = sys.platform == "darwin"
CHUNK = 1024 * 1024


def _sync(fd: int) -> None:
    """Zápis až na médium: na macOS os.fsync vyprázdni len vyrovnávaciu pamäť systému, nie cache disku – tam F_FULLFSYNC."""
    if sys.platform == "darwin":
        try:
            import fcntl
            fcntl.fcntl(fd, fcntl.F_FULLFSYNC)
            return
        except (OSError, ImportError, AttributeError):
            pass   # súborový systém to nevie (SMB, FAT...): aspoň bežný fsync
    os.fsync(fd)


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom
    return text


class Cancelled(Exception):
    """Používateľ prepisovanie zrušil. written = koľko bajtov aktuálneho súboru sa už prepísalo."""

    def __init__(self, written: int = 0) -> None:
        super().__init__()
        self.written = written


class Damaged(OSError):
    """Zápis zlyhal uprostred súboru (vytiahnutý kľúč, chyba disku) – súbor je už čiastočne prepísaný."""


@dataclass
class Item:
    path: str
    kind: str            # "file", "dir", "link", "special", "hardlink"
    size: int = 0
    dev: int = 0
    ino: int = 0
    parent: tuple[int, int] = (0, 0)   # zariadenie + inode nadradeného priečinka v čase plánu


@dataclass
class Plan:
    """Čo sa prepíše a zmaže. Položky sú v poradí, v akom sa spracujú (obsah priečinka pred priečinkom)."""
    items: list[Item] = field(default_factory=list)
    problems: list[str] = field(default_factory=list)     # čo sa nespraví (iný disk, nedá sa prečítať…)
    companions: list[str] = field(default_factory=list)   # pridané skryté „._meno“ (macOS na FAT/exFAT)
    # Všetky „._meno“, ktorých súbor či priečinok sa maže tiež (aj vnútri priečinkov). Idú pred ním; ak ich
    # medzitým odstráni sám systém (macOS ich maže spolu so súborom), nie je to chyba.
    sidecars: set[str] = field(default_factory=set)

    @property
    def files(self) -> list[Item]:
        return [i for i in self.items if i.kind == "file"]

    @property
    def hardlinks(self) -> list[Item]:
        return [i for i in self.items if i.kind == "hardlink"]

    @property
    def total(self) -> int:
        return sum(i.size for i in self.files)


def _is_reparse(st: os.stat_result) -> bool:
    """Windows: odkaz alebo spojenie (junction) – nesleduje sa, zmaže sa len samo."""
    attributes = getattr(st, "st_file_attributes", 0)
    return bool(attributes & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400))


def _other_reparse(st: os.stat_result) -> bool:
    """Windows: iný bod opätovného analyzovania než odkaz či spojenie – napr. zástupný súbor OneDrive
    (súbor len v cloude) alebo deduplikácia. Taký sa neprepisuje ani nemaže, len sa ohlási."""
    tag = getattr(st, "st_reparse_tag", 0)
    return _is_reparse(st) and tag not in (0xA000000C, 0xA0000003)   # SYMLINK, MOUNT_POINT (junction)


def remote_path(path: str) -> str:
    """Cesta na serveri pre príkaz v domovskom priečinku – ako SSHCopy.remotePath na macOS („~“ by v úvodzovkách
    ostala doslova)."""
    if path in ("", "~"):
        return "."
    if path.startswith("~/"):
        return path[2:].lstrip("/") or "."
    return path


def remote_deletable(path: str) -> bool:
    """Smie sa táto cesta na serveri mazať? Nie, keď z nej neostane nič (domovský priečinok, koreň) alebo obsahuje
    „..“ – takou sa dá dostať domov či nad neho (meno domovského priečinka na serveri nepoznáme, odkazy tiež nie)."""
    parts = [part for part in remote_path(path).split("/") if part not in ("", ".")]
    return bool(parts) and ".." not in parts


def remote_delete_script(quoted: list[str]) -> str:
    """Skript pre sh na serveri: zmaže položky a úspech hlási, len keď naozaj zmizli (a predtým tam boli)."""
    paths = " ".join(quoted)
    # Domovský priečinok ani priečinok nad ním sa nemaže, ani zapísaný celou cestou – to vie overiť len server.
    home = ("CDPATH=; h=$(cd -P -- \"$HOME\" && pwd -P); for p in " + paths + "; do [ -d \"$p\" ] && [ ! -L \"$p\" ] || continue; "
            "r=$(cd -P -- \"$p\" 2>/dev/null && pwd -P) || continue; case \"$h/\" in \"${r%/}/\"*) "
            "printf '%s: home folder\\n' \"$p\" >&2; exit 1;; esac; done; ")
    return (home + "rc=0; for p in " + paths + "; do if [ -e \"$p\" ] || [ -L \"$p\" ]; then rm -rf -- \"$p\"; "
            "if [ -e \"$p\" ] || [ -L \"$p\" ]; then rc=1; fi; else echo \"not found: $p\" >&2; rc=1; fi; done; exit $rc")


def remote_taken(new: str, old: str) -> str:
    """Podmienka pre sh: pod názvom `new` je iná položka než `old` (na serveri bez rozlíšenia veľkosti písmen je to
    pri zmene veľkosti písmen tá istá). Oba argumenty sú už v úvodzovkách."""
    number = "$(ls -di -- {} 2>/dev/null | awk '{{print $1}}')"
    return f"{{ [ -e {new} ] || [ -L {new} ]; }} && [ \"{number.format(new)}\" != \"{number.format(old)}\" ]"


# Staré snímky zálohy. Cieľ môže byť zdieľaný: priečinok sa medzi kontrolou a výpisom nesmie dať vymeniť za odkaz.
DISCARD_PREFIX = "_mazanie_"   # rovnako ako na macOS (Schedule.swift): pod týmto menom snímka nevyzerá ako záloha
SAFE_RMTREE = not ON_WINDOWS and shutil.rmtree.avoids_symlink_attacks and sys.version_info >= (3, 11)


def _redirects(info) -> bool:
    """Odkaz alebo bod, ktorý vedie inam (junction, symlink, neznámy). Iné body opätovného analyzovania (priečinok
    OneDrive, deduplikácia) nikam nevedú a mažú sa ako obyčajné položky."""
    if stat.S_ISLNK(info.st_mode):
        return True
    tag = getattr(info, "st_reparse_tag", 0)
    return _is_reparse(info) and (not tag or bool(tag & 0x20000000))   # IsReparseTagNameSurrogate


def delete_tree(path: str) -> None:
    """Zmazanie položky, ktorú vybral používateľ: priečinok aj s obsahom, odkaz len sám."""
    if SAFE_RMTREE and os.path.isdir(path) and not os.path.islink(path):
        shutil.rmtree(path)
    elif SAFE_RMTREE:
        os.remove(path)
    else:
        remove_tree_checked(path)


def remove_tree_checked(path: str) -> None:
    """Zmaže strom bez dir_fd (Windows): tesne pred každou položkou sa overí, že priečinok je stále ten istý a nie je to
    odkaz ani spojenie. Odkaz či spojenie vnútri sa zmaže len samo."""
    info = os.lstat(path)   # ui-ok: len z vlákna mazania snímok
    if _redirects(info):
        try:
            os.unlink(path)   # ui-ok: len z vlákna mazania snímok
        except OSError:
            os.rmdir(path)   # spojenie či odkaz na priečinok vo Windowse   # ui-ok: len z vlákna mazania snímok
        return
    if not stat.S_ISDIR(info.st_mode):
        try:
            os.unlink(path)   # ui-ok: len z vlákna mazania snímok
        except PermissionError:
            if not ON_WINDOWS:
                raise
            _unlink_readonly(path, info)
        return

    def unchanged() -> None:
        now = os.lstat(path)   # ui-ok: len z vlákna mazania snímok
        if not stat.S_ISDIR(now.st_mode) or _redirects(now) or (now.st_dev, now.st_ino) != (info.st_dev, info.st_ino):
            raise OSError(errno.ESTALE, "folder was replaced", path)
    with os.scandir(path) as scan:   # ui-ok: len z vlákna mazania snímok
        names = [entry.name for entry in scan]
    for name in names:
        unchanged()
        remove_tree_checked(os.path.join(path, name))
    unchanged()
    os.rmdir(path)   # ui-ok: len z vlákna mazania snímok


def _unlink_readonly(path: str, info) -> None:
    """Windows: súbor len na čítanie sa zmazať nedá, kým má tento príznak. Zruší sa len na tej istej položke ako
    `info` (nie na odkaze či podstrčenom súbore) a keď sa zmazanie ani potom nepodarí, vráti sa."""
    def same():
        now = os.lstat(path)   # ui-ok: len z vlákna mazania snímok
        if _redirects(now) or stat.S_ISDIR(now.st_mode) or (now.st_dev, now.st_ino) != (info.st_dev, info.st_ino):
            raise OSError(errno.ESTALE, "file was replaced", path)
        return now
    mode = stat.S_IMODE(same().st_mode)
    os.chmod(path, mode | stat.S_IWRITE)   # ui-ok: len z vlákna mazania snímok
    try:
        os.unlink(path)   # ui-ok: len z vlákna mazania snímok
    except OSError:
        with contextlib.suppress(OSError):
            same()
            os.chmod(path, mode)   # ui-ok: len z vlákna mazania snímok
        raise


def discard_snapshots(base: str, names: list[str], is_snapshot) -> None:
    """Staré snímky v `base`: najprv premenovať na `_mazanie_…`, potom zmazať; dočistí aj zvyšky po prerušenom mazaní.
    Len z vlákna mazania. Čo sa zmazať nedá, ostane (pod `_mazanie_…` ďalší beh to skúsi znova)."""
    descriptor = None
    if SAFE_RMTREE:
        try:
            descriptor = os.open(base, os.O_RDONLY | os.O_DIRECTORY)   # ui-ok: len z vlákna mazania snímok
        except OSError:
            return
    at = {} if descriptor is None else {"dir_fd": descriptor}

    def place(name: str) -> str:
        return name if descriptor is not None else os.path.join(base, name)

    def info(name: str):
        try:
            return os.stat(place(name), follow_symlinks=False, **at)   # ui-ok: len z vlákna mazania snímok
        except OSError:
            return None

    def zap(name: str) -> None:
        found = info(name)
        if found is None:
            return
        with contextlib.suppress(OSError):
            if descriptor is None:
                remove_tree_checked(place(name))
            elif stat.S_ISDIR(found.st_mode):
                shutil.rmtree(name, ignore_errors=True, dir_fd=descriptor)   # ui-ok: len z vlákna mazania snímok
            else:
                os.unlink(name, dir_fd=descriptor)   # ui-ok: len z vlákna mazania snímok
    try:
        for name in names:
            gone = DISCARD_PREFIX + name
            if info(name) is None:
                continue
            zap(gone)
            if info(gone) is not None:   # nedá sa zmazať: snímka ostane celá
                continue
            try:
                if descriptor is None:
                    os.rename(place(name), place(gone))   # ui-ok: len z vlákna mazania snímok
                else:
                    os.rename(name, gone, src_dir_fd=descriptor, dst_dir_fd=descriptor)   # ui-ok: len z vlákna mazania snímok
            except OSError:
                continue
            zap(gone)
        try:
            found = os.listdir(descriptor if descriptor is not None else base)   # ui-ok: len z vlákna mazania snímok
        except OSError:
            return
        for name in found:
            if name.startswith(DISCARD_PREFIX) and is_snapshot(name[len(DISCARD_PREFIX):]):
                zap(name)
    finally:
        if descriptor is not None:
            os.close(descriptor)


def _classify(path: str, st: os.stat_result, parent: tuple[int, int]) -> Item:
    if stat.S_ISLNK(st.st_mode) or _is_reparse(st):
        return Item(path, "link", 0, st.st_dev, st.st_ino, parent)
    if stat.S_ISDIR(st.st_mode):
        return Item(path, "dir", 0, st.st_dev, st.st_ino, parent)
    if stat.S_ISREG(st.st_mode):
        if st.st_nlink > 1:
            return Item(path, "hardlink", 0, st.st_dev, st.st_ino, parent)
        return Item(path, "file", st.st_size, st.st_dev, st.st_ino, parent)
    return Item(path, "special", 0, st.st_dev, st.st_ino, parent)


APPLEDOUBLE = b"\x00\x05\x16\x07"


def _is_appledouble(path: str) -> bool:
    """Skrytý „._meno“ od macOS (AppleDouble: vlastnosti a náhľad k súboru na FAT/exFAT, sieťových diskoch…)
    sa spozná podľa značky na začiatku – bežný súbor, ktorý sa len volá „._niečo“, sa k výberu nepridá."""
    try:
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0))
    except OSError:
        return False
    try:
        return stat.S_ISREG(os.fstat(fd).st_mode) and os.read(fd, 4) == APPLEDOUBLE
    finally:
        os.close(fd)


def forbidden(path: str) -> bool:
    """Celý disk (aj pripojený kľúč), domovský priečinok a priečinky priamo v koreni systémového disku
    (/etc, /Users, C:\\Windows) sa ako celok nemažú – ani natrvalo, ani prepísaním. Súbory v koreni kľúča
    (E:\\foto.jpg, /Volumes/KARTA/foto.jpg) sa mazať dajú. Spoločné pre všetky okná, rscc rm a rscc ui."""
    real = os.path.realpath(path)
    parent = os.path.dirname(real)
    # macOS: dátový zväzok systému a jeho priečinky prvej úrovne (Users, Applications…) – ismount ho nevidí.
    if parent == real or (ON_MAC and (real == "/System/Volumes/Data" or parent == "/System/Volumes/Data")):
        return True
    system_root = (os.environ.get("SystemDrive", "C:") + "\\") if ON_WINDOWS else "/"
    # Každá kontrola zvlášť: keď jedna zlyhá (napr. domovský priečinok neexistuje), ostatné platia ďalej.
    checks = (lambda: os.path.ismount(real),
              lambda: os.path.samefile(real, os.path.expanduser("~")),
              lambda: os.path.isdir(real) and any(os.path.samefile(folder, system_root)
                                                  for folder in (parent, os.path.dirname(os.path.abspath(path)))))
    def ancestor_of_home() -> bool:
        # Nadradený priečinok domova (/home, /var/home, /home/staff pri domove /home/staff/alice) sa nemaže tiež.
        try:
            return os.path.commonpath([real, os.path.realpath(os.path.expanduser("~"))]) == real
        except ValueError:  # Windows: iný disk
            return False
    for check in (*checks, ancestor_of_home):
        try:
            if check():
                return True
        except OSError:
            continue
    return False


def _sidecars_first(result: Plan) -> None:
    """„._meno“ zaradí tesne pred jeho súbor či priečinok: macOS ho na FAT/exFAT premenuje aj zmaže spolu s ním,
    takže potom by sa už nedal prepísať a jeho zmazanie by vyzeralo ako chyba."""
    present = {item.path for item in result.items}
    owned: dict[str, Item] = {}
    for item in result.items:
        folder, name = os.path.split(item.path)
        owner = os.path.join(folder, name[2:])
        if name.startswith("._") and len(name) > 2 and item.kind == "file" and owner in present and _is_appledouble(item.path):
            owned[owner] = item
    if not owned:
        return
    result.sidecars = {item.path for item in owned.values()}
    ordered: list[Item] = []

    def emit(item: Item) -> None:
        if item.path in owned:
            emit(owned[item.path])
        ordered.append(item)
    for item in result.items:
        if item.path not in result.sidecars:
            emit(item)
    result.items = ordered


def _identity(path: str) -> tuple[int, int]:
    st = os.stat(path)
    return st.st_dev, st.st_ino


def plan(paths: list[str], include: list[str] | None = None) -> Plan:
    """Prejde vybrané položky (bez sledovania odkazov) a pripraví plán. `include`: ďalšie priečinky, ktorých
    OBSAH sa má prepísať tiež (napr. Kôš na kľúči); samotné priečinky ostanú."""
    result = Plan()
    seen: set[str] = set()

    def walk(path: str, top_dev: int, parent: tuple[int, int], keep_dir: bool = False) -> None:
        try:
            st = os.lstat(path)
        except OSError as error:
            result.problems.append(f"{path}: {error.strerror or error}")
            return
        if _other_reparse(st):
            result.problems.append(T("%s: súbor v cloude alebo zvláštny súbor Windows – vynechaný") % path)
            return
        item = _classify(path, st, parent)
        if item.kind == "dir":
            if st.st_dev != top_dev:
                result.problems.append(T("%s: iný disk vnútri priečinka – vynechaný") % path)
                return
            try:
                names = sorted(os.listdir(path))
            except OSError as error:
                result.problems.append(f"{path}: {error.strerror or error}")
                return
            for name in names:
                child = os.path.join(path, name)
                # Pripojený disk vnútri (ismount porovná aj s nadradeným priečinkom; „bind mount“ podpriečinka
                # toho istého disku sa takto nerozpozná – zriedkavé, vyžaduje správcu).
                if os.path.ismount(child):
                    result.problems.append(T("%s: iný disk vnútri priečinka – vynechaný") % child)
                    continue
                walk(child, top_dev, (st.st_dev, st.st_ino))
            if keep_dir:
                return
        if path not in seen:
            seen.add(path)
            result.items.append(item)

    for path in paths:
        path = os.path.abspath(path)
        if forbidden(path):
            result.problems.append(T("%s: celý disk, domovský priečinok ani systémový priečinok sa takto nemaže") % path)
            continue
        try:
            st = os.lstat(path)
            parent = _identity(os.path.dirname(path))
        except OSError as error:
            result.problems.append(f"{path}: {error.strerror or error}")
            continue
        walk(path, st.st_dev, parent)
        # macOS na FAT/exFAT ukladá k súboru skrytý „._meno“ s vlastnosťami (aj s náhľadom) – prepíše sa tiež.
        folder, name = os.path.split(path)
        companion = os.path.join(folder, "._" + name)
        if not name.startswith("._") and companion not in seen and os.path.lexists(companion) \
                and os.path.abspath(companion) not in [os.path.abspath(p) for p in paths]:
            try:
                cst = os.lstat(companion)
                if stat.S_ISREG(cst.st_mode) and _is_appledouble(companion):
                    walk(companion, cst.st_dev, parent)
                    result.companions.append(companion)
            except OSError:
                pass
    for folder in include or []:
        try:
            st = os.lstat(folder)
        except OSError:
            continue
        if stat.S_ISDIR(st.st_mode) and not stat.S_ISLNK(st.st_mode):
            try:
                walk(folder, st.st_dev, _identity(os.path.dirname(folder)), keep_dir=True)
            except OSError:
                continue
    _sidecars_first(result)
    return result


# Operácie idú cez otvorený nadradený priečinok (dir_fd), ktorého totožnosť (zariadenie + inode) sa overí proti
# plánu: keby niekto medzi plánom a mazaním nahradil niektorý nadradený priečinok odkazom inam (napr. na zdieľanom
# kľúči), cesta by inak viedla mimo vybraných položiek. Windows dir_fd nepozná – tam sa totožnosť priečinka overí
# tesne pred operáciou podľa cesty.
DIR_FD = os.open in os.supports_dir_fd and os.unlink in os.supports_dir_fd and os.rename in os.supports_dir_fd \
    and os.stat in os.supports_dir_fd and not ON_WINDOWS
CHANGED = "súbor sa medzitým zmenil – neprepísaný"


class _Parent:
    """Nadradený priečinok položky, overený proti plánu. name = meno položky v ňom."""

    def __init__(self, item: Item) -> None:
        self.folder, self.name = os.path.split(item.path)
        self.fd: int | None = None
        if DIR_FD:
            self.fd = os.open(self.folder, os.O_RDONLY | getattr(os, "O_DIRECTORY", 0) | getattr(os, "O_CLOEXEC", 0))
            st = os.fstat(self.fd)
        else:
            st = os.stat(self.folder)
        if (st.st_dev, st.st_ino) != item.parent:
            self.close()
            raise OSError(T("priečinok sa medzitým zmenil – vynechané"))

    def close(self) -> None:
        if self.fd is not None:
            os.close(self.fd)
            self.fd = None

    def check_again(self, item: Item) -> None:
        """Windows: tesne pred operáciou ešte raz (bez dir_fd sa to inak nedá)."""
        if self.fd is None and _identity(self.folder) != item.parent:
            raise OSError(T("priečinok sa medzitým zmenil – vynechané"))

    def lstat(self, name: str) -> os.stat_result:
        if self.fd is not None:
            return os.stat(name, dir_fd=self.fd, follow_symlinks=False)
        return os.lstat(os.path.join(self.folder, name))

    def open(self, name: str, flags: int) -> int:
        if self.fd is not None:
            return os.open(name, flags, dir_fd=self.fd)
        return os.open(os.path.join(self.folder, name), flags)

    def rename(self, old: str, new: str) -> None:
        if self.fd is not None:
            os.rename(old, new, src_dir_fd=self.fd, dst_dir_fd=self.fd)
        else:
            os.rename(os.path.join(self.folder, old), os.path.join(self.folder, new))

    def unlink(self, name: str, is_dir: bool = False) -> None:
        if self.fd is not None:
            (os.rmdir if is_dir else os.unlink)(name, dir_fd=self.fd)
        else:
            (os.rmdir if is_dir else os.unlink)(os.path.join(self.folder, name))

    def random_name(self) -> str:
        for _ in range(20):
            candidate = secrets.token_hex(8)
            try:
                self.lstat(candidate)
            except FileNotFoundError:
                return candidate
        raise OSError(T("nenašlo sa voľné náhodné meno"))


def _same(st: os.stat_result, item: Item) -> bool:
    if st.st_dev != item.dev:
        return False
    # Prázdne súbory nemajú na FAT/exFAT a diskoch cez FUSE stále číslo (inode): pri prázdnom bežnom
    # súbore (len na takom systéme) v tom istom, už overenom priečinku preto iné číslo nevadí – nie je v ňom obsah, o ktorý by sa prišlo.
    return st.st_ino == item.ino or (item.kind == "file" and item.size == 0 and stat.S_ISREG(st.st_mode) and st.st_size == 0
                                     and unstable_inodes(os.path.dirname(item.path)))


def _gone(parent: "_Parent") -> bool:
    try:
        parent.lstat(parent.name)
    except FileNotFoundError:
        return True
    except OSError:
        return False
    return False


def _overwrite(parent: _Parent, item: Item, progress: Callable[[int], None], cancelled: Callable[[], bool]) -> None:
    # O_NONBLOCK: keby medzi kontrolou a otvorením niekto podstrčil rúru (FIFO), open nezamrzne (pre bežný súbor
    # nič nemení). Windows: O_NOFOLLOW nie je – odkaz vylúči lstat nižšie a kontrola zariadenia + inode po otvorení.
    flags = os.O_WRONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_CLOEXEC", 0) | getattr(os, "O_BINARY", 0) \
        | getattr(os, "O_NONBLOCK", 0)
    st = parent.lstat(parent.name)
    if not stat.S_ISREG(st.st_mode) or _is_reparse(st) or not _same(st, item):
        raise OSError(T(CHANGED))
    fd = parent.open(parent.name, flags)
    try:
        fst = os.fstat(fd)
        if not stat.S_ISREG(fst.st_mode) or not _same(fst, item):
            raise OSError(T(CHANGED))
        if fst.st_nlink > 1:
            raise OSError(T("súbor má medzitým ďalšie meno (pevný odkaz) – neprepísaný"))
        size = fst.st_size
        written = 0
        os.lseek(fd, 0, os.SEEK_SET)
        try:
            while written < size:
                if cancelled():
                    raise Cancelled(written)
                block = os.urandom(min(CHUNK, size - written))
                view = memoryview(block)
                while view:
                    count = os.write(fd, view)
                    view = view[count:]
                    written += count
                    progress(count)
            _sync(fd)
            os.ftruncate(fd, 0)
            _sync(fd)
        except OSError as error:
            if written:
                raise Damaged(error.errno, error.strerror or str(error)) from error
            raise
    finally:
        os.close(fd)


def _remove(parent: _Parent, item: Item, scrub: bool = True) -> None:
    """Overí, že meno v priečinku je stále tá istá položka (zariadenie + inode, aj pri odkaze), a zmaže ju. scrub
    (prepisovanie): predtým ju premenuje na náhodné meno, aby pôvodné meno neostalo v adresári. Bez neho (obyčajné
    zmazanie) sa maže pod pôvodným menom – prerušené mazanie tak nenechá súbory s náhodnými menami."""
    st = parent.lstat(parent.name)
    changed = T(CHANGED) if scrub else T("medzitým sa zmenil, nezmazaný")
    if item.kind == "link":
        if not (stat.S_ISLNK(st.st_mode) or _is_reparse(st)) or not _same(st, item):
            raise OSError(changed)
    elif not _same(st, item) or stat.S_ISLNK(st.st_mode):
        raise OSError(changed)
    is_dir = item.kind == "dir"
    if item.kind == "link" and _is_reparse(st) and stat.S_ISDIR(st.st_mode):
        is_dir = True   # Windows: spojenie (junction) na priečinok sa maže ako priečinok, cieľ ostane
    if not scrub:
        parent.check_again(item)
        parent.unlink(parent.name, is_dir)
        return
    target = parent.random_name()
    parent.check_again(item)
    parent.rename(parent.name, target)
    try:
        parent.unlink(target, is_dir)
    except BaseException:
        # Napr. do priečinka medzitým pribudol súbor (alebo Ctrl+C): vráti sa pôvodné meno, nech položka nezostane
        # pod náhodným – len ak to meno medzitým nikto nezabral (rename by ho inak potichu nahradil).
        try:
            parent.lstat(parent.name)
        except FileNotFoundError:
            try:
                parent.rename(target, parent.name)
            except OSError:
                pass
        except OSError:
            pass
        raise


def run(the_plan: Plan, progress: Callable[[int, str], None] | None = None,
        cancelled: Callable[[], bool] = lambda: False, overwrite: bool = True) -> tuple[list[str], str | None]:
    """Vykoná plán. progress(bajty_spolu, aktuálna_cesta). Vráti (chyby, poškodený) – poškodený je súbor,
    ktorý sa pri zrušení alebo chybe disku stihol prepísať len čiastočne (dáta sú už zničené, meno ostalo).
    overwrite=False: len zmaže (rovnaké pravidlá – bez odkazov, bez iných diskov), pre „zmazať natrvalo“."""
    errors: list[str] = []
    done = 0
    for item in the_plan.items:
        if cancelled():
            return errors, None

        def step(count: int, path: str = item.path) -> None:
            nonlocal done
            done += count
            if progress:
                progress(done, path)

        parent = None
        try:
            parent = _Parent(item)
            if item.kind == "file" and overwrite:
                try:
                    _overwrite(parent, item, step, cancelled)
                except Cancelled as stop:
                    # Zrušené pred prvým blokom: súbor je nedotknutý, nehlási sa ako poškodený.
                    return errors, (item.path if stop.written else None)
                except Damaged as error:
                    errors.append(f"{item.path}: {error.strerror or error}")
                    return errors, item.path
                # Skrátený na nulu: na FAT/exFAT tým dostane iné číslo (inode), preto sa ďalej overuje ako prázdny.
                item = replace(item, size=0)
            # Odkaz, špeciálny súbor, druhé meno pevného odkazu: zmaže sa len meno, obsah sa neprepisuje.
            _remove(parent, item, scrub=overwrite)
        except OSError as error:
            if not (item.path in the_plan.sidecars and parent is not None and _gone(parent)):
                errors.append(f"{item.path}: {error.strerror or error}")
        finally:
            if parent is not None:
                parent.close()
        if progress and item.kind != "file":
            progress(done, item.path)
    return errors, None


# MARK: - Do Koša (rscc rm bez voľby)

def move_to_trash(paths: list[str], engine: str | None = None) -> list[str]:
    """Presunie položky do Koša systému. Vráti chyby. macOS: jadro appky (--trash), Linux: gio trash,
    Windows: SHFileOperationW s možnosťou vrátenia."""
    errors: list[str] = []
    if ON_MAC:
        if not engine:
            return [T("Kôš: chýba jadro appky – použite --permanent")]
        done = subprocess.run([engine, "--trash", *paths], capture_output=True, text=True)  # console-ok: not on Windows (macOS engine)
        return [line for line in done.stdout.splitlines() if line.strip()] or ([done.stderr.strip()] if done.returncode else [])
    if ON_WINDOWS:
        import ctypes
        from ctypes import wintypes

        class Op(ctypes.Structure):
            _fields_ = [("hwnd", wintypes.HWND), ("wFunc", wintypes.UINT), ("pFrom", wintypes.LPCWSTR),
                        ("pTo", wintypes.LPCWSTR), ("fFlags", ctypes.c_uint16), ("fAnyOperationsAborted", wintypes.BOOL),
                        ("hNameMappings", ctypes.c_void_p), ("lpszProgressTitle", wintypes.LPCWSTR)]
        for path in paths:
            # Na kľúči, karte a sieťovom disku Kôš nie je – Windows by položku potichu zmazal natrvalo.
            drive = os.path.splitdrive(os.path.abspath(path))[0]
            if not drive or ctypes.windll.kernel32.GetDriveTypeW(drive + "\\") != 3:   # 3 = DRIVE_FIXED
                errors.append(f"{path}: {T('na tomto disku Kôš nie je – použite --permanent')}")
                continue
            # FO_DELETE (3) s FOF_ALLOWUNDO (0x40) | FOF_NOCONFIRMATION (0x10) | FOF_SILENT (0x4) | FOF_NOERRORUI (0x400)
            # | FOF_WANTNUKEWARNING (0x4000): keď by sa položka do Koša nezmestila, Windows sa opýta, nezmaže ju potichu.
            op = Op(None, 3, os.path.abspath(path) + "\0", None, 0x40 | 0x10 | 0x4 | 0x400 | 0x4000, False, None, None)
            code = ctypes.windll.shell32.SHFileOperationW(ctypes.byref(op))
            if code or op.fAnyOperationsAborted:
                errors.append(f"{path}: {T('do Koša sa nedá presunúť')} ({code})")
        return errors
    import shutil
    gio = shutil.which("gio")
    if not gio:
        return [T("Kôš: chýba príkaz gio – použite --permanent")]
    for path in paths:
        done = subprocess.run([gio, "trash", "--", path], capture_output=True, text=True)  # console-ok: not on Windows (gio)
        if done.returncode:
            errors.append(f"{path}: {done.stderr.strip() or T('do Koša sa nedá presunúť')}")
    return errors


def remove_permanently(paths: list[str]) -> list[str]:
    """Zmaže natrvalo (priečinky aj s obsahom) s rovnakými pravidlami ako prepisovanie: odkaz sa zmaže sám
    (cieľ ostane) a do iného disku pripojeného vnútri priečinka sa nevstupuje."""
    the_plan = plan(paths)
    errors, _ = run(the_plan, overwrite=False)
    return the_plan.problems + errors


# MARK: - Kôš na tom istom disku

def mount_root(path: str) -> str:
    path = os.path.abspath(path)
    while not os.path.ismount(path):
        parent = os.path.dirname(path)
        if parent == path:
            break
        path = parent
    return path


def trash_folders(path: str) -> list[str]:
    """Kôš tohto používateľa na disku, kde leží `path` (USB kľúč, karta): macOS .Trashes/<uid>,
    Linux .Trash-<uid>. Na systémovom disku sa Kôš nehľadá (je v domovskom priečinku a patrí k systému)."""
    if ON_WINDOWS:
        return []
    root = mount_root(path)
    if root == "/" or root == mount_root(str(Path.home())):
        return []
    uid = os.getuid()
    try:
        root_dev = os.lstat(root).st_dev
    except OSError:
        return []

    def real_dirs(*parts: str) -> str | None:
        """Každá časť cesty od koreňa disku musí byť skutočný priečinok na tom istom disku (nie odkaz inam)."""
        path = root
        for part in parts:
            path = os.path.join(path, part)
            try:
                st = os.lstat(path)
            except OSError:
                return None
            if not stat.S_ISDIR(st.st_mode) or stat.S_ISLNK(st.st_mode) or st.st_dev != root_dev:
                return None
        return path if os.lstat(path).st_uid == uid else None
    found = []
    # Linux: obsah je v files/ a info/ – tie dva priečinky ostanú (správca súborov ich čaká).
    for parts in ((".Trashes", str(uid)), (f".Trash-{uid}", "files"), (f".Trash-{uid}", "info")):
        folder = real_dirs(*parts)
        if folder:
            found.append(folder)
    return found


def trash_summary(path: str) -> tuple[list[str], int, int]:
    """(priečinky Koša, počet položiek, bajty)."""
    folders = trash_folders(path)
    if not folders:
        return [], 0, 0
    content = plan([], include=folders)
    count = len([i for i in content.items if i.kind != "dir"])
    return folders, count, content.total


# MARK: - Druh disku

NETWORK_FS = {"nfs", "nfs4", "cifs", "smb", "smb2", "smb3", "smbfs", "afpfs", "webdav", "davfs", "fuse.sshfs", "sshfs",
              "fuse.gvfsd-fuse", "9p", "fuse.rclone", "ceph", "glusterfs", "fuse.glusterfs"}
COW_FS = {"btrfs", "zfs", "bcachefs", "apfs", "refs"}
CLOUD_PARTS = ("/Library/Mobile Documents/", "/Library/CloudStorage/", "/Dropbox/", "/OneDrive", "/Google Drive/",
               "/iCloudDrive/", "/pCloudDrive/", "/MEGA/", "/Nextcloud/", "/ownCloud/")


@dataclass
class DiskInfo:
    kind: str = "unknown"       # "flash" (USB kľúč, karta), "hdd", "ssd", "network", "unknown"
    fs: str = ""
    encrypted: bool | None = None
    cow: bool = False
    cloud: bool = False
    label: str = ""


def _linux_mount(path: str) -> tuple[str, str, str]:
    """(prípojný bod, typ súborového systému, zariadenie) z /proc/self/mountinfo – najdlhšia zhoda."""
    best = ("", "", "")
    real = os.path.realpath(path)
    try:
        lines = Path("/proc/self/mountinfo").read_text().splitlines()
    except OSError:
        return best
    for line in lines:
        left, _, right = line.partition(" - ")
        fields = left.split()
        tail = right.split()
        if len(fields) < 5 or len(tail) < 2:
            continue
        point = fields[4].replace("\\040", " ").replace("\\011", "\t").replace("\\134", "\\")
        if (real == point or real.startswith(point.rstrip("/") + "/")) and len(point) >= len(best[0]):
            best = (point, tail[0], tail[1])
    return best


def _linux_block(device: str) -> dict:
    """Vlastnosti blokového zariadenia zo /sys: rotational, removable, usb, mmc, crypt."""
    info = {"rotational": None, "removable": False, "usb": False, "mmc": False, "crypt": False}
    if not device.startswith("/dev/"):
        return info
    name = os.path.basename(os.path.realpath(device))
    sys_dev = Path("/sys/class/block") / name
    if not sys_dev.exists():
        return info
    # Zašifrovaný oddiel (LUKS): dm-N s uuid CRYPT-…; vlastnosti disku sa berú z toho, nad čím leží.
    def disks(node: Path, depth: int = 0) -> list[Path]:
        uuid = node / "dm" / "uuid"
        if uuid.exists():
            try:
                if uuid.read_text().startswith("CRYPT-"):
                    info["crypt"] = True
            except OSError:
                pass
        slaves = node / "slaves"
        children = list(slaves.iterdir()) if slaves.is_dir() else []
        if children and depth < 8:
            return [d for child in children for d in disks(Path("/sys/class/block") / child.name, depth + 1)]
        return [node]
    for node in disks(sys_dev):
        real = os.path.realpath(node)
        whole = Path(real).parent if (Path(real) / "partition").exists() else Path(real)
        info["usb"] = info["usb"] or "/usb" in real
        info["mmc"] = info["mmc"] or whole.name.startswith("mmcblk")
        try:
            info["removable"] = info["removable"] or (whole / "removable").read_text().strip() == "1"
        except OSError:
            pass
        try:
            rotational = (whole / "queue" / "rotational").read_text().strip() == "1"
            info["rotational"] = rotational if info["rotational"] is None else (info["rotational"] and rotational)
        except OSError:
            pass
    return info


def _mac_info(path: str) -> dict:
    import plistlib
    try:
        out = subprocess.run(["diskutil", "info", "-plist", mount_root(path)], capture_output=True, timeout=10).stdout  # console-ok: not on Windows (diskutil)
        return plistlib.loads(out) if out else {}
    except (OSError, subprocess.SubprocessError, ValueError):
        return {}


def _mac_mount_type(point: str) -> str:
    try:
        out = subprocess.run(["mount"], capture_output=True, text=True, timeout=10).stdout  # console-ok: not on Windows (mount)
    except (OSError, subprocess.SubprocessError):
        return ""
    for line in out.splitlines():
        head, sep, rest = line.rpartition(" (")
        if sep and head.endswith(" on " + point):
            return rest.split(",")[0].strip().lower()
    return ""


def _windows_info(path: str) -> DiskInfo:
    import ctypes
    from ctypes import wintypes
    info = DiskInfo()
    drive = os.path.splitdrive(os.path.abspath(path))[0]
    if not drive:
        return info
    kernel = ctypes.windll.kernel32
    kind = kernel.GetDriveTypeW(drive + "\\")
    fs_name = ctypes.create_unicode_buffer(64)
    if kernel.GetVolumeInformationW(drive + "\\", None, 0, None, None, None, fs_name, 64):
        info.fs = fs_name.value.lower()
    if kind == 4:  # DRIVE_REMOTE
        info.kind = "network"
        return info
    if kind == 2:  # DRIVE_REMOVABLE
        info.kind = "flash"
        return info
    # Seek penalty: HDD má, SSD nie (IOCTL_STORAGE_QUERY_PROPERTY bez práv správcu, prístup 0).
    handle = kernel.CreateFileW(f"\\\\.\\{drive}", 0, 3, None, 3, 0, None)
    if handle in (-1, 0, ctypes.c_void_p(-1).value):
        return info
    try:
        class Query(ctypes.Structure):
            _fields_ = [("PropertyId", wintypes.DWORD), ("QueryType", wintypes.DWORD), ("Extra", ctypes.c_byte * 1)]

        class Penalty(ctypes.Structure):
            _fields_ = [("Version", wintypes.DWORD), ("Size", wintypes.DWORD), ("IncursSeekPenalty", ctypes.c_ubyte)]
        query = Query(7, 0)
        answer = Penalty()
        returned = wintypes.DWORD()
        if kernel.DeviceIoControl(handle, 0x2D1400, ctypes.byref(query), ctypes.sizeof(query),
                                  ctypes.byref(answer), ctypes.sizeof(answer), ctypes.byref(returned), None):
            info.kind = "hdd" if answer.IncursSeekPenalty else "ssd"
    finally:
        kernel.CloseHandle(handle)
    return info


def disk_info(path: str) -> DiskInfo:
    """Druh disku pod `path` – aby okno vedelo úprimne povedať, nakoľko prepísanie pomôže."""
    real = os.path.realpath(path)
    cloud = any(part in real + "/" for part in CLOUD_PARTS)
    if ON_WINDOWS:
        info = _windows_info(path)
        info.cow = info.fs in COW_FS
        info.cloud = cloud
        return info
    if ON_MAC:
        data = _mac_info(path)
        info = DiskInfo(fs=str(data.get("FilesystemType", "")).lower(), cloud=cloud)
        if not data:
            # Sieťové disky diskutil nepozná – typ povie `mount`.
            fs = _mac_mount_type(mount_root(path))
            info.fs = fs
            info.kind = "network" if fs in ("smbfs", "nfs", "afpfs", "webdav", "macfuse", "osxfuse") else "unknown"
            return info
        protocol = str(data.get("BusProtocol", ""))
        if protocol == "Secure Digital" or (protocol == "USB" and data.get("RemovableMedia")):
            info.kind = "flash"
        elif data.get("SolidState"):
            info.kind = "ssd"
        else:
            info.kind = "hdd"
        info.encrypted = bool(data.get("FileVault") or data.get("Encryption"))
        info.cow = info.fs in COW_FS
        return info
    point, fs, device = _linux_mount(path)
    info = DiskInfo(fs=fs, cloud=cloud)
    if fs in NETWORK_FS or fs.startswith("fuse.") and fs not in ("fuse.exfat", "fuse.ntfs-3g", "fuseblk"):
        info.kind = "network" if fs in NETWORK_FS else "unknown"
        return info
    block = _linux_block(device)
    info.encrypted = block["crypt"]
    info.cow = fs in COW_FS
    if block["mmc"] or (block["usb"] and block["rotational"] is not True) or (block["removable"] and block["rotational"] is not True):
        info.kind = "flash"
    elif block["rotational"] is True:
        info.kind = "hdd"
    elif block["rotational"] is False:
        info.kind = "ssd"
    return info


def advice(info: DiskInfo) -> tuple[list[str], list[str]]:
    """(varovania, dobré správy) pre potvrdzovací dialóg – rovnaké texty ako v okne na macOS."""
    warnings: list[str] = []
    good: list[str] = []
    fs = f" ({info.fs})" if info.fs else ""
    if info.kind == "network":
        warnings.append(T("Disk: sieťový disk%s. Server si môže držať staršie verzie alebo snapshoty a prepisuje sa cez sieť – nedá sa zaručiť, že sa súbor nedá obnoviť.") % fs)
    elif info.kind == "ssd":
        warnings.append(T("Disk: SSD%s. Tu prepísanie nezaručí, že sa súbor nedá obnoviť – SSD zapisuje nové dáta inam a pôvodné môžu ostať aj v snapshotoch a zálohách.") % fs)
    elif info.cow:
        warnings.append(T("Disk: súborový systém%s zapisuje nové dáta inam (copy-on-write) a môže mať snapshoty – prepísanie nezaručí, že sa súbor nedá obnoviť.") % fs)
    elif info.kind == "flash":
        good.append(T("Disk: USB kľúč alebo pamäťová karta%s. Súbor sa prepíše náhodnými dátami a zmaže. Bežné záchranné programy ho už neobnovia; laboratórne čítanie čipov to úplne nevylúči.") % fs)
    elif info.kind == "hdd":
        good.append(T("Disk: pevný disk (HDD)%s. Súbor sa prepíše náhodnými dátami a zmaže – bežné ani odborné záchranné programy ho už neobnovia.") % fs)
    else:
        warnings.append(T("Druh disku sa nepodarilo zistiť%s. Na USB kľúči, karte a pevnom disku prepísanie funguje; na SSD a sieťovom disku nie je spoľahlivé.") % fs)
    if info.cloud:
        warnings.append(T("Priečinok sa synchronizuje do cloudu – služba si môže držať staršie verzie súboru."))
    if info.encrypted and info.kind != "flash":
        good.append(T("Disk je šifrovaný – bežné „Zmazať natrvalo“ tu stačí."))
    return warnings, good


def unreliable(info: DiskInfo) -> bool:
    """Na takom disku prepísanie nič nezaručuje (tlačidlo „… aj tak“, ponuka „Len zmazať natrvalo“)."""
    return info.kind in ("ssd", "network", "unknown") or info.cow or info.cloud


def captcha() -> tuple[str, int]:
    """Malý súčet na potvrdenie (dve jednociferné čísla) – (otázka, výsledok)."""
    a = secrets.randbelow(8) + 2
    b = secrets.randbelow(8) + 2
    return f"{a} + {b} =", a + b
