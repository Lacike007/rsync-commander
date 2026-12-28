"""„Zálohy na disk“: logika okna pre Linux a Windows bez Qt (model, kontroly priečinkov, pripojené disky, čo spraviť po
pripojení, spustenie po prihlásení). Kontroly a voľby behu sú zrkadlom DiskBackup.swift (macOS); upratovanie starších
verzií robí jadro (`--prune-versions`). Testuje backup_selftest.py, okná qt_selftest.py.

Disk sa spozná podľa identifikátora súborového systému (Linux UUID, Windows sériové číslo zväzku + súborový systém),
nikdy podľa mena ani cesty. Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_backup.T = …).
"""
from __future__ import annotations

import datetime
import json
import math
import os
import re
import stat
import sys
import threading
import time
import unicodedata
import uuid
from dataclasses import dataclass, field

ON_WINDOWS = sys.platform == "win32"


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom
    return text


KEY = "diskBackups"
MAX_KEEP = 999
KEEP_CHOICES = (None, 10, 5, 3, 2, 0)   # None = všetky, 0 = nové verzie nevytvárať
VERSIONS_FOLDER = "_verzie"
TRIGGERS = ("auto", "ask", "manual")
STALE_AFTER = 12 * 3600   # po štarte appky sa automatická záloha staršia než toto spustí znova
LOW_SPACE = 0.05


# MARK: - Uložené zálohy -----------------------------------------------------------------------------

@dataclass
class Backup:
    """Záloha na jeden disk; polia v JSON sa volajú ako v DiskBackup.swift, dátumy sú sekundy od roku 1970."""
    volume: str
    name: str
    folder: str
    id: str = field(default_factory=lambda: str(uuid.uuid4()).upper())
    sources: list = field(default_factory=list)
    trigger: str = "auto"
    ejectAfter: bool = False  # noqa: N815 – meno poľa v JSON
    keep: int | None = None
    lastRun: float | None = None  # noqa: N815
    lastSuccess: float | None = None  # noqa: N815
    lastResult: str | None = None  # noqa: N815
    unfinished: bool = False

    OPTIONAL = ("keep", "lastRun", "lastSuccess", "lastResult")

    def json(self) -> dict:
        data = dict(self.__dict__)
        data["sources"] = list(self.sources)
        return {k: v for k, v in data.items() if not (k in self.OPTIONAL and v is None)}

    def copy(self) -> "Backup":
        return Backup(**{**self.__dict__, "sources": list(self.sources)})

    @staticmethod
    def from_json(data) -> "Backup | None":
        """None = poškodená položka (preskočí sa)."""
        def number(value) -> bool:
            return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value)
        if not isinstance(data, dict):
            return None
        if not all(isinstance(data.get(k), str) for k in ("volume", "name", "folder")) or not data["volume"]:
            return None
        item = Backup(data["volume"], data["name"], data["folder"])
        checks = {"id": lambda v: isinstance(v, str) and v != "",
                  "sources": lambda v: isinstance(v, list) and all(isinstance(s, str) for s in v),
                  "trigger": lambda v: v in TRIGGERS,
                  "ejectAfter": lambda v: isinstance(v, bool),
                  "keep": lambda v: v is None or (isinstance(v, int) and not isinstance(v, bool) and 0 <= v <= MAX_KEEP),
                  "lastRun": lambda v: v is None or number(v),
                  "lastSuccess": lambda v: v is None or number(v),
                  "lastResult": lambda v: v is None or isinstance(v, str),
                  "unfinished": lambda v: isinstance(v, bool)}
        for key, ok in checks.items():
            if key in data:
                if not ok(data[key]):
                    return None
                setattr(item, key, data[key])
        item.sources = list(item.sources)
        return item


def load(raw) -> list:
    try:
        items = json.loads(raw) if isinstance(raw, str) else []
    except (ValueError, RecursionError):
        return []
    if not isinstance(items, list):
        return []
    result, seen = [], set()
    for data in items:
        item = Backup.from_json(data)
        if item is not None and item.id not in seen:
            seen.add(item.id)
            result.append(item)
    return result


def dump(items: list) -> str:
    return json.dumps([i.json() for i in items])


# MARK: - Priečinky a voľby behu (ako DiskBackup.swift) ----------------------------------------------

def _control(char: str) -> bool:
    return unicodedata.category(char) in ("Cc", "Cf")


def safe_name(text: str) -> str:
    """Meno počítača ako názov priečinka, ktorý zvládne aj FAT/exFAT."""
    cleaned = "".join("-" if c in '/\\:*?"<>|' or _control(c) or "\ud800" <= c <= "\udfff" else c for c in text)
    return cleaned[:60].strip(" .") or "computer"


def default_folder(computer: str) -> str:
    return "Rsync Commander/" + safe_name(computer)


def is_safe_folder(folder: str) -> bool:
    """Len relatívna cesta bez „..“ – hodnota je z uložených nastavení a zapisuje sa pod ňu."""
    return (bool(folder) and len(folder.encode("utf-8", "replace")) <= 400 and "\\" not in folder and ":" not in folder
            and not any(_control(c) for c in folder)
            and all(part not in ("", ".", "..") for part in folder.split("/")))


def _norm(path: str) -> str:
    path = path.replace("\\", "/")
    while len(path) > 1 and path.endswith("/"):
        path = path[:-1]
    return path


def _inside(path: str, root: str) -> bool:
    """Obe už cez _norm; vo Windowse bez ohľadu na veľkosť písmen."""
    if ON_WINDOWS:
        path, root = path.lower(), root.lower()
    return path == root or path.startswith(root if root.endswith("/") else root + "/")


def source_problem(path: str, existing: list, mount: str | None) -> str | None:
    """Prečo sa priečinok nedá pridať (None = dá sa)."""
    new = _norm(path)
    last = "/" if new == "/" else new.rsplit("/", 1)[-1]
    if not new or not last or last == "/" or last.endswith(":"):
        return T("Celý disk sa zálohovať nedá, vyberte priečinok.")
    if last.lower() == VERSIONS_FOLDER:
        return T("Názov „_verzie“ je vyhradený pre staršie verzie.")
    if mount:
        root = _norm(mount)
        if _inside(new, root):
            return T("Priečinok leží na disku, na ktorý sa zálohuje.")
        if _inside(root, new):   # záloha by zálohovala samu seba
            return T("Priečinok obsahuje disk, na ktorý sa zálohuje.")
    for other in (_norm(p) for p in existing):
        if new == other:
            return T("Tento priečinok sa už zálohuje.")
        if new.startswith(other + "/"):
            return T("Priečinok sa už zálohuje ako súčasť „%s“.") % other
        if other.rsplit("/", 1)[-1].lower() == last.lower():
            return T("Priečinok s názvom „%s“ sa už zálohuje, na disku by sa zmiešali.") % last
    return None


def target(mount: str, folder: str) -> str:
    return mount.replace("\\", "/").rstrip("/") + "/" + folder


def stamp(when: datetime.datetime) -> str:
    return when.strftime("%Y-%m-%d_%H%M")


def options(item: Backup, mount: str, when: datetime.datetime | None = None) -> dict | None:
    """Voľby jedného behu: vždy obyčajné kopírovanie. {"sources", "destination", "backup_dir", "flags"}."""
    if not is_safe_folder(item.folder) or not item.sources:
        return None
    when = when or datetime.datetime.now()
    destination = target(mount, item.folder)
    backup_dir = None
    if item.keep != 0:
        name, number = stamp(when), 1
        base = destination + "/" + VERSIONS_FOLDER + "/"
        while number < 100 and os.path.exists(base + name):   # druhý beh v tej istej minúte
            name = "%s-%02d" % (stamp(when), number)
            number += 1
        backup_dir = VERSIONS_FOLDER + "/" + name
    flags = ["--no-verify"] + (["--backup-dir", backup_dir] if backup_dir else [])
    return {"sources": list(item.sources), "destination": destination, "backup_dir": backup_dir, "flags": flags}


def _is_link(info: os.stat_result) -> bool:
    # Windows: aj prípojný bod priečinka (junction) je bod presmerovania, aj keď vyzerá ako priečinok.
    return stat.S_ISLNK(info.st_mode) or bool(getattr(info, "st_file_attributes", 0) & 0x400)


def prepare(mount: str, folder: str) -> str | None:
    """Pripraví priečinok záloh. Odkaz na ceste by zálohu presmeroval inam, preto sa odmietne."""
    if not is_safe_folder(folder):
        return T("Neplatný priečinok zálohy.")
    path = target(mount, "").rstrip("/")
    for part in folder.split("/"):
        path += "/" + part
        try:
            info = os.lstat(path)
        except FileNotFoundError:
            info = None
        except OSError as error:
            return error.strerror or str(error)
        if info is not None:
            if _is_link(info) or not stat.S_ISDIR(info.st_mode):
                return T("„%s“ nie je obyčajný priečinok, záloha sa nespustila.") % path
        else:
            try:
                os.mkdir(path)
            except OSError as error:
                return error.strerror or str(error)
    return None


# MARK: - Pripojené disky ----------------------------------------------------------------------------

@dataclass
class Volume:
    identity: str          # "" = disk sa nedá spoznať (nedá sa pridať)
    mount: str
    name: str
    kind: str = "disk"     # usb, card, disk
    token: str = ""        # odlíši nové pripojenie toho istého disku (číslo záznamu mountinfo, písmeno)
    device: str = ""       # Linux: major:minor, Windows: písmeno
    disk: int | None = None   # Windows: číslo fyzického disku (vysunutie)

    @property
    def key(self) -> tuple:
        return self.identity, self.token


def kind_title(kind: str) -> str:
    return T("USB kľúč") if kind == "usb" else T("SD karta") if kind == "card" else T("externý disk")


NO_IDENTITY = "disk nemá identifikátor, nedá sa pridať"
SYSTEM_PART_TYPES = {"c12a7328-f81f-11d2-ba4b-00a0c93ec93b",   # EFI
                     "e3c9e316-0b5c-4db8-817d-f92df00215ae",   # Microsoft reserved
                     "de94bba4-06d1-4d40-a16a-bfd50179d6ac",   # Windows recovery
                     "21686148-6449-6e6f-744e-656564454649",   # BIOS boot
                     "0xef"}
SYSTEM_PLACES = ("/", "/usr", "/var", "/boot", "/boot/efi", "/efi")


def _unescape(text: str) -> str:
    return re.sub(r"\\([0-7]{3})", lambda m: chr(int(m.group(1), 8)), text)


def mount_table(text: str) -> list:
    """Záznamy /proc/self/mountinfo: {"id", "device", "root", "mount", "options", "fstype", "source"}."""
    table = []
    for line in text.splitlines():
        left, separator, right = line.partition(" - ")
        head, tail = left.split(), right.split()
        if not separator or len(head) < 6 or len(tail) < 2:
            continue
        options_ = set(head[5].split(",")) | (set(tail[2].split(",")) if len(tail) > 2 else set())
        table.append({"id": head[0], "device": head[2], "root": _unescape(head[3]), "mount": _unescape(head[4]),
                      "options": options_, "fstype": tail[0], "source": _unescape(tail[1])})
    return table


def read_mountinfo(path: str = "/proc/self/mountinfo") -> str:
    try:
        with open(path, encoding="utf-8", errors="surrogateescape") as handle:
            return handle.read()
    except OSError:
        return ""


def _read(path: str) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            return handle.read().strip()
    except OSError:
        return ""


class LinuxSystem:
    """Cesty k systému a otázky na disk; testy dajú vlastné priečinky."""

    def __init__(self, sys_block: str = "/sys/class/block", udev: str = "/run/udev/data", by_uuid: str = "/dev/disk/by-uuid",
                 mountinfo: str = "/proc/self/mountinfo", home: str | None = None, writable=None) -> None:
        self.sys_block, self.udev, self.by_uuid, self.mountinfo = sys_block, udev, by_uuid, mountinfo
        self.home = home if home is not None else os.path.expanduser("~")
        self.writable = writable or (lambda mount: os.access(mount, os.W_OK))
        self.stuck: dict = {}   # prípojný bod → vlákno, ktoré na neodpovedajúcom disku ešte visí

    def kname(self, source: str) -> str:
        return os.path.basename(os.path.realpath(source))

    def properties(self, device: str) -> dict:
        """Vlastnosti z databázy udev (bez roota a bez čítania disku)."""
        found = {}
        for line in _read(os.path.join(self.udev, "b" + device)).splitlines():
            if line.startswith("E:") and "=" in line:
                key, _, value = line[2:].partition("=")
                found[key] = value
        return found

    def uuid_of(self, source: str, properties: dict) -> str:
        if properties.get("ID_FS_UUID"):
            return properties["ID_FS_UUID"]
        wanted = os.path.realpath(source)
        try:
            for name in os.listdir(self.by_uuid):
                if os.path.realpath(os.path.join(self.by_uuid, name)) == wanted:
                    return name
        except OSError:
            pass
        return ""

    def disks(self, kname: str, depth: int = 0) -> list:
        """Priečinky fyzických diskov pod zariadením (šifrovaný a LVM zväzok sa rozbalí cez slaves)."""
        real = os.path.realpath(os.path.join(self.sys_block, kname))
        try:
            slaves = os.listdir(os.path.join(real, "slaves"))
        except OSError:
            slaves = []
        if slaves and depth < 8:
            return [d for slave in slaves for d in self.disks(slave, depth + 1)]
        return [os.path.dirname(real) if os.path.exists(os.path.join(real, "partition")) else real]

    def external(self, disk: str) -> str | None:
        """Druh externého disku ("usb", "card", "disk"), None = vstavaný alebo sa nehodí."""
        name = os.path.basename(disk)
        if name.startswith(("loop", "sr", "ram", "zram", "nbd", "fd")) or not os.path.isdir(disk):
            return None
        removable = _read(os.path.join(disk, "removable")) == "1"
        if name.startswith("mmcblk"):
            return "card" if _read(os.path.join(disk, "device", "type")) == "SD" else None
        if re.search(r"/usb\d*/", disk):
            return "usb" if removable else "disk"
        if "/thunderbolt" in disk or "/firewire" in disk or "/fw" in disk:
            return "disk"
        parent = os.path.dirname(disk)
        while parent and parent != os.path.dirname(parent):
            if _read(os.path.join(parent, "removable")) == "removable":   # Thunderbolt: PCI zariadenie označené ako vymeniteľné
                return "disk"
            parent = os.path.dirname(parent)
        return "usb" if removable else None

    def answers(self, mount: str, limit: float = 3.0) -> bool:
        """Dá sa na disk zapisovať? Disk, ktorý neodpovie, sa vynechá a nepýta sa ho, kým prvá otázka visí."""
        old = self.stuck.get(mount)
        if old is not None and old.is_alive():
            return False
        box: list = []
        thread = threading.Thread(target=lambda: box.append(bool(self.writable(mount))), daemon=True)
        thread.start()
        thread.join(limit)
        if thread.is_alive():
            self.stuck[mount] = thread
            return False
        self.stuck.pop(mount, None)
        return bool(box and box[0])

    def volumes(self) -> list:
        table = mount_table(read_mountinfo(self.mountinfo))
        system: set = set()
        for entry in table:
            if entry["mount"] in SYSTEM_PLACES and entry["source"].startswith("/dev/"):
                system.update(self.disks(self.kname(entry["source"])))
        # Jeden záznam na zariadenie: bind a ďalšie pripojenia toho istého zväzku nie sú „dva disky“.
        chosen: dict = {}
        for entry in table:
            old = chosen.get(entry["source"])
            if entry["source"].startswith("/dev/") and (old is None or len(entry["root"]) < len(old["root"])):
                chosen[entry["source"]] = entry
        result = []
        for source, entry in chosen.items():
            mount = entry["mount"]
            if mount in SYSTEM_PLACES or mount.startswith(("/boot/", "/efi/", "/var/", "/usr/", "/snap/")):
                continue
            if "ro" in entry["options"] or entry["fstype"] in ("iso9660", "squashfs", "swap"):
                continue
            if self.home == mount or self.home.startswith(mount.rstrip("/") + "/"):
                continue
            disks = self.disks(self.kname(source))
            kinds = [self.external(d) for d in disks]
            if not disks or any(k is None for k in kinds) or system.intersection(disks):
                continue
            device = entry["device"]
            properties = self.properties(device)
            if not properties:   # btrfs má v mountinfo vymyslené číslo zariadenia
                number = _read(os.path.join(self.sys_block, self.kname(source), "dev"))
                if number:
                    device, properties = number, self.properties(number)
            if properties.get("ID_PART_ENTRY_TYPE", "").lower() in SYSTEM_PART_TYPES:
                continue
            if not self.answers(mount):
                continue
            label = properties.get("ID_FS_LABEL_ENC", "")
            label = re.sub(r"\\x([0-9a-fA-F]{2})", lambda m: chr(int(m.group(1), 16)), label)
            try:   # \xHH sú bajty UTF-8
                label = label.encode("latin-1").decode("utf-8")
            except UnicodeError:
                pass
            name = label or properties.get("ID_FS_LABEL") or os.path.basename(mount.rstrip("/")) or mount
            result.append(Volume(self.uuid_of(source, properties), mount, name, kinds[0], entry["id"], entry["device"]))
        return sorted(result, key=lambda v: (v.name.lower(), v.mount))

    def still_there(self, volume: Volume) -> bool:
        """Je na tom istom mieste stále ten istý disk? Len z tabuľky pripojení a udev, na disk sa nesiaha."""
        current = None
        for entry in mount_table(read_mountinfo(self.mountinfo)):
            if entry["mount"] == volume.mount:
                current = entry   # viditeľný je posledný záznam na tom mieste
        if current is None or current["device"] != volume.device:
            return False
        properties = self.properties(current["device"])
        if not properties:
            number = _read(os.path.join(self.sys_block, self.kname(current["source"]), "dev"))
            properties = self.properties(number) if number else {}
        return self.uuid_of(current["source"], properties) == volume.identity


class WindowsSystem:
    """GetVolumeInformationW: sériové číslo zväzku a súborový systém; vymeniteľnosť z rsc_devices.WindowsEject."""
    FILE_READ_ONLY_VOLUME = 0x00080000

    def __init__(self, listing=None, information=None) -> None:
        self.listing = listing or self._listing
        self.information = information or self._information

    @staticmethod
    def _listing() -> list:
        import rsc_devices
        found = rsc_devices.WindowsEject.volumes()
        kernel = rsc_devices.WindowsEject._load()["k32"]   # argtypes GetDriveTypeW nastavuje _load
        for volume in found:   # 2 = DRIVE_REMOVABLE (USB kľúč, karta); inak externý disk
            volume["type_removable"] = kernel.GetDriveTypeW(volume["letter"] + ":\\") == 2
        return found

    @staticmethod
    def _information(root: str):
        """(sériové číslo, príznaky, súborový systém, meno) alebo None."""
        import ctypes
        import rsc_devices
        kernel = rsc_devices.WindowsEject._load()["k32"]   # argtypes GetVolumeInformationW nastavuje _load
        label, system = ctypes.create_unicode_buffer(261), ctypes.create_unicode_buffer(261)
        serial, longest, flags = ctypes.c_uint32(0), ctypes.c_uint32(0), ctypes.c_uint32(0)
        if not kernel.GetVolumeInformationW(root, label, 261, ctypes.byref(serial), ctypes.byref(longest), ctypes.byref(flags),
                                            system, 261):
            return None
        return serial.value, flags.value, system.value, label.value

    @staticmethod
    def mask() -> int:
        import rsc_devices
        import ctypes
        kernel = rsc_devices.WindowsEject._load()["k32"]
        kernel.GetLogicalDrives.argtypes = []
        kernel.GetLogicalDrives.restype = ctypes.c_uint32
        return kernel.GetLogicalDrives()

    def signature(self) -> tuple:
        """Lacná kontrola zmeny: písmená a sériové čísla miestnych diskov (sieťových a optických sa nepýta)."""
        import rsc_devices
        kernel = rsc_devices.WindowsEject._load()["k32"]
        mask, found = self.mask(), []
        for index in range(26):
            if mask & (1 << index):
                root = chr(ord("A") + index) + ":\\"
                if kernel.GetDriveTypeW(root) in (2, 3):   # vymeniteľný, pevný
                    info = self.information(root)
                    found.append((root, info[0] if info else None))
        return tuple(found)

    def identity(self, root: str) -> str:
        info = self.information(root)
        if not info or not info[0] or not info[2]:
            return ""
        return "%08X-%s" % (info[0], info[2].upper())

    def volumes(self) -> list:
        result = []
        for found in self.listing():
            if not found.get("removable"):
                continue
            letter = found["letter"]
            root = letter + ":\\"
            info = self.information(root)
            if not info or info[1] & self.FILE_READ_ONLY_VOLUME:
                continue
            identity = "%08X-%s" % (info[0], info[2].upper()) if info[0] and info[2] else ""
            result.append(Volume(identity, root, info[3] or found.get("label") or "%s:" % letter,
                                 "usb" if found.get("type_removable", True) else "disk", letter, letter, found.get("disk")))
        return result

    def still_there(self, volume: Volume) -> bool:
        return bool(volume.identity) and self.identity(volume.mount) == volume.identity


def system():
    return WindowsSystem() if ON_WINDOWS else LinuxSystem()


# MARK: - Čo spraviť po pripojení ---------------------------------------------------------------------

class Watcher:
    """Porovná pripojené disky s predošlým stavom. Vracia akcie (druh, údaj):
    ("run", Backup) spustiť hneď, ("ask_run", Backup) opýtať sa, ("new", Volume) otázka o novom disku,
    ("duplicate", Backup) dva disky s rovnakým identifikátorom, ("gone", identifikátor) disk zmizol."""

    def __init__(self) -> None:
        self.seen: set | None = None   # None = ešte sa nepozeralo (štart appky)

    def observe(self, volumes: list, items: list, ask_new: bool, ignored: set, now: float | None = None) -> list:
        now = time.time() if now is None else now
        current = {v.key for v in volumes if v.identity}
        start = self.seen is None
        before = self.seen or set()
        self.seen = current
        identities = {v.identity for v in volumes if v.identity}
        actions = [("gone", identity) for identity in sorted({k[0] for k in before} - identities)]
        configured = {i.volume: i for i in items}
        done: set = set()
        for volume in volumes:
            if not volume.identity or volume.key in before or volume.identity in done:
                continue
            done.add(volume.identity)
            item = configured.get(volume.identity)
            if item is None:
                if not start and ask_new and volume.identity not in ignored:
                    actions.append(("new", volume))
                continue
            if sum(1 for v in volumes if v.identity == volume.identity) > 1:
                actions.append(("duplicate", item))
            elif start:
                stale = item.lastSuccess is None or now - item.lastSuccess > STALE_AFTER
                if item.trigger == "auto" and (item.unfinished or stale):
                    actions.append(("run", item))
            elif item.trigger == "auto":
                actions.append(("run", item))
            elif item.trigger == "ask":
                actions.append(("ask_run", item))
        return actions


DUPLICATE_TEXT = "Sú pripojené dva disky s rovnakým identifikátorom, záloha sa nespustila. Jeden z nich odpojte."


def find(volumes: list, identity: str) -> tuple:
    """(zväzok, None) alebo (None, prečo sa nedá zálohovať)."""
    matching = [v for v in volumes if v.identity == identity]
    if not matching:
        return None, T("Disk nie je pripojený.")
    if len(matching) > 1:
        return None, T(DUPLICATE_TEXT)
    return matching[0], None


def plan(item: Backup, volumes: list, when: datetime.datetime | None = None) -> dict:
    """Všetko, čo sa pred štartom pýta disku (beží mimo vlákna okna):
    {"error": text} alebo {"volume", "sources", "missing", "destination", "flags"}."""
    volume, problem = find(volumes, item.volume)
    if problem:
        return {"error": problem}
    problem = prepare(volume.mount, item.folder)
    if problem:
        return {"error": problem}
    present, missing = [], []
    mount = _norm(os.path.realpath(volume.mount))
    for source in item.sources:
        if not os.path.exists(source):
            missing.append(source)
            continue
        real = _norm(os.path.realpath(source))
        if _inside(real, mount) or _inside(mount, real):   # odkaz alebo nové pripojenie: záloha by zálohovala samu seba
            return {"error": T("Priečinok leží na disku, na ktorý sa zálohuje.") if _inside(real, mount)
                    else T("Priečinok obsahuje disk, na ktorý sa zálohuje.")}
        present.append(source)
    if not present:
        return {"error": T("Žiadny zo zálohovaných priečinkov sa nenašiel.")}
    chosen = options(Backup(item.volume, item.name, item.folder, sources=present, keep=item.keep), volume.mount, when)
    if chosen is None:
        return {"error": T("Neplatný priečinok zálohy.")}
    return {"volume": volume, "sources": present, "missing": missing, "destination": chosen["destination"], "flags": chosen["flags"]}


def outcome(result: dict, error_lines: list | None, gone: bool) -> tuple:
    """Koniec behu → (úspech, text). `gone` = disk medzitým zmizol."""
    if result.get("ok") and not gone:
        return True, T("Záloha je hotová.")
    if gone:
        return False, T("Nedokončená: disk bol odpojený. Dokončí sa pri ďalšom pripojení.")
    if result.get("state") == "cancelled":
        return False, T("Nedokončená: záloha bola zrušená.")
    lines = [result.get("error") or "", result.get("text") or "", *(error_lines or [])]
    if any("No space left" in line or "not enough space" in line.lower() for line in lines) or result.get("rsyncStatus") == 11:
        return False, T("Nedokončená: na disku nie je dosť miesta. Uvoľnite miesto a spustite zálohu znova.")
    return False, T("Nedokončená: %s") % (result.get("error") or result.get("text") or "?")


# MARK: - Popisy -------------------------------------------------------------------------------------

def when_text(stamp_: float, now: float | None = None) -> str:
    """„dnes 12:04“, „včera 7:30“, „pred 9 dňami“, „14. 12. 2026“."""
    try:
        then = datetime.datetime.fromtimestamp(stamp_)
        today = datetime.datetime.fromtimestamp(time.time() if now is None else now).date()
    except (OverflowError, OSError, ValueError):
        return "?"
    days = (today - then.date()).days
    if days == 0:
        return T("dnes %s") % then.strftime("%H:%M")
    if days == 1:
        return T("včera")
    if 1 < days <= 14:
        return T("pred %d dňami") % days
    return "%d. %d. %d" % (then.day, then.month, then.year)


def state_text(item: Backup, connected: bool, running: bool, now: float | None = None) -> str:
    parts = [T("pripojený") if connected else T("nepripojený")]
    if running:
        parts.append(T("zálohuje sa…"))
    elif item.unfinished:
        parts.append(T("nedokončená"))
    elif item.lastSuccess is not None:
        parts.append(when_text(item.lastSuccess, now))
    return " · ".join(parts)


def folder_size(path: str, cancelled=lambda: False) -> int | None:
    """Súčet veľkostí súborov; odkazy sa nesledujú. None = zrušené alebo priečinok nie je."""
    total, todo = 0, [path]
    if not os.path.isdir(path):
        return None
    while todo:
        if cancelled():
            return None
        try:
            with os.scandir(todo.pop()) as entries:
                for entry in entries:
                    try:
                        if entry.is_dir(follow_symlinks=False):
                            todo.append(entry.path)
                        elif entry.is_file(follow_symlinks=False):
                            total += entry.stat(follow_symlinks=False).st_size
                    except OSError:
                        pass
        except OSError:
            pass
    return total


# MARK: - Spustenie po prihlásení ----------------------------------------------------------------------

BACKGROUND_FLAG = "--background"
RUN_KEY = r"Software\Microsoft\Windows\CurrentVersion\Run"
APPROVED_KEY = r"Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"
RUN_NAME = "Rsync Commander"


def autostart_path(environ=None) -> str:
    environ = os.environ if environ is None else environ
    base = environ.get("XDG_CONFIG_HOME", "")
    if not os.path.isabs(base):
        base = os.path.join(environ.get("HOME") or os.path.expanduser("~"), ".config")
    return os.path.join(base, "autostart", "rsync-commander.desktop")


def desktop_argument(text: str) -> str:
    """Jeden argument riadku Exec podľa špecifikácie Desktop Entry (úvodzovky, spätné lomky, %)."""
    text = text.replace("%", "%%")
    if not re.search(r'[\s"\'\\><~|&;$*?#()`]', text):
        return text
    quoted = re.sub(r'(["`$\\])', r"\\\1", text)
    return '"' + quoted.replace("\\", "\\\\") + '"'   # hodnota typu string má ešte vlastné úniky


def desktop_entry(command: list) -> str:
    return ("[Desktop Entry]\nType=Application\nName=Rsync Commander\n"
            "Exec=%s\nTryExec=%s\nIcon=rsync-commander\nTerminal=false\nX-GNOME-Autostart-enabled=true\n"
            % (" ".join(desktop_argument(a) for a in [*command, BACKGROUND_FLAG]), command[0].replace("\\", "\\\\")))


class LinuxAutostart:
    def __init__(self, command: list, environ=None) -> None:
        self.command, self.path = command, autostart_path(environ)

    def enabled(self) -> bool:
        text = _read(self.path)
        return bool(text) and not re.search(r"(?m)^(Hidden\s*=\s*true|X-GNOME-Autostart-enabled\s*=\s*false)\s*$", text)

    def set(self, on: bool) -> None:
        """OSError, keď sa zapísať alebo zmazať nedá."""
        if not on:
            try:
                os.unlink(self.path)
            except FileNotFoundError:
                pass
            return
        os.makedirs(os.path.dirname(self.path), exist_ok=True)
        temporary = self.path + ".new"
        with open(temporary, "w", encoding="utf-8") as handle:
            handle.write(desktop_entry(self.command))
        os.replace(temporary, self.path)


class WindowsAutostart:
    """HKCU…\\Run; vypnutie v Správcovi úloh (StartupApproved) sa ráta ako vypnuté."""

    def __init__(self, command: list, registry=None) -> None:
        if registry is None:
            import winreg as registry
        self.command, self.reg = command, registry

    def _value(self, key: str, name: str):
        try:
            with self.reg.OpenKey(self.reg.HKEY_CURRENT_USER, key) as handle:
                return self.reg.QueryValueEx(handle, name)[0]
        except OSError:
            return None

    def _delete(self, key: str, name: str) -> None:
        try:
            with self.reg.OpenKey(self.reg.HKEY_CURRENT_USER, key, 0, self.reg.KEY_SET_VALUE) as handle:
                self.reg.DeleteValue(handle, name)
        except FileNotFoundError:
            pass

    def enabled(self) -> bool:
        if not self._value(RUN_KEY, RUN_NAME):
            return False
        approved = self._value(APPROVED_KEY, RUN_NAME)
        return not (isinstance(approved, bytes) and approved[:1] and approved[0] & 1)

    def command_line(self) -> str:
        return " ".join('"%s"' % a for a in self.command) + " " + BACKGROUND_FLAG

    def set(self, on: bool) -> None:
        self._delete(APPROVED_KEY, RUN_NAME)
        if not on:
            self._delete(RUN_KEY, RUN_NAME)
            return
        with self.reg.CreateKeyEx(self.reg.HKEY_CURRENT_USER, RUN_KEY, 0, self.reg.KEY_SET_VALUE) as handle:
            self.reg.SetValueEx(handle, RUN_NAME, 0, self.reg.REG_SZ, self.command_line())
