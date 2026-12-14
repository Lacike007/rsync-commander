"""„Vymazať celý USB kľúč alebo kartu“: celé zariadenie sa prepíše nulami a potom sa vytvorí tabuľka oddielov
(MBR) s jedným oddielom exFAT alebo FAT32. Spoločné pre okno Qt (rsync_commander.py), rscc (rscc wipe-device) a
rscc ui – čistý Python bez Qt. Na macOS to robí okno aplikácie v Swifte (Nástroje menu); toto jadro tam nič
nenájde.

Zásady (bezpečnosť):
- ponúkne sa len CELÉ fyzické zariadenie pripojené cez USB alebo čítačku kariet (SD/MMC), nikdy interný disk,
  disk so systémom, domovským priečinkom, odkladacím priestorom alebo s touto aplikáciou, nikdy oddiel,
  obraz disku či virtuálne zariadenie; veľkosť najviac 2 TB (nad 256 GB výrazné upozornenie);
- tesne pred zápisom sa zariadenie znova zistí a porovná s tým, čo používateľ videl (sériové číslo, veľkosť, model,
  názov) – kľúč mohol byť medzitým vymenený;
- žiadny shell: príkazy sú zoznamy argumentov (gdbus, powershell); nič, čo nebolo overené, sa nikam nevkladá;
- Linux: UDisks2 cez gdbus (povolenie rieši polkit, bez sudo); Windows: jeden povýšený PowerShell (UAC) s PEVNÝM
  textom skriptu, ktorý dostane len číslo disku a overené hodnoty a v povýšenom behu všetko znova overí.
Úprimne: kľúče a karty majú vlastný radič, ktorý časť pamäte skrýva; prepísanie spoľahlivo zabráni obnove
bežnými nástrojmi, nie laboratórnemu čítaniu čipov (warning_text()).

Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_wipe.T = …).
"""
from __future__ import annotations

import base64
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Callable

ON_WINDOWS = sys.platform == "win32"
ON_MAC = sys.platform == "darwin"

MAX_SIZE = 2 * 10**12          # viac ako 2 TB sa neponúkne
BIG_SIZE = 256 * 10**9         # nad tým výrazné upozornenie
FS_CHOICES = ("exfat", "fat32")
FAT32_WINDOWS_LIMIT = 32 * 10**9 + 10**9   # Format-Volume: FAT32 len do 32 GB (marketingové GB, malá rezerva)
LABEL_LIMIT = {"exfat": 15, "fat32": 11}
LABEL_FORBIDDEN = set('"*/:<>?\\|+,.;=[]\'')
UDISKS = "org.freedesktop.UDisks2"
UDISKS_ROOT = "/org/freedesktop/UDisks2"
WINDOWS_SPEED = 25 * 10**6      # odhad rýchlosti zápisu (B/s) pre ukazovateľ priebehu


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom
    return text


class WipeError(Exception):
    """Vymazanie sa nespravilo alebo zlyhalo; text je pre používateľa."""


class WipeCancelled(Exception):
    """Používateľ vymazanie zrušil; zariadenie môže byť čiastočne prepísané a bez tabuľky oddielov."""


# MARK: - Texty -------------------------------------------------------------------------------------

def warning_text() -> list[str]:
    """Poctivé upozornenie do dialógu (po odsekoch)."""
    return [
        T("Všetky dáta na zariadení zmiznú nenávratne – aj skryté a už zmazané súbory. Celé zariadenie sa prepíše nulami a potom sa znova naformátuje."),
        T("Kľúče a karty majú vlastný radič, ktorý časť pamäte skrýva (rezerva, opotrebované bunky). Prepísanie celého zariadenia spoľahlivo zabráni obnove bežnými nástrojmi (PhotoRec, Recuva…), ale nie laboratórnemu čítaniu čipov. Pre citlivé dáta používajte šifrovaný kľúč, alebo kľúč fyzicky zničte."),
        T("Ak vymazanie uprostred zrušíte, kľúč ostane nepoužiteľný, kým ho znova nenaformátujete."),
    ]


def describe(device: dict) -> str:
    """Jeden riadok: výrobca model (veľkosť, zbernica)."""
    name = " ".join(x for x in (device.get("vendor", ""), device.get("model", "")) if x).strip() or T("Zariadenie")
    return f"{name} – {human_size(device.get('size', 0))} ({device.get('bus', '')})"


def human_size(size: int | float | None) -> str:
    if not size:
        return "0 B"
    value = float(size)
    for unit in ("B", "kB", "MB", "GB", "TB"):
        if value < 1000 or unit == "TB":
            return f"{value:.0f} {unit}" if unit == "B" else f"{value:.1f} {unit}"
        value /= 1000
    return str(size)


def done_text(fs: str, label: str) -> str:
    kind = "exFAT" if fs == "exfat" else "FAT32"
    if label:
        return T("Hotovo. Kľúč je prázdny a naformátovaný ako %s „%s“.") % (kind, label)
    return T("Hotovo. Kľúč je prázdny a naformátovaný ako %s.") % kind


# MARK: - Názov oddielu -----------------------------------------------------------------------------

def validate_label(fs: str, label: str) -> str:
    """Overený názov nového oddielu (FAT32 veľkými písmenami, ASCII). Pri chybe WipeError. Nič iné než to, čo
    prejde týmto, sa do príkazov nevkladá."""
    if fs not in FS_CHOICES:
        raise WipeError(T("Neznámy súborový systém „%s“ (exfat alebo fat32).") % fs)
    text = (label or "").strip()
    if fs == "fat32":
        text = text.upper()
    limit = LABEL_LIMIT[fs]
    if len(text) > limit:
        raise WipeError(T("Názov môže mať najviac %d znakov.") % limit)
    for char in text:
        if char in LABEL_FORBIDDEN or ord(char) < 32 or ord(char) == 127 or not char.isprintable():
            raise WipeError(T("Názov obsahuje nepovolený znak „%s“.") % (char if char.isprintable() else "?"))
        if fs == "fat32" and ord(char) > 126:
            raise WipeError(T("Názov FAT32 môže mať len znaky ASCII."))
    return text


# MARK: - Výber zariadení: Linux --------------------------------------------------------------------

LINUX_SYSTEM_MOUNTS = {"/", "/boot", "/boot/efi", "/efi", "/home", "/usr", "/var", "/etc", "/opt", "/srv", "/nix", "[SWAP]"}
INTERNAL_TRAN = {"sata", "ata", "nvme", "sas", "scsi", "virtio", "pcie", "spi", "fc", "iscsi", "ide"}


def _flag(value) -> bool:
    return value in (True, 1, "1", "true", "True")


def _int(value) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0


def _text(value) -> str:
    return re.sub(r"\s+", " ", str(value or "")).strip()


def _mounts(node: dict) -> list[str]:
    points = node.get("mountpoints")
    if points is None and node.get("mountpoint") is not None:
        points = [node.get("mountpoint")]
    return [p for p in (points or []) if isinstance(p, str) and p]


def _descendants(node: dict) -> list[dict]:
    result = []
    for child in node.get("children") or []:
        result.append(child)
        result += _descendants(child)
    return result


def _system_mount(point: str, system_mounts) -> bool:
    return point in LINUX_SYSTEM_MOUNTS or point in system_mounts or point.startswith("/boot") or point == "[SWAP]"


def parse_lsblk(json_text: str, system_mounts=(), sd_types: dict | None = None,
                refused: list | None = None) -> list[dict]:
    """Zariadenia vhodné na vymazanie z výstupu `lsblk -J -b -o NAME,PATH,TYPE,RM,HOTPLUG,TRAN,SIZE,MODEL,VENDOR,
    SERIAL,MOUNTPOINTS,LABEL,FSTYPE`. system_mounts = ďalšie prípojné body, na ktorých leží niečo, čo sa nesmie
    zničiť (domov, táto aplikácia). sd_types = {"mmcblk0": "SD" | "MMC"} z /sys (eMMC sa neponúkne).
    refused (ak je zadaný) dostane (cesta, dôvod) pre každé odmietnuté zariadenie."""
    try:
        data = json.loads(json_text)
    except ValueError:
        return []
    nodes = data.get("blockdevices") if isinstance(data, dict) else None
    result = []
    for node in nodes if isinstance(nodes, list) else []:
        if not isinstance(node, dict):
            continue
        name = _text(node.get("name"))
        path = _text(node.get("path")) or ("/dev/" + name)

        def refuse(reason: str) -> None:
            if refused is not None:
                refused.append((path, reason))
        if node.get("type") != "disk":
            refuse("not a whole disk")
            continue
        if not re.fullmatch(r"[a-z]+[0-9]*", name) or name.startswith(("loop", "ram", "zram", "dm", "md", "sr", "fd", "nbd")):
            refuse("virtual or unsupported device name")
            continue
        tran = _text(node.get("tran")).lower()
        rm, hotplug = _flag(node.get("rm")), _flag(node.get("hotplug"))
        bus = ""
        if tran == "usb":
            bus = "USB"
        elif tran in ("mmc", "sd"):
            bus = "SD/MMC"
        elif name.startswith("mmcblk"):
            card = (sd_types or {}).get(name)
            if card == "SD" or (card is None and rm and hotplug):
                bus = "SD/MMC"
        elif rm and hotplug and tran not in INTERNAL_TRAN:
            bus = "USB"
        if not bus:
            refuse("not a USB stick or memory card")
            continue
        if tran in INTERNAL_TRAN:
            refuse("internal bus")
            continue
        size = _int(node.get("size"))
        if size <= 0:
            refuse("no medium")
            continue
        if size > MAX_SIZE:
            refuse("larger than 2 TB")
            continue
        family = _descendants(node)
        everything = [node] + family
        bad = next((p for n in everything for p in _mounts(n) if _system_mount(p, system_mounts)), None)
        if bad:
            refuse(f"holds a system, home or swap mount ({bad})")
            continue
        warnings: list[str] = []
        serial = _text(node.get("serial"))
        big = size > BIG_SIZE
        if big:
            warnings.append(T("Toto zariadenie má %s – vyzerá skôr ako disk než kľúč alebo karta. Skontrolujte, že je to naozaj to, čo chcete vymazať.") % human_size(size))
        if not serial:
            warnings.append(T("Zariadenie nemá sériové číslo, preto sa pred zápisom dá overiť len podľa veľkosti, modelu a názvu."))
        partitions = []
        for child in family:
            if child.get("type") not in ("part", "crypt", "lvm", "loop", "dm") and child.get("type"):
                continue
            mounts = _mounts(child)
            partitions.append({"name": _text(child.get("name")), "path": _text(child.get("path")),
                               "label": _text(child.get("label")), "fstype": _text(child.get("fstype")),
                               "mountpoint": mounts[0] if mounts else "", "mountpoints": mounts,
                               "size": _int(child.get("size")), "type": child.get("type") or ""})
        result.append({"id": name, "path": path, "vendor": _text(node.get("vendor")), "model": _text(node.get("model")),
                       "serial": serial, "size": size, "bus": bus, "partitions": partitions, "warnings": warnings,
                       "big": big, "platform": "linux"})
    return result


def _own_mount_points() -> set[str]:
    """Prípojné body, na ktorých leží domov, táto aplikácia, Python a aktuálny priečinok."""
    import rsc_shred
    points = set()
    for place in (os.path.expanduser("~"), str(Path(__file__).resolve().parent), sys.prefix, sys.executable, os.getcwd(),
                  os.environ.get("TMPDIR") or "/tmp"):
        try:
            point = rsc_shred._linux_mount(place)[0]
        except Exception:  # noqa: BLE001
            point = ""
        if point:
            points.add(point)
    return points


def _sd_types() -> dict:
    types = {}
    try:
        for entry in Path("/sys/class/block").iterdir():
            if entry.name.startswith("mmcblk") and "p" not in entry.name[6:]:
                try:
                    types[entry.name] = (entry / "device" / "type").read_text().strip().upper()
                except OSError:
                    pass
    except OSError:
        pass
    return types


LSBLK_COLUMNS = "NAME,PATH,TYPE,RM,HOTPLUG,TRAN,SIZE,MODEL,VENDOR,SERIAL,MOUNTPOINTS,LABEL,FSTYPE"


def _lsblk() -> str:
    for columns in (LSBLK_COLUMNS, LSBLK_COLUMNS.replace("MOUNTPOINTS", "MOUNTPOINT")):
        try:
            done = subprocess.run(["lsblk", "-J", "-b", "-o", columns], capture_output=True, text=True, timeout=20)
        except (OSError, subprocess.SubprocessError):
            return ""
        if done.returncode == 0 and done.stdout.strip():
            return done.stdout
    return ""


# MARK: - Výber zariadení: Windows ------------------------------------------------------------------

WINDOWS_BUS = {7: "USB", 12: "SD", 13: "MMC", "USB": "USB", "SD": "SD", "MMC": "MMC"}

WINDOWS_LIST_SCRIPT = (
    "$ErrorActionPreference='SilentlyContinue';"
    "[Console]::OutputEncoding=[Text.Encoding]::UTF8;"
    "$r=@(Get-Disk | ForEach-Object { $d=$_; $parts=@(Get-Partition -DiskNumber $d.Number | ForEach-Object { "
    "$p=$_; $v=$p | Get-Volume; [pscustomobject]@{PartitionNumber=$p.PartitionNumber;DriveLetter=[string]$p.DriveLetter;"
    "Size=$p.Size;Label=$v.FileSystemLabel;FileSystem=$v.FileSystem} }); "
    "[pscustomobject]@{Number=$d.Number;FriendlyName=$d.FriendlyName;Model=$d.Model;Manufacturer=$d.Manufacturer;"
    "SerialNumber=$d.SerialNumber;Size=$d.Size;BusType=[string]$d.BusType;IsBoot=$d.IsBoot;IsSystem=$d.IsSystem;"
    "IsReadOnly=$d.IsReadOnly;PartitionStyle=[string]$d.PartitionStyle;Partitions=$parts} });"
    "ConvertTo-Json -InputObject $r -Depth 4 -Compress"
)


def parse_windows(json_text: str, own_letters=(), refused: list | None = None) -> list[dict]:
    """Zariadenia vhodné na vymazanie z výstupu PowerShellu (Get-Disk + Get-Partition + Get-Volume ako JSON).
    own_letters = písmená diskov, na ktorých leží táto aplikácia alebo domov."""
    try:
        data = json.loads(json_text.lstrip("\ufeff"))
    except ValueError:
        return []
    if isinstance(data, dict):
        data = [data]
    result = []
    letters = {str(x).upper().rstrip(":\\") for x in own_letters}
    for node in data if isinstance(data, list) else []:
        if not isinstance(node, dict):
            continue
        number = node.get("Number")
        path = f"\\\\.\\PhysicalDrive{number}"

        def refuse(reason: str) -> None:
            if refused is not None:
                refused.append((path, reason))
        if isinstance(number, bool) or not isinstance(number, int) or number < 0:
            continue
        bus_raw = node.get("BusType")
        bus = WINDOWS_BUS.get(bus_raw if isinstance(bus_raw, int) else str(bus_raw or "").upper())
        if not bus:
            refuse("not USB / SD / MMC")
            continue
        if _flag(node.get("IsBoot")) or _flag(node.get("IsSystem")):
            refuse("boot or system disk")
            continue
        if _flag(node.get("IsReadOnly")):
            refuse("read-only")
            continue
        size = _int(node.get("Size"))
        if size <= 0:
            refuse("no medium")
            continue
        if size > MAX_SIZE:
            refuse("larger than 2 TB")
            continue
        raw_parts = node.get("Partitions")
        if isinstance(raw_parts, dict):
            raw_parts = [raw_parts]
        raw_parts = [p for p in raw_parts or [] if isinstance(p, dict)]
        if any(_text(p.get("DriveLetter")).upper() in letters for p in raw_parts if _text(p.get("DriveLetter"))):
            refuse("holds this application or the home folder")
            continue
        serial = _text(node.get("SerialNumber"))
        model = _text(node.get("Model")) or _text(node.get("FriendlyName"))
        vendor = _text(node.get("Manufacturer"))
        warnings: list[str] = []
        big = size > BIG_SIZE
        if big:
            warnings.append(T("Toto zariadenie má %s – vyzerá skôr ako disk než kľúč alebo karta. Skontrolujte, že je to naozaj to, čo chcete vymazať.") % human_size(size))
        if not serial:
            warnings.append(T("Zariadenie nemá sériové číslo, preto sa pred zápisom dá overiť len podľa veľkosti, modelu a názvu."))
        partitions = []
        for part in raw_parts:
            letter = _text(part.get("DriveLetter"))
            partitions.append({"name": f"{number}:{_int(part.get('PartitionNumber'))}", "path": "",
                               "label": _text(part.get("Label")), "fstype": _text(part.get("FileSystem")),
                               "mountpoint": (letter + ":\\") if letter else "", "mountpoints": [letter + ":\\"] if letter else [],
                               "size": _int(part.get("Size")), "type": "part"})
        result.append({"id": str(number), "path": path, "number": number, "vendor": vendor, "model": model,
                       "serial": serial, "size": size, "bus": "SD/MMC" if bus in ("SD", "MMC") else bus,
                       "partitions": partitions, "warnings": warnings, "big": big, "platform": "windows"})
    return result


def _windows_powershell() -> str:
    root = os.environ.get("SystemRoot", r"C:\Windows")
    return os.path.join(root, "System32", "WindowsPowerShell", "v1.0", "powershell.exe")


def _windows_own_letters() -> set[str]:
    letters = set()
    for place in (os.path.expanduser("~"), str(Path(__file__).resolve().parent), sys.executable, os.getcwd()):
        drive = os.path.splitdrive(os.path.abspath(place))[0]
        if drive:
            letters.add(drive[0].upper())
    return letters


# MARK: - Zoznam, identita, opätovná kontrola ---------------------------------------------------------

def list_devices(refused: list | None = None) -> list[dict]:
    """Zariadenia, ktoré sa dajú vymazať (Linux, Windows). Inde (macOS) prázdny zoznam – tam to robí okno aplikácie."""
    if ON_WINDOWS:
        try:
            done = subprocess.run([_windows_powershell(), "-NoProfile", "-NonInteractive", "-Command", WINDOWS_LIST_SCRIPT],
                                  capture_output=True, timeout=60)
        except (OSError, subprocess.SubprocessError):
            return []
        text = done.stdout.decode("utf-8", "replace")
        return parse_windows(text, _windows_own_letters(), refused) if done.returncode == 0 and text.strip() else []
    if ON_MAC:
        return []
    text = _lsblk()
    return parse_lsblk(text, _own_mount_points(), _sd_types(), refused) if text else []


def find_device(devices: list[dict], wanted: str) -> dict | None:
    """Zariadenie podľa id („sdb“, „2“), cesty („/dev/sdb“) alebo „disk2“ / „PhysicalDrive2“."""
    key = (wanted or "").strip().lower()
    for device in devices:
        names = {device["id"].lower(), device["path"].lower()}
        if device.get("platform") == "windows":
            names |= {f"disk{device['id']}", f"physicaldrive{device['id']}", f"disk {device['id']}"}
        if key in names:
            return device
    return None


def identity(device: dict) -> tuple:
    """Čo musí ostať rovnaké medzi výberom a zápisom: systém, id (názov jadra / číslo disku), cesta, sériové číslo,
    veľkosť, výrobca a model."""
    return (device.get("platform", ""), device.get("id", ""), device.get("path", ""),
            _text(device.get("serial")).lower(), int(device.get("size") or 0),
            _text(device.get("vendor")).lower(), _text(device.get("model")).lower())


def same_device(before: dict | None, after: dict | None) -> bool:
    return bool(before) and bool(after) and identity(before) == identity(after)


def recheck(device: dict) -> dict | None:
    """Znova zistené zariadenie s rovnakým id, alebo None, ak zmizlo alebo už nie je vhodné."""
    return find_device(list_devices(), device["id"])


# MARK: - Linux: UDisks2 cez gdbus ------------------------------------------------------------------

def object_path(name: str) -> str:
    """Cesta objektu UDisks2 pre blokové zariadenie (len overené názvy: písmená, číslice)."""
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", name or ""):
        raise WipeError(T("Nepodporovaný názov zariadenia: %s") % name)
    return f"{UDISKS_ROOT}/block_devices/{name}"


def _gdbus(object_path_: str, method: str, *params: str, timeout: int | None = None) -> list[str]:
    argv = ["gdbus", "call", "--system", "--dest", UDISKS, "--object-path", object_path_, "--method", method]
    if timeout:
        argv += ["--timeout", str(timeout)]
    return argv + list(params)


def gdbus_unmount_argv(partition_name: str) -> list[str]:
    return _gdbus(object_path(partition_name), f"{UDISKS}.Filesystem.Unmount", "{}")


def gdbus_format_argv(name: str) -> list[str]:
    """Block.Format: nová tabuľka oddielov MBR („dos“), pred tým celé zariadenie vynulované (erase=zero)."""
    return _gdbus(object_path(name), f"{UDISKS}.Block.Format", "dos", "{'erase': <'zero'>}", timeout=86400)


def gdbus_create_argv(name: str, fs: str, label: str) -> list[str]:
    """PartitionTable.CreatePartitionAndFormat: jeden oddiel od 1 MiB do konca; typ 0x07 (exFAT) / 0x0c (FAT32 LBA)."""
    label = validate_label(fs, label)
    kind, fs_type = ("0x07", "exfat") if fs == "exfat" else ("0x0c", "vfat")
    options = "{'label': <'%s'>}" % label if label else "{}"
    return _gdbus(object_path(name), f"{UDISKS}.PartitionTable.CreatePartitionAndFormat",
                  "uint64 1048576", "uint64 0", kind, "", "{}", fs_type, options, timeout=600)


def gdbus_mount_argv(partition_name: str) -> list[str]:
    return _gdbus(object_path(partition_name), f"{UDISKS}.Filesystem.Mount", "{}")


def gdbus_jobs_argv() -> list[str]:
    return ["gdbus", "introspect", "--system", "--dest", UDISKS, "--object-path", UDISKS_ROOT + "/jobs"]


def gdbus_job_props_argv(job_path: str) -> list[str]:
    if not re.fullmatch(re.escape(UDISKS_ROOT) + r"/jobs/[A-Za-z0-9_]+", job_path):
        raise WipeError("bad job path")
    return ["gdbus", "call", "--system", "--dest", UDISKS, "--object-path", job_path, "--method",
            "org.freedesktop.DBus.Properties.GetAll", f"{UDISKS}.Job"]


def gdbus_job_cancel_argv(job_path: str) -> list[str]:
    gdbus_job_props_argv(job_path)   # len overenie cesty
    return ["gdbus", "call", "--system", "--dest", UDISKS, "--object-path", job_path, "--method", f"{UDISKS}.Job.Cancel", "{}"]


def parse_job_nodes(text: str) -> list[str]:
    return re.findall(r"node (" + re.escape(UDISKS_ROOT) + r"/jobs/[A-Za-z0-9_]+)", text or "")


def parse_job_props(text: str) -> dict:
    """{"objects": [...], "progress": float | None, "operation": str} z výstupu GetAll objektu Job."""
    objects = re.findall(r"objectpath '([^']+)'", text or "")
    progress = re.search(r"'Progress': <([0-9.eE+-]+)>", text or "")
    valid = re.search(r"'ProgressValid': <(true|false)>", text or "")
    operation = re.search(r"'Operation': <'([^']*)'>", text or "")
    value = None
    if progress and not (valid and valid.group(1) == "false"):
        try:
            value = max(0.0, min(1.0, float(progress.group(1))))
        except ValueError:
            value = None
    return {"objects": objects, "progress": value, "operation": operation.group(1) if operation else ""}


def udisks_available() -> bool:
    if not shutil.which("gdbus"):
        return False
    try:
        done = subprocess.run(["gdbus", "call", "--system", "--dest", UDISKS, "--object-path", UDISKS_ROOT + "/Manager",
                               "--method", "org.freedesktop.DBus.Properties.Get", f"{UDISKS}.Manager", "Version"],
                              capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return False
    return done.returncode == 0


def _run(argv: list[str], timeout: int = 120) -> subprocess.CompletedProcess:
    return subprocess.run(argv, capture_output=True, text=True, timeout=timeout)


def _error_text(done: subprocess.CompletedProcess) -> str:
    text = (done.stderr or done.stdout or "").strip().splitlines()
    return text[-1][:300] if text else f"exit {done.returncode}"


def _job_for(block: str) -> tuple[str, dict] | None:
    """Beží úloha UDisks2 nad týmto blokovým zariadením? (cesta úlohy, vlastnosti)"""
    try:
        listing = _run(gdbus_jobs_argv(), 15)
    except (OSError, subprocess.SubprocessError):
        return None
    for path in parse_job_nodes(listing.stdout) if listing.returncode == 0 else []:
        try:
            done = _run(gdbus_job_props_argv(path), 15)
        except (OSError, subprocess.SubprocessError, WipeError):
            continue
        props = parse_job_props(done.stdout) if done.returncode == 0 else {}
        if block in props.get("objects", []):
            return path, props
    return None


def _wipe_linux(device: dict, fs: str, label: str, progress: Callable, cancelled: threading.Event) -> None:
    if not udisks_available():
        raise WipeError(T("Na vymazanie celého zariadenia treba UDisks2 (služba udisks2 a príkaz gdbus). Nainštalujte balík udisks2 a skúste znova."))
    name = device["id"]
    block = object_path(name)
    progress(None, T("Odpájam oddiely…"))
    mounted = [p for p in device.get("partitions", []) if p.get("mountpoints")]
    for part in mounted:
        part_name = os.path.basename(part.get("path") or part.get("name") or "")
        done = _run(gdbus_unmount_argv(part_name), 60)
        if done.returncode != 0:
            raise WipeError(T("Nepodarilo sa odpojiť %s: %s") % (part_name, _error_text(done)))
    if cancelled.is_set():
        raise WipeCancelled()
    progress(0.0, T("Prepisujem celé zariadenie nulami…"))
    process = subprocess.Popen(gdbus_format_argv(name), stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    cancel_sent = False
    last = 0.0
    job_seen = None
    try:
        while process.poll() is None:
            time.sleep(1.0)
            found = _job_for(block)
            if found:
                job_seen = found[0]
                if found[1]["progress"] is not None:
                    last = found[1]["progress"]
                    progress(last, T("Prepisujem celé zariadenie nulami…"))
            if cancelled.is_set() and not cancel_sent:
                cancel_sent = True
                if job_seen:
                    try:
                        _run(gdbus_job_cancel_argv(job_seen), 15)
                    except (OSError, subprocess.SubprocessError, WipeError):
                        pass
                time.sleep(2.0)
                if process.poll() is None:
                    process.terminate()
    finally:
        out, err = process.communicate()
    if cancel_sent or cancelled.is_set():
        raise WipeCancelled()
    if process.returncode != 0:
        raise WipeError(T("Vymazanie zlyhalo: %s") % ((err or out or "").strip().splitlines() or [f"exit {process.returncode}"])[-1][:300])
    # Ak Format vrátil skôr než úloha skončila, počkáme na ňu.
    waited = 0
    while waited < 600 and _job_for(block):
        if cancelled.is_set():
            raise WipeCancelled()
        time.sleep(1.0)
        waited += 1
    progress(1.0, T("Vytváram oddiel a formátujem…"))
    created = None
    for _attempt in range(20):   # rozhranie PartitionTable sa objaví s malým oneskorením
        done = _run(gdbus_create_argv(name, fs, label), 660)
        if done.returncode == 0:
            created = done
            break
        if "PartitionTable" not in (done.stderr or "") and "UnknownMethod" not in (done.stderr or "") and "No such interface" not in (done.stderr or ""):
            raise WipeError(T("Oddiel sa nepodarilo vytvoriť: %s") % _error_text(done))
        time.sleep(1.0)
    if created is None:
        raise WipeError(T("Oddiel sa nepodarilo vytvoriť: %s") % _error_text(done))
    match = re.search(r"objectpath '" + re.escape(UDISKS_ROOT) + r"/block_devices/([A-Za-z0-9]+)'", created.stdout)
    if match:
        try:
            _run(gdbus_mount_argv(match.group(1)), 60)   # pripojenie nie je podmienkou úspechu
        except (OSError, subprocess.SubprocessError, WipeError):
            pass


# MARK: - Windows: povýšený PowerShell s pevným skriptom --------------------------------------------

WINDOWS_WIPE_BODY = r"""
$ErrorActionPreference = 'Stop'
function Decode([string]$h) { if ($h.Length -eq 0) { return '' }; $b = New-Object byte[] ($h.Length / 2); for ($i = 0; $i -lt $b.Length; $i++) { $b[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }; return [Text.Encoding]::UTF8.GetString($b) }
try {
    $serial = Decode $SerialHex
    $label = Decode $LabelHex
    $d = Get-Disk -Number $Number
    if ($d.Size -ne $Size) { exit 10 }
    if (([string]$d.SerialNumber).Trim() -ne $serial) { exit 10 }
    if (@('USB', 'SD', 'MMC') -notcontains [string]$d.BusType) { exit 11 }
    if ($d.IsBoot -or $d.IsSystem -or $d.IsReadOnly) { exit 11 }
    if ($Fs -eq 'FAT32' -and $d.Size -gt $Fat32Limit) { exit 14 }
    "select disk $Number`r`nclean all`r`n" | diskpart | Out-Null
    if ($LASTEXITCODE -ne 0) { exit 12 }
    Initialize-Disk -Number $Number -PartitionStyle MBR
    $p = New-Partition -DiskNumber $Number -UseMaximumSize -AssignDriveLetter
    Format-Volume -Partition $p -FileSystem $Fs -NewFileSystemLabel $label -Confirm:$false | Out-Null
    exit 0
} catch { exit 13 }
"""

def windows_exit_text(code: int) -> str:
    """Text chyby podľa návratového kódu povýšeného skriptu."""
    if code == 10:
        return T("Zariadenie sa medzitým zmenilo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo.")
    if code == 11:
        return T("Zariadenie už nie je vhodné na vymazanie (systémový disk alebo nie je USB/SD). Nič sa nezmazalo.")
    if code == 12:
        return T("Prepísanie celého zariadenia zlyhalo (diskpart).")
    if code == 13:
        return T("Vytvorenie oddielu alebo formátovanie zlyhalo.")
    if code == 14:
        return T("FAT32 sa vo Windowse dá vytvoriť len na zariadení do 32 GB. Zvoľte exFAT.")
    return T("Vymazanie zlyhalo (kód %d).") % code


def windows_script(device: dict, fs: str, label: str) -> str:
    """Celý text povýšeného skriptu: hlavička z overených hodnôt (celé číslo, číslo, hex, dvojica pevných slov)
    + pevné telo. Žiadny voľný text sa sem nedostane."""
    label = validate_label(fs, label)
    number, size = device.get("number"), device.get("size")
    if isinstance(number, bool) or not isinstance(number, int) or number < 0 or number > 4096:
        raise WipeError(T("Nepodporované číslo disku."))
    if isinstance(size, bool) or not isinstance(size, int) or size <= 0:
        raise WipeError(T("Nepodporovaná veľkosť disku."))
    serial_hex = _text(device.get("serial")).encode("utf-8").hex()
    label_hex = label.encode("utf-8").hex()
    header = (f"$Number = {number}\n$Size = {size}\n$SerialHex = '{serial_hex}'\n$LabelHex = '{label_hex}'\n"
              f"$Fs = '{'exFAT' if fs == 'exfat' else 'FAT32'}'\n$Fat32Limit = {FAT32_WINDOWS_LIMIT}\n")
    return header + WINDOWS_WIPE_BODY


def windows_argv(script: str) -> list[str]:
    """Argumenty PowerShellu: skript ide ako -EncodedCommand (UTF-16LE v base64), nie cez súbor, ktorý by mohol
    niekto medzitým zmeniť."""
    encoded = base64.b64encode(script.encode("utf-16-le")).decode("ascii")
    return [_windows_powershell(), "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-EncodedCommand", encoded]


def _run_elevated(argv: list[str], tick: Callable[[], None]) -> int | None:
    """Spustí program s právami správcu (UAC) a čaká na koniec; tick() sa volá každú sekundu. Vráti návratový
    kód, None = používateľ v UAC odmietol."""
    import ctypes
    from ctypes import wintypes

    class ShellExecuteInfo(ctypes.Structure):
        _fields_ = [("cbSize", wintypes.DWORD), ("fMask", ctypes.c_ulong), ("hwnd", wintypes.HWND),
                    ("lpVerb", wintypes.LPCWSTR), ("lpFile", wintypes.LPCWSTR), ("lpParameters", wintypes.LPCWSTR),
                    ("lpDirectory", wintypes.LPCWSTR), ("nShow", ctypes.c_int), ("hInstApp", wintypes.HINSTANCE),
                    ("lpIDList", ctypes.c_void_p), ("lpClass", wintypes.LPCWSTR), ("hkeyClass", wintypes.HKEY),
                    ("dwHotKey", wintypes.DWORD), ("hIconOrMonitor", wintypes.HANDLE), ("hProcess", wintypes.HANDLE)]
    info = ShellExecuteInfo()
    info.cbSize = ctypes.sizeof(info)
    info.fMask = 0x00000040 | 0x00000400   # SEE_MASK_NOCLOSEPROCESS | SEE_MASK_FLAG_NO_UI
    info.lpVerb = "runas"
    info.lpFile = argv[0]
    info.lpParameters = subprocess.list2cmdline(argv[1:])
    info.nShow = 0
    if not ctypes.windll.shell32.ShellExecuteExW(ctypes.byref(info)):
        return None if ctypes.GetLastError() == 1223 else 1   # ERROR_CANCELLED
    deadline = time.monotonic() + 24 * 3600
    while ctypes.windll.kernel32.WaitForSingleObject(info.hProcess, 1000) == 0x102 and time.monotonic() < deadline:
        tick()
    code = wintypes.DWORD()
    ctypes.windll.kernel32.GetExitCodeProcess(info.hProcess, ctypes.byref(code))
    ctypes.windll.kernel32.CloseHandle(info.hProcess)
    return code.value


def can_cancel() -> bool:
    """Povýšený Windows beh sa z neprávnickej aplikácie zastaviť nedá – zrušiť sa dá len pred začiatkom."""
    return not ON_WINDOWS


def _wipe_windows(device: dict, fs: str, label: str, progress: Callable, cancelled: threading.Event) -> None:
    if fs == "fat32" and device["size"] > FAT32_WINDOWS_LIMIT:
        raise WipeError(T("FAT32 sa vo Windowse dá vytvoriť len na zariadení do 32 GB. Zvoľte exFAT."))
    script = windows_script(device, fs, label)
    argv = windows_argv(script)
    started = time.monotonic()
    expected = max(30.0, device["size"] / WINDOWS_SPEED)
    progress(None, T("Čakám na povolenie správcu (Windows)…"))
    if cancelled.is_set():
        raise WipeCancelled()

    def tick() -> None:
        progress(min(0.95, (time.monotonic() - started) / expected), T("Prepisujem celé zariadenie nulami…"))
    code = _run_elevated(argv, tick)
    if code is None:
        raise WipeError(T("Povolenie správcu sa neudelilo. Nič sa nezmazalo."))
    if code != 0:
        raise WipeError(windows_exit_text(code))


# MARK: - Vymazanie ---------------------------------------------------------------------------------

def wipe(device: dict, fs: str, label: str, progress_cb: Callable[[float | None, str], None] | None = None,
         cancel_event: threading.Event | None = None) -> str:
    """Prepíše celé zariadenie nulami a vytvorí MBR s jedným oddielom (exFAT / FAT32). Beží v pracovnom vlákne;
    progress_cb(podiel 0..1 alebo None, text). Pri zlyhaní WipeError, pri zrušení WipeCancelled.
    Vráti text „Hotovo…“. Nikdy nespúšťa shell; zariadenie sa tesne pred zápisom znova overí."""
    cancelled = cancel_event or threading.Event()

    def progress(fraction, text: str) -> None:
        if progress_cb:
            progress_cb(fraction, text)
    if fs not in FS_CHOICES:
        raise WipeError(T("Neznámy súborový systém „%s“ (exfat alebo fat32).") % fs)
    label = validate_label(fs, label)
    if ON_MAC or sys.platform not in ("linux", "win32"):
        raise WipeError(T("Celý kľúč sa na macOS maže v okne aplikácie (Nástroje → Vymazať celý USB kľúč alebo kartu…)."))
    fresh = recheck(device)
    if not same_device(device, fresh):
        raise WipeError(T("Zariadenie sa medzitým zmenilo alebo zmizlo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo."))
    if ON_WINDOWS:
        _wipe_windows(fresh, fs, label, progress, cancelled)
    else:
        _wipe_linux(fresh, fs, label, progress, cancelled)
    progress(1.0, T("Hotovo"))
    return done_text(fs, label)
