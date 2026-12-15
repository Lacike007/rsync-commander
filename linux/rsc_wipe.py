"""„Vymazať celý USB kľúč alebo kartu“: celé zariadenie sa prepíše nulami a potom sa vytvorí tabuľka oddielov
(MBR) s jedným oddielom exFAT alebo FAT32. Spoločné pre okno Qt (rsync_commander.py), rscc (rscc wipe-device) a
rscc ui – čistý Python bez Qt. Na macOS to robí okno aplikácie v Swifte (Nástroje menu); toto jadro tam nič
nenájde.

Zásady (bezpečnosť):
- ponúkne sa len CELÉ fyzické zariadenie pripojené cez USB alebo čítačku kariet (SD/MMC), nikdy interný disk,
  disk so systémom, domovským priečinkom, odkladacím priestorom alebo s touto aplikáciou, nikdy oddiel,
  obraz disku či virtuálne zariadenie; veľkosť najviac 2 TB (od 128 GB výrazné upozornenie); točivé disky (zálohy) sa neponúkajú;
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
import ntpath
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from typing import Callable

ON_WINDOWS = sys.platform == "win32"
NO_WINDOW: dict = {"creationflags": 0x08000000} if ON_WINDOWS else {}   # CREATE_NO_WINDOW: no flashing console for background tools
ON_MAC = sys.platform == "darwin"

MAX_SIZE = 2 * 10**12          # viac ako 2 TB sa neponúkne
BIG_SIZE = 128 * 10**9         # nad tým výrazné upozornenie
CANCEL_WAIT = 30               # koľko sekúnd čakať, kým po zrušení zmizne úloha UDisks2
FS_CHOICES = ("exfat", "fat32")
FAT32_WINDOWS_LIMIT = 32 * 10**9 + 10**9   # Format-Volume: FAT32 len do 32 GB (marketingové GB, malá rezerva)
LABEL_LIMIT = {"exfat": 11, "fat32": 11}
LABEL_FORBIDDEN = set('"*/:<>?\\|+,.;=[]\'')
UDISKS = "org.freedesktop.UDisks2"
UDISKS_ROOT = "/org/freedesktop/UDisks2"
STATE_UNKNOWN = 20              # povýšený príkaz: stav sa nepodarilo zistiť, môže ešte bežať (zariadenie nevyťahovať)
LAUNCH_FAILED = 18              # povýšený príkaz sa vôbec nespustil (nič sa nezmazalo)
WINDOWS_SPEED = 25 * 10**6      # odhad rýchlosti zápisu (B/s) pre ukazovateľ priebehu


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom
    return text


class WipeError(Exception):
    """Vymazanie sa nespravilo alebo zlyhalo; text je pre používateľa."""


class WipeCancelled(Exception):
    """Používateľ vymazanie zrušil. stage: "before" = ešte sa nič nezapísalo, "after" = zapisovanie sa zastavilo
    (zariadenie je čiastočne prepísané a bez tabuľky oddielov), "unsure" = zrušenie sa nepodarilo potvrdiť
    (prepisovanie môže ešte bežať)."""

    def __init__(self, stage: str = "after", text: str | None = None) -> None:
        super().__init__(stage)
        self.stage = stage
        # Vlastný presný text (macOS: jadro po zrušení zariadenie naformátuje a povie, ako dopadlo).
        self.text = text


def cancelled_text(problem: BaseException | None = None) -> str:
    """Text o zrušení podľa toho, či sa už niečo zapísalo."""
    stage = getattr(problem, "stage", "after")
    if getattr(problem, "text", None):
        return problem.text
    if stage == "before":
        return T("Vymazanie sa zrušilo skôr, než sa čokoľvek zapísalo. Nič sa nezmazalo.")
    if stage == "unsure":
        return T("Zrušenie sa nepodarilo potvrdiť – prepisovanie zariadenia ešte môže bežať. Zariadenie nevyťahujte; kým ho znova nenaformátujete, je nepoužiteľné.")
    return T("Vymazanie sa zrušilo. Kľúč je teraz nepoužiteľný, kým ho znova nenaformátujete.")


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

def label_limit(fs: str) -> int:
    """Najdlhší názov: exFAT aj FAT32 11 znakov (exFAT ukladá názov do 11 znakov; diskutil dlhší odmietne až po
    prepísaní, Format-Volume vo Windowse vtedy ticho vytvorí PRÁZDNY názov – obe overené na skutočnom kľúči)."""
    return LABEL_LIMIT[fs]


def validate_label(fs: str, label: str) -> str:
    """Overený názov nového oddielu (FAT32 veľkými písmenami, ASCII). Pri chybe WipeError. Nič iné než to, čo
    prejde týmto, sa do príkazov nevkladá."""
    if fs not in FS_CHOICES:
        raise WipeError(T("Neznámy súborový systém „%s“ (exfat alebo fat32).") % fs)
    text = (label or "").strip()
    if fs == "fat32":
        text = text.upper()
    limit = label_limit(fs)
    if len(text) > limit:
        raise WipeError(T("Názov môže mať najviac %d znakov.") % limit)
    for char in text:
        if char in LABEL_FORBIDDEN or ord(char) < 32 or ord(char) == 127 or not char.isprintable():
            raise WipeError(T("Názov obsahuje nepovolený znak „%s“.") % (char if char.isprintable() else "?"))
        if fs == "fat32" and ord(char) > 126:
            raise WipeError(T("Názov FAT32 môže mať len znaky ASCII."))
    if ON_MAC:
        mac_label_check(text)
    return text


MAC_LABEL_ALLOWED = set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 _-")


def mac_label_check(text: str) -> None:
    """Rovnaké pravidlo ako DeviceWipe.label (Swift): neprázdne, len písmená bez diakritiky, číslice, medzera, „_“ a „-“,
    nezačína „-“. Pri chybe WipeError (aby sa to ukázalo ešte pred potvrdením, nie až v jadre appky)."""
    if not text or text.startswith("-") or any(char not in MAC_LABEL_ALLOWED for char in text):
        raise WipeError(T("Neplatné meno oddielu."))


# MARK: - Výber zariadení: Linux --------------------------------------------------------------------

LINUX_SYSTEM_MOUNTS = {"/", "/boot", "/boot/efi", "/efi", "/home", "/usr", "/var", "/etc", "/opt", "/srv", "/nix", "[SWAP]"}
# Živé systémy (USB, z ktorého beží systém): médium, z ktorého sa zaviedol, sa nikdy neponúka.
LIVE_MOUNTS = ("/run/live/medium", "/cdrom", "/run/archiso/bootmnt", "/rofs", "/lib/live/mount", "/run/initramfs")
INTERNAL_TRAN = {"sata", "ata", "nvme", "sas", "scsi", "virtio", "pcie", "spi", "fc", "iscsi", "ide"}
CMDLINE_KEYS = ("root", "live-media", "resume", "archisodevice", "archisolabel")
ROTA_REFUSE_FROM = BIG_SIZE    # točivý disk od tejto veľkosti = záložný disk, nie kľúč (malé kľúče často hlásia ROTA=1)


def _flag(value) -> bool:
    return value in (True, 1, "1", "true", "True")


def _int(value) -> int:
    try:
        return int(value)
    except (TypeError, ValueError):
        return 0


def _text(value) -> str:
    return re.sub(r"\s+", " ", str(value or "")).strip()


def _letter(value) -> str:
    """Písmeno jednotky z Windowsu; „\\0“ (znak 0, PowerShell ho dáva pre oddiel bez písmena) = žiadne písmeno."""
    return _text(value).replace("\x00", "").strip()


def norm_id(value) -> str:
    """Sériové číslo a podobné identifikátory porovnávané rovnako na oboch stranách (aj vo Windowse): bez riadiacich
    znakov (NUL…), medzery zhustené, okraje orezané. Zrkadlí ho PowerShell vo WINDOWS_WIPE_BODY (Norm)."""
    text = re.sub(r"[\x00-\x1f\x7f]", "", str(value if value is not None else ""))
    return re.sub(" +", " ", text).strip(" ")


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


def _live_mount(point: str) -> bool:
    clean = point.rstrip("/") or "/"
    return any(clean == m or clean.startswith(m + "/") for m in LIVE_MOUNTS)


def _system_mount(point: str, system_mounts) -> bool:
    return (point in LINUX_SYSTEM_MOUNTS or point in system_mounts or point.startswith("/boot") or point == "[SWAP]"
            or _live_mount(point))


def _unescape(value: str) -> str:
    return re.sub(r"\\([0-7]{3})", lambda m: chr(int(m.group(1), 8)), value)


def parse_mountinfo(text: str) -> list[tuple[str, str]]:
    """(major:minor, prípojný bod) z /proc/self/mountinfo – doplnok k lsblk (staré lsblk ukáže len jeden bod)."""
    result = []
    for line in (text or "").splitlines():
        fields = line.split(" ")
        if len(fields) >= 10 and re.fullmatch(r"\d+:\d+", fields[2]):
            result.append((fields[2], _unescape(fields[4])))
    return result


def parse_swaps(text: str) -> list[str]:
    """Cesty odkladacích zariadení a súborov z /proc/swaps."""
    result = []
    for line in (text or "").splitlines()[1:]:
        fields = line.split()
        if fields:
            result.append(_unescape(fields[0]))
    return result


def parse_cmdline_refs(text: str, resolve: Callable[[str], str] | None = None) -> list[tuple[str, str]]:
    """Zariadenia, na ktoré odkazuje /proc/cmdline (root=, live-media=, resume=, archisodevice=, archisolabel=):
    [("path", "/dev/sdb1"), ("uuid", …), ("partuuid", …), ("label", …)]. Cesty /dev/disk/by-… sa cez resolve
    (predvolene os.path.realpath) zmenia na skutočné zariadenie."""
    resolve = resolve or os.path.realpath
    refs: list[tuple[str, str]] = []
    for token in (text or "").split():
        key, _, value = token.partition("=")
        if key not in CMDLINE_KEYS or not value:
            continue
        if key == "archisolabel":
            refs.append(("label", value))
            continue
        for prefix in ("live:", "block:"):
            if value.startswith(prefix):
                value = value[len(prefix):]
        kind, _, rest = value.partition("=")
        if value.startswith("/dev/"):
            refs.append(("path", resolve(value) if value.startswith("/dev/disk/") else value))
        elif kind.upper() in ("UUID", "PARTUUID", "PARTLABEL", "LABEL", "CDLABEL") and rest:
            refs.append(({"UUID": "uuid", "PARTUUID": "partuuid", "PARTLABEL": "partlabel"}.get(kind.upper(), "label"), rest))
    return refs


def parse_losetup(text: str) -> list[str]:
    """Súbory, ktoré sú pripojené ako loop zariadenia (`losetup -J -l`)."""
    try:
        data = json.loads(text)
    except (TypeError, ValueError):
        return []
    result = []
    for item in data.get("loopdevices") or [] if isinstance(data, dict) else []:
        back = item.get("back-file") if isinstance(item, dict) else None
        if isinstance(back, str) and back:
            result.append(re.sub(r" \(deleted\)$", "", back))
    return result


def _busy_reason(node: dict, family: list[dict], context: dict | None, system_mounts) -> str:
    """Prečo sa zariadenie nesmie vymazať, hoci vyzerá ako kľúč: systém, domov, živé médium, odkladací priestor,
    loop zariadenie, odkaz z /proc/cmdline. Prázdny text = nič nenašlo."""
    context = context or {}
    everything = [node] + family
    ids = {_text(n.get("maj:min")) for n in everything if n.get("maj:min")}
    points = [p for n in everything for p in _mounts(n)]
    points += [point for majmin, point in context.get("mountinfo", []) if majmin in ids]
    bad = next((p for p in points if _system_mount(p, system_mounts)), None)
    if bad:
        return f"holds a system, home, live-media or swap mount ({bad})"
    paths = {_text(n.get("path")) for n in everything} - {""}
    real_points = [p.rstrip("/") for p in points if p.rstrip("/")]
    for swap in context.get("swaps", []):
        if swap in paths or any(swap.startswith(p + "/") for p in real_points):
            return f"used as swap ({swap})"
    for back in context.get("loops", []):
        if back in paths or any(back.startswith(p + "/") for p in real_points):
            return f"backs a loop device ({back})"
    names = {_text(n.get("name")) for n in everything} - {""}
    for array in context.get("md", []):   # člen poľa md, ktoré je pripojené alebo slúži ako swap
        if names & set(array.get("slaves") or []):
            mounted = [point for majmin, point in context.get("mountinfo", []) if majmin and majmin == array.get("majmin")]
            if mounted or "/dev/" + _text(array.get("name")) in context.get("swaps", []):
                return f"member of the md RAID array {array.get('name')} that is mounted or used as swap"
    for kind, value in context.get("refs", []):
        for n in everything:
            same = {"path": _text(n.get("path")) == value,
                    "uuid": bool(n.get("uuid")) and _text(n.get("uuid")).lower() == value.lower(),
                    "partuuid": bool(n.get("partuuid")) and _text(n.get("partuuid")).lower() == value.lower(),
                    "partlabel": bool(n.get("partlabel")) and _text(n.get("partlabel")) == value,
                    "label": bool(n.get("label")) and _text(n.get("label")) == value}.get(kind, False)
            if same:
                return f"referenced by the kernel command line ({kind}={value})"
    return ""


def parse_lsblk(json_text: str, system_mounts=(), sd_types: dict | None = None,
                refused: list | None = None, sysfs_paths: dict | None = None, context: dict | None = None) -> list[dict]:
    """Zariadenia vhodné na vymazanie z výstupu `lsblk -J -b -o` (LSBLK_COLUMNS). Ponúkne sa len tran=usb alebo
    mmcblk, ktorého typ v /sys je SD. system_mounts = ďalšie prípojné body, na ktorých leží niečo, čo sa nesmie
    zničiť (domov, táto aplikácia). sd_types = {"mmcblk0": "SD" | "MMC"} z /sys (eMMC sa neponúkne).
    sysfs_paths = {"sdb": skutočná cesta /sys/block/sdb} (ak je zadané, USB zariadenie musí ísť cez „/usb“).
    context = {"mountinfo", "swaps", "loops", "refs"} (pozri _system_context). refused (ak je zadaný) dostane
    (cesta, dôvod) pre každé odmietnuté zariadenie."""
    try:
        data = json.loads(json_text)
    except ValueError:
        return []
    nodes = data.get("blockdevices") if isinstance(data, dict) else None
    result = []
    unreadable = (context or {}).get("unreadable") or []
    for node in nodes if isinstance(nodes, list) else []:
        if not isinstance(node, dict):
            continue
        name = _text(node.get("name"))
        path = _text(node.get("path")) or ("/dev/" + name)

        def refuse(reason: str) -> None:
            if refused is not None:
                refused.append((path, reason))
        if unreadable:
            refuse("cannot tell what the system uses (%s is unreadable), so no device is offered" % ", ".join(unreadable))
            continue
        if node.get("type") != "disk":
            refuse("not a whole disk")
            continue
        if not re.fullmatch(r"[a-z]+[0-9]*", name) or name.startswith(("loop", "ram", "zram", "dm", "md", "sr", "fd", "nbd")):
            refuse("virtual or unsupported device name")
            continue
        tran = _text(node.get("tran")).lower()
        bus = ""
        if tran == "usb":
            bus = "USB"
        elif name.startswith("mmcblk") and (sd_types or {}).get(name) == "SD":
            bus = "SD/MMC"
        if not bus:
            refuse("not a USB stick or memory card")
            continue
        if tran in INTERNAL_TRAN:
            refuse("internal bus")
            continue
        if bus == "USB" and sysfs_paths is not None and "/usb" not in (sysfs_paths.get(name) or ""):
            refuse("the device does not sit behind a USB port in /sys")
            continue
        size = _int(node.get("size"))
        if size <= 0:
            refuse("no medium")
            continue
        if size > MAX_SIZE:
            refuse("larger than 2 TB")
            continue
        if _flag(node.get("rota")) and size >= ROTA_REFUSE_FROM:
            refuse("spinning disk (a backup disk, not a stick)")
            continue
        family = _descendants(node)
        busy = _busy_reason(node, family, context, system_mounts)
        if busy:
            refuse(busy)
            continue
        warnings: list[str] = []
        serial = norm_id(node.get("serial"))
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
                               "uuid": _text(child.get("uuid")), "partuuid": _text(child.get("partuuid")),
                               "mountpoint": mounts[0] if mounts else "", "mountpoints": mounts,
                               "partlabel": _text(child.get("partlabel")), "size": _int(child.get("size")), "type": child.get("type") or ""})
        result.append({"id": name, "path": path, "vendor": _text(node.get("vendor")), "model": _text(node.get("model")),
                       "serial": serial, "size": size, "bus": bus, "ptuuid": _text(node.get("ptuuid")),
                       "partitions": partitions, "warnings": warnings, "big": big, "platform": "linux"})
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


def _sysfs_paths() -> dict | None:
    """{"sdb": skutočná cesta /sys/block/sdb}; None, ak sa /sys nedá prečítať (vtedy sa kontrola preskočí)."""
    try:
        return {entry.name: os.path.realpath(entry) for entry in Path("/sys/block").iterdir()}
    except OSError:
        return None


def _read(path: str) -> str:
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


def _system_context() -> dict:
    """Čo ešte používa zariadenia: všetky prípojné body (mountinfo), odkladací priestor, loop zariadenia a odkazy
    z /proc/cmdline (živý systém)."""
    loops: list[str] = []
    try:
        done = subprocess.run(["losetup", "-J", "-l"], capture_output=True, text=True, timeout=15)  # console-ok: not on Windows (losetup)
        if done.returncode == 0:
            loops += parse_losetup(done.stdout)
    except (OSError, subprocess.SubprocessError):
        pass
    try:
        for entry in Path("/sys/block").glob("loop*/loop/backing_file"):
            text = _read(str(entry)).strip()
            if text:
                loops.append(re.sub(r" \(deleted\)$", "", text))
    except OSError:
        pass
    md = []
    try:
        for entry in Path("/sys/block").glob("md*"):
            slaves = sorted(x.name for x in (entry / "slaves").iterdir()) if (entry / "slaves").is_dir() else []
            md.append({"name": entry.name, "slaves": slaves, "majmin": _read(str(entry / "dev")).strip()})
    except OSError:
        pass
    # Čo sa nedá prečítať, nie je „nič nepoužíva“ – vtedy sa neponúka nijaké zariadenie (fail closed).
    unreadable = []
    raw = {}
    for key, path in (("mountinfo", "/proc/self/mountinfo"), ("swaps", "/proc/swaps"), ("cmdline", "/proc/cmdline")):
        try:
            raw[key] = Path(path).read_text(encoding="utf-8", errors="replace")
        except OSError:
            raw[key] = ""
            unreadable.append(path)
    if not raw["mountinfo"].strip() and "/proc/self/mountinfo" not in unreadable:
        unreadable.append("/proc/self/mountinfo")
    return {"mountinfo": parse_mountinfo(raw["mountinfo"]), "swaps": parse_swaps(raw["swaps"]),
            "refs": parse_cmdline_refs(raw["cmdline"]), "loops": loops, "md": md, "unreadable": unreadable}


LSBLK_COLUMNS = "NAME,PATH,TYPE,RM,HOTPLUG,TRAN,SIZE,MODEL,VENDOR,SERIAL,MOUNTPOINTS,LABEL,FSTYPE,UUID,PTUUID,PARTUUID,ROTA,MAJ:MIN,PARTLABEL"


def _lsblk() -> str:
    full = LSBLK_COLUMNS
    old = full.replace("MOUNTPOINTS", "MOUNTPOINT")
    for columns in (full, old, old.replace(",PARTLABEL", ""),
                    old.replace(",PTUUID", "").replace(",PARTUUID", "").replace(",PARTLABEL", ""),
                    old.replace(",PTUUID", "").replace(",PARTUUID", "").replace(",PARTLABEL", "").replace(",MAJ:MIN", "")):
        try:
            done = subprocess.run(["lsblk", "-J", "-b", "-o", columns], capture_output=True, text=True, timeout=20)  # console-ok: not on Windows (lsblk)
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
    "$r=@(Get-Disk | ForEach-Object { $d=$_; $pok=$true; $parts=@(); "
    "try { $parts=@(Get-Partition -DiskNumber $d.Number -ErrorAction Stop | ForEach-Object { "
    "$p=$_; $v=$p | Get-Volume; $dl=''; if ($p.DriveLetter -and [int][char]$p.DriveLetter -ne 0) { $dl=[string]$p.DriveLetter }; "
    "[pscustomobject]@{PartitionNumber=$p.PartitionNumber;DriveLetter=$dl;"
    "Size=$p.Size;Label=$v.FileSystemLabel;FileSystem=$v.FileSystem;Guid=[string]$p.Guid} }) } "
    "catch { if ($_.CategoryInfo.Category -ne 'ObjectNotFound') { $pok=$false } }; "
    "$pd=@(Get-PhysicalDisk | Where-Object { [string]$_.DeviceId -eq [string]$d.Number })[0]; "
    "[pscustomobject]@{Number=$d.Number;FriendlyName=$d.FriendlyName;Model=$d.Model;Manufacturer=$d.Manufacturer;"
    "SerialNumber=$d.SerialNumber;Size=$d.Size;BusType=[string]$d.BusType;IsBoot=$d.IsBoot;IsSystem=$d.IsSystem;"
    "IsReadOnly=$d.IsReadOnly;PartitionStyle=[string]$d.PartitionStyle;Guid=[string]$d.Guid;Signature=[string]$d.Signature;"
    "UniqueId=[string]$d.UniqueId;MediaType=[string]$pd.MediaType;"
    "DiskMediaType=[string]@(Get-CimInstance Win32_DiskDrive | Where-Object { [int]$_.Index -eq [int]$d.Number })[0].MediaType;"
    "PartitionsOk=$pok;Partitions=$parts} });"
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
        if bus in ("SD", "MMC") and _text(node.get("DiskMediaType")).lower() != "removable media":
            refuse("SD / MMC that is not removable media (internal eMMC or unknown)")
            continue
        # Chýbajúci alebo nelogický údaj = neznámy stav = odmietnuť (nikdy „asi je to v poriadku“).
        if node.get("IsBoot") is True or node.get("IsSystem") is True:
            refuse("boot or system disk")
            continue
        if node.get("IsReadOnly") is True:
            refuse("read-only")
            continue
        if node.get("IsBoot") is not False or node.get("IsSystem") is not False or node.get("IsReadOnly") is not False:
            refuse("boot / system / read-only state unknown")
            continue
        if node.get("PartitionsOk") is not True:
            refuse("the partitions could not be listed")
            continue
        if _text(node.get("MediaType")).upper() in ("HDD", "3"):
            refuse("spinning disk (a backup disk, not a stick)")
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
        if any(_letter(p.get("DriveLetter")).upper() in letters for p in raw_parts if _letter(p.get("DriveLetter"))):
            refuse("holds this application or the home folder")
            continue
        serial = norm_id(node.get("SerialNumber"))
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
            letter = _letter(part.get("DriveLetter"))
            partitions.append({"name": f"{number}:{_int(part.get('PartitionNumber'))}", "path": "",
                               "number": _int(part.get("PartitionNumber")), "guid": _text(part.get("Guid")),
                               "label": _text(part.get("Label")), "fstype": _text(part.get("FileSystem")),
                               "mountpoint": (letter + ":\\") if letter else "", "mountpoints": [letter + ":\\"] if letter else [],
                               "size": _int(part.get("Size")), "type": "part"})
        result.append({"id": str(number), "path": path, "number": number, "vendor": vendor, "model": model,
                       "serial": serial, "size": size, "bus": "SD/MMC" if bus in ("SD", "MMC") else bus,
                       "friendly": norm_id(node.get("FriendlyName")), "model_raw": norm_id(node.get("Model")),
                       "guid": norm_id(node.get("Guid")), "signature": norm_id(node.get("Signature")),
                       "unique_id": norm_id(node.get("UniqueId")), "partition_style": _text(node.get("PartitionStyle")),
                       "partitions": partitions, "warnings": warnings, "big": big, "platform": "windows"})
    return result


def _windows_directory() -> str:
    """Adresár Windows z GetSystemWindowsDirectoryW (nie z premennej prostredia, ktorú môže niekto prepísať)."""
    import ctypes
    buffer = ctypes.create_unicode_buffer(520)
    length = ctypes.windll.kernel32.GetSystemWindowsDirectoryW(buffer, 520)
    if not 0 < length < 520 or not buffer.value:
        raise WipeError(T("Nepodarilo sa zistiť adresár Windows."))
    return buffer.value


def _windows_powershell() -> str:
    return ntpath.join(_windows_directory(), "System32", "WindowsPowerShell", "v1.0", "powershell.exe")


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
                                  capture_output=True, timeout=60, **NO_WINDOW)
        except (OSError, subprocess.SubprocessError):
            return []
        text = done.stdout.decode("utf-8", "replace")
        return parse_windows(text, _windows_own_letters(), refused) if done.returncode == 0 and text.strip() else []
    if ON_MAC:
        return _mac_devices(refused)
    text = _lsblk()
    return parse_lsblk(text, _own_mount_points(), _sd_types(), refused, _sysfs_paths(), _system_context()) if text else []


# macOS: výber aj vymazanie robí jadro appky (DeviceWipe.swift); front end nastaví ENGINE (inak RSYNCCOMMANDER_ENGINE).
ENGINE: str | None = None


def _mac_engine() -> str:
    engine = ENGINE or os.environ.get("RSYNCCOMMANDER_ENGINE", "")
    if not engine or not os.path.isfile(engine):
        raise WipeError(T("Jadro Rsync Commandera sa nenašlo."))
    return engine


def parse_mac(json_text: str, refused: list | None = None) -> list[dict]:
    """Výstup `RsyncCommander --wipe-list` → zariadenia v tom istom tvare ako na Linuxe/Windowse."""
    try:
        data = json.loads(json_text)
    except ValueError:
        return []
    if not isinstance(data, dict):
        return []
    result = []
    for raw in data.get("devices") or []:
        if not isinstance(raw, dict):
            continue
        ident = _text(raw.get("id"))
        size = _int(raw.get("size"))
        token = _text(raw.get("identity"))
        if not re.fullmatch(r"disk[0-9]+", ident) or size <= 0 or not re.fullmatch(r"[0-9a-f]{64}", token):
            continue
        parts = [{"name": _text(p.get("id")), "label": _text(p.get("name")), "mountpoint": _text(p.get("mountPoint")),
                  "size": _int(p.get("size"))} for p in raw.get("partitions") or [] if isinstance(p, dict)]
        warnings = []
        if size > BIG_SIZE:
            warnings.append(T("Toto zariadenie má %s – vyzerá skôr ako disk než kľúč alebo karta. Skontrolujte, že je to naozaj to, čo chcete vymazať.") % human_size(size))
        result.append({"platform": "mac", "id": ident, "path": "/dev/" + ident, "vendor": "", "model": _text(raw.get("media")),
                       "serial": _text(raw.get("serial")), "size": size, "bus": _text(raw.get("bus")), "partitions": parts,
                       "warnings": warnings, "engine_identity": token})
    if refused is not None:
        for raw in data.get("refused") or []:
            if isinstance(raw, dict):
                refused.append((_text(raw.get("name")), _text(raw.get("reason"))))
    return result


def _mac_devices(refused: list | None = None) -> list[dict]:
    try:
        done = subprocess.run([_mac_engine(), "--wipe-list"], capture_output=True, stdin=subprocess.DEVNULL, timeout=60)  # console-ok: not on Windows (macOS engine)
    except (OSError, subprocess.SubprocessError, WipeError):
        return []
    return parse_mac(done.stdout.decode("utf-8", "replace"), refused) if done.returncode == 0 else []


def _wipe_mac(device: dict, fs: str, label: str, progress, cancelled: threading.Event) -> None:
    token = _text(device.get("engine_identity"))
    if not re.fullmatch(r"disk[0-9]+", _text(device.get("id"))) or not re.fullmatch(r"[0-9a-f]{64}", token):
        raise WipeError(T("Nepodporovaný názov zariadenia: %s") % _text(device.get("id")))
    process = subprocess.Popen([_mac_engine(), "--wipe-device", device["id"], fs, label, token],  # console-ok: not on Windows (macOS engine)
                               stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    final: dict = {}
    sent = False

    def watch() -> None:
        nonlocal sent
        while process.poll() is None:
            if cancelled.wait(0.3) and not sent and process.stdin:
                sent = True
                try:
                    process.stdin.write(b"cancel\n")
                    process.stdin.flush()
                except OSError:
                    pass
    threading.Thread(target=watch, daemon=True).start()
    progress(None, T("Prepisujem celé zariadenie nulami…"))
    for line in process.stdout:
        try:
            item = json.loads(line)
        except ValueError:
            continue
        if isinstance(item, dict) and isinstance(item.get("progress"), (int, float)):
            progress(max(0.0, min(1.0, float(item["progress"]))), T("Prepisujem celé zariadenie nulami…"))
        elif isinstance(item, dict) and item.get("done"):
            final = item
    process.wait()
    if final.get("ok") is True:
        return
    text = _text(final.get("text") or final.get("error")) or T("Vymazanie zlyhalo (kód %d).") % process.returncode
    if final.get("cancelled"):
        raise WipeCancelled("after", text)
    if final.get("needsAdmin"):
        text += " " + T("Na tomto Macu to treba spustiť z okna aplikácie (Nástroje → Vymazať celý USB kľúč alebo kartu…), kde sa dá zadať heslo správcu.")
    raise WipeError(text)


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


def identity(device: dict, partitions: bool = True) -> tuple:
    """Čo musí ostať rovnaké medzi výberom a zápisom: systém, id (názov jadra / číslo disku), cesta, sériové číslo,
    veľkosť, výrobca a model; s partitions=True aj podpis disku (PTUUID, GUID, Signature…) a oddiely (číslo, názov,
    UUID, systém súborov, veľkosť) – iný kľúč s rovnakým modelom a bez sériového čísla sa tak nezamení.
    partitions=False = základ bez oddielov (po prepísaní už oddiely nie sú)."""
    base = (device.get("platform", ""), device.get("id", ""), device.get("path", ""),
            norm_id(device.get("serial")).lower(), int(device.get("size") or 0),
            _text(device.get("vendor")).lower(), _text(device.get("model")).lower())
    if not partitions:
        return base
    parts = tuple(sorted((_text(p.get("name")), _int(p.get("number")), _text(p.get("label")), _text(p.get("fstype")),
                          _text(p.get("uuid")).lower(), _text(p.get("partuuid")).lower(), _text(p.get("guid")).lower(),
                          _int(p.get("size"))) for p in device.get("partitions") or []))
    signature = tuple(_text(device.get(key)).lower() for key in ("ptuuid", "guid", "signature", "unique_id", "friendly", "model_raw"))
    return base + (signature, parts)


def same_device(before: dict | None, after: dict | None, partitions: bool = True) -> bool:
    return bool(before) and bool(after) and identity(before, partitions) == identity(after, partitions)


def identity_note(device: dict) -> str:
    """Zreteľný riadok do potvrdenia, keď zariadenie nemá sériové číslo (inak prázdny)."""
    if norm_id(device.get("serial")):
        return ""
    return T("Pozor: zariadenie nemá sériové číslo, takže sa pred zápisom nedá jednoznačne overiť – skontrolujte, že je pripojený len tento jeden kľúč.")


def detail_line(device: dict) -> str:
    """Jeden riadok o zariadení pre potvrdenie: cesta, sériové číslo, veľkosť, model, počet oddielov."""
    name = " ".join(x for x in (device.get("vendor", ""), device.get("model", "")) if x).strip() or "–"
    return T("Cesta: %s · sériové číslo: %s · veľkosť: %s (%d B) · model: %s · oddiely: %d") % (
        device.get("path", ""), norm_id(device.get("serial")) or T("(žiadne)"), human_size(device.get("size", 0)),
        int(device.get("size") or 0), name, len(device.get("partitions") or []))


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
    return _gdbus(object_path(name), f"{UDISKS}.Block.Format", "dos", "{'erase': <'zero'>}", timeout=604800)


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


def gdbus_get_property_argv(object_path_: str, interface: str, prop: str) -> list[str]:
    return ["gdbus", "call", "--system", "--dest", UDISKS, "--object-path", object_path_, "--method",
            "org.freedesktop.DBus.Properties.Get", interface, prop]


def parse_drive_path(text: str) -> str:
    """Cesta objektu Drive z výstupu Properties.Get(Block, "Drive"); prázdny text = nič rozumné."""
    match = re.search(r"objectpath '(" + re.escape(UDISKS_ROOT) + r"/drives/[A-Za-z0-9_]+)'", text or "")
    return match.group(1) if match else ""


def parse_string_property(text: str) -> str:
    match = re.search(r"<'((?:[^'\\]|\\.)*)'>", text or "")
    return match.group(1) if match else ""


def udisks_drive_serial(name: str) -> str | None:
    """Sériové číslo jednotky podľa UDisks2 (Block.Drive → Drive.Serial); None = nepodarilo sa zistiť."""
    try:
        done = _run(gdbus_get_property_argv(object_path(name), f"{UDISKS}.Block", "Drive"), 15)
        drive = parse_drive_path(done.stdout) if done.returncode == 0 else ""
        if not drive:
            return None
        done = _run(gdbus_get_property_argv(drive, f"{UDISKS}.Drive", "Serial"), 15)
    except (OSError, subprocess.SubprocessError, WipeError):
        return None
    return norm_id(parse_string_property(done.stdout)) if done.returncode == 0 else None


def udisks_available() -> bool:
    if not shutil.which("gdbus"):
        return False
    try:
        done = subprocess.run(["gdbus", "call", "--system", "--dest", UDISKS, "--object-path", UDISKS_ROOT + "/Manager",  # console-ok: not on Windows (gdbus)
                               "--method", "org.freedesktop.DBus.Properties.Get", f"{UDISKS}.Manager", "Version"],
                              capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return False
    return done.returncode == 0


def _run(argv: list[str], timeout: int = 120) -> subprocess.CompletedProcess:
    return subprocess.run(argv, capture_output=True, text=True, timeout=timeout)  # console-ok: not on Windows (Linux udisks helper)


def _error_text(done: subprocess.CompletedProcess) -> str:
    text = (done.stderr or done.stdout or "").strip().splitlines()
    return text[-1][:300] if text else f"exit {done.returncode}"


class JobUnknown(Exception):
    """Stav úloh UDisks2 sa nepodarilo zistiť (chyba gdbus) – to nie je to isté ako „žiadna úloha“."""


def _job_for(block: str) -> tuple[str, dict] | None:
    """Beží úloha UDisks2 nad týmto blokovým zariadením? (cesta úlohy, vlastnosti); None = nebeží žiadna.
    Pri chybe gdbus vyhodí JobUnknown (nikdy ju nevydáva za „žiadna úloha“)."""
    try:
        listing = _run(gdbus_jobs_argv(), 15)
    except (OSError, subprocess.SubprocessError) as problem:
        raise JobUnknown(str(problem)) from problem
    if listing.returncode != 0:
        raise JobUnknown(_error_text(listing))
    for path in parse_job_nodes(listing.stdout):
        try:
            done = _run(gdbus_job_props_argv(path), 15)
        except (OSError, subprocess.SubprocessError, WipeError) as problem:
            raise JobUnknown(str(problem)) from problem
        if done.returncode != 0:
            if re.search(r"UnknownObject|No such object|does not exist|doesn't exist", done.stderr or ""):
                continue   # úloha medzitým skončila
            raise JobUnknown(_error_text(done))
        if block in parse_job_props(done.stdout).get("objects", []):
            return path, parse_job_props(done.stdout)
    return None


def _job_for_retry(block: str, tries: int = 5) -> tuple[str, dict] | None:
    """_job_for s niekoľkými pokusmi; ak stav ostane neznámy, vyhodí JobUnknown."""
    for attempt in range(tries):
        try:
            return _job_for(block)
        except JobUnknown:
            if attempt == tries - 1:
                raise
            time.sleep(1.0)
    return None


def _wipe_linux(device: dict, fs: str, label: str, progress: Callable, cancelled: threading.Event) -> None:
    if not udisks_available():
        raise WipeError(T("Na vymazanie celého zariadenia treba UDisks2 (služba udisks2 a príkaz gdbus). Nainštalujte balík udisks2 a skúste znova."))
    name = device["id"]
    block = object_path(name)
    if cancelled.is_set():
        raise WipeCancelled("before")
    progress(None, T("Odpájam oddiely…"))
    mounted = [p for p in device.get("partitions", []) if p.get("mountpoints")]
    for part in mounted:
        part_name = os.path.basename(part.get("path") or part.get("name") or "")
        done = _run(gdbus_unmount_argv(part_name), 60)
        if done.returncode != 0:
            raise WipeError(T("Nepodarilo sa odpojiť %s: %s") % (part_name, _error_text(done)))
    if cancelled.is_set():
        raise WipeCancelled("before")   # zatiaľ sa nič nezapísalo
    # Tesne pred nezvratným zápisom: zariadenie aj sériové číslo jednotky podľa UDisks2 musia byť stále tie isté.
    if not same_device(device, recheck(device)):
        raise WipeError(T("Zariadenie sa medzitým zmenilo alebo zmizlo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo."))
    expected_serial = norm_id(device.get("serial"))
    if expected_serial and (udisks_drive_serial(name) or "").lower() != expected_serial.lower():
        raise WipeError(T("Zariadenie sa medzitým zmenilo alebo zmizlo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo."))
    if cancelled.is_set():
        raise WipeCancelled("before")
    progress(0.0, T("Prepisujem celé zariadenie nulami…"))
    process = subprocess.Popen(gdbus_format_argv(name), stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)  # console-ok: not on Windows (gdbus)
    cancel_sent = False
    last = 0.0
    job_seen = None
    try:
        while process.poll() is None:
            time.sleep(1.0)
            try:
                found = _job_for(block)
            except JobUnknown:
                found = None   # zobrazenie priebehu nie je podmienka; zrušenie nižšie si stav overí samo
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
        # Zrušenie platí, až keď úloha UDisks2 naozaj zmizla (gdbus sa dá ukončiť, úloha v démone beží ďalej).
        waited = 0.0
        try:
            while _job_for(block) and waited < CANCEL_WAIT:
                time.sleep(1.0)
                waited += 1.0
            still_running = bool(_job_for(block))
        except JobUnknown:
            raise WipeCancelled("unsure") from None
        raise WipeCancelled("unsure" if still_running else "after")
    if process.returncode != 0:
        # gdbus mohol skončiť (časový limit, zrušené spojenie), no úloha v UDisks2 môže bežať ďalej.
        try:
            running = bool(_job_for_retry(block))
        except JobUnknown:
            raise WipeError(T("Nepodarilo sa zistiť, či prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.")) from None
        if running:
            raise WipeError(T("Prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova."))
        raise WipeError(T("Vymazanie zlyhalo: %s") % ((err or out or "").strip().splitlines() or [f"exit {process.returncode}"])[-1][:300])
    # Ak Format vrátil skôr než úloha skončila, počkáme na ňu.
    waited = 0
    try:
        while waited < 600 and _job_for_retry(block):
            if cancelled.is_set():
                raise WipeCancelled("after")
            time.sleep(1.0)
            waited += 1
        still_running = bool(_job_for_retry(block))
    except JobUnknown:
        raise WipeError(T("Nepodarilo sa zistiť, či prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova.")) from None
    if still_running:
        raise WipeError(T("Prepisovanie zariadenia ešte beží – oddiel sa nevytvoril. Zariadenie nevyťahujte; počkajte a naformátujte ho znova."))
    # Tesne pred formátovaním sa zariadenie znova overí (oddiely už nie sú, preto len základná identita).
    now = recheck(device)
    if not same_device(device, now, partitions=False):
        raise WipeError(T("Zariadenie sa počas vymazávania odpojilo alebo zmenilo – nový oddiel sa nevytvoril."))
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
$env:PSModulePath = "$WinDir\System32\WindowsPowerShell\v1.0\Modules"
$stage = 'pre'
function Decode([string]$h) { if ($h.Length -eq 0) { return '' }; $b = New-Object byte[] ($h.Length / 2); for ($i = 0; $i -lt $b.Length; $i++) { $b[$i] = [Convert]::ToByte($h.Substring(2 * $i, 2), 16) }; return [Text.Encoding]::UTF8.GetString($b) }
$StopFile = Decode $StopFileHex   # cesta môže mať diakritiku (meno používateľa) – preto hex
function Norm($x) { $t = [string]$x; $t = $t -replace '[\x00-\x1f\x7f]', ''; $t = $t -replace ' +', ' '; return $t.Trim(' ') }
function Test-ZeroBlock($stream, [long]$offset, [int]$count) {
    $stream.Seek($offset, [System.IO.SeekOrigin]::Begin) | Out-Null
    $buf = New-Object byte[] $count
    $got = 0
    while ($got -lt $count) {
        $n = $stream.Read($buf, $got, $count - $got)
        if ($n -le 0) { return $false }
        $got = $got + $n
    }
    for ($i = 0; $i -lt $count; $i = $i + 8) { if ([BitConverter]::ToInt64($buf, $i) -ne 0) { return $false } }
    return $true
}
function Test-ZeroSamples([string]$path, [long]$total) {
    $block = 1048576
    $offsets = New-Object System.Collections.ArrayList
    [void]$offsets.Add([long]0)
    for ($k = 1; $k -le 8; $k++) { [void]$offsets.Add([long]([Math]::Floor($total * $k / 9 / 4096) * 4096)) }
    [void]$offsets.Add([long]([Math]::Floor(($total - $block) / 4096) * 4096))
    $stream = [System.IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
    $checked = 0
    try {
        foreach ($off in $offsets) {
            if ($off -lt 0) { $off = 0 }
            $count = [int][Math]::Min([long]$block, [long]([Math]::Floor(($total - $off) / 4096) * 4096))
            if ($count -le 0) { continue }
            if (-not (Test-ZeroBlock $stream ([long]$off) $count)) { return $false }
            $checked = $checked + 1
        }
    } finally { $stream.Close() }
    # Poistka: overené musia byť naozaj prečítané bloky, nie prázdny zoznam.
    return ($checked -ge 2)
}
try {
    $serial = Decode $SerialHex
    $model = Decode $ModelHex
    $friendly = Decode $FriendlyHex
    $guid = Decode $GuidHex
    $signature = Decode $SignatureHex
    $uniqueId = Decode $UniqueIdHex
    $label = Decode $LabelHex
    $d = Get-Disk -Number $Number
    if ($d.Size -ne $Size) { exit 10 }
    if ((Norm $d.SerialNumber) -ne $serial) { exit 10 }
    if ((Norm $d.Model) -ne $model) { exit 10 }
    if ((Norm $d.FriendlyName) -ne $friendly) { exit 10 }
    if ((Norm $d.Guid) -ne $guid) { exit 10 }
    if ((Norm $d.Signature) -ne $signature) { exit 10 }
    if ((Norm $d.UniqueId) -ne $uniqueId) { exit 10 }
    $found = @(Get-Partition -DiskNumber $Number -ErrorAction SilentlyContinue | Sort-Object PartitionNumber)
    $now = (@($found | ForEach-Object { '{0}:{1}' -f $_.PartitionNumber, $_.Size })) -join ','
    if ($now -ne $PartsExpected) { exit 10 }
    foreach ($p in $found) {
        $l = ''
        if ($p.DriveLetter -and [int][char]$p.DriveLetter -ne 0) { $l = ([string]$p.DriveLetter).ToUpper() }
        if ($l -ne '' -and $OwnLetters.Contains($l)) { exit 11 }
    }
    if (@('USB', 'SD', 'MMC') -notcontains [string]$d.BusType) { exit 11 }
    if (@('SD', 'MMC') -contains [string]$d.BusType) {
        $wd = @(Get-CimInstance Win32_DiskDrive | Where-Object { [int]$_.Index -eq [int]$Number })[0]
        if (-not $wd -or ([string]$wd.MediaType).ToLower() -ne 'removable media') { exit 11 }
    }
    if (($d.IsBoot -ne $false) -or ($d.IsSystem -ne $false) -or ($d.IsReadOnly -ne $false)) { exit 11 }
    $pd = @(Get-PhysicalDisk | Where-Object { [string]$_.DeviceId -eq [string]$Number })[0]
    if ($pd -and ([string]$pd.MediaType -eq 'HDD')) { exit 11 }
    if ($Fs -eq 'FAT32' -and $d.Size -gt $Fat32Limit) { exit 14 }
    # Tesne pred zápisom: disk, ktorý vybral diskpart, musí byť ten istý (ID disku a názov v jeho výpise).
    $diskpart = "$WinDir\System32\diskpart.exe"
    $expectId = ''
    if ([string]$d.PartitionStyle -eq 'GPT') { $expectId = ([string]$d.Guid).Trim('{', '}') } else { $expectId = '{0:X8}' -f [uint32]$d.Signature }
    $dpDetail = ("select disk $Number`r`ndetail disk`r`n" | & $diskpart | Out-String)
    if ($LASTEXITCODE -ne 0 -or $expectId.Length -eq 0) { exit 19 }
    # Riadok „…: ID“ (aj v zátvorkách) – názov riadku sa nespolieha na jazyk; názov zväzku ani cesta inde ho nesplnia.
    if ($dpDetail -notmatch ('(?im)^[^\r\n]*[:\uFF1A]\s*\{?' + [regex]::Escape($expectId) + '\}?\s*$')) { exit 19 }
    # Meno sa neporovnáva: Get-Disk a diskpart ho píšu rôzne (Msft Virtual Disk / Microsoft Virtual Disk).
    # Zastavovací súbor vie len ZASTAVIŤ: skript nikdy nečíta jeho obsah, pýta sa len, či existuje.
    if (Test-Path -LiteralPath $StopFile) { exit 22 }
    $stage = 'post'
    # Príkazy idú diskpartu cez štandardný vstup (žiadny súbor so skriptom, ktorý by mohol používateľský proces zmeniť).
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $diskpart
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.CreateNoWindow = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $proc.StandardInput.WriteLine("select disk $Number")
    $proc.StandardInput.WriteLine('clean all')
    $proc.StandardInput.WriteLine('exit')
    $proc.StandardInput.Close()
    while (-not $proc.WaitForExit(1000)) {
        if (Test-Path -LiteralPath $StopFile) {
            try { $proc.Kill() } catch { }
            try { & "$WinDir\System32\taskkill.exe" /T /F /PID $proc.Id | Out-Null } catch { }
            [void]$proc.WaitForExit(10000)
            if (-not $proc.HasExited) { exit 20 }   # diskpart možno ešte beží – nevyťahovať
            exit 21
        }
    }
    $dpCode = $proc.ExitCode
    $dpText = ([string]$outTask.Result).Trim()
    if ($dpCode -ne 0 -or $dpText.Length -eq 0) { exit 12 }
    Update-HostStorageCache
    $verified = $false
    try { $verified = Test-ZeroSamples ('\\.\PhysicalDrive' + $Number) ([long]$Size) } catch { $verified = $false }
    if (-not $verified) { exit 16 }
    $after = Get-Disk -Number $Number
    if ([string]$after.PartitionStyle -ne 'RAW') { exit 15 }
    if (@(Get-Partition -DiskNumber $Number -ErrorAction SilentlyContinue).Count -ne 0) { exit 15 }
    Initialize-Disk -Number $Number -PartitionStyle MBR
    $p = New-Partition -DiskNumber $Number -UseMaximumSize -AssignDriveLetter
    Format-Volume -Partition $p -FileSystem $Fs -NewFileSystemLabel $label -Confirm:$false | Out-Null
    exit 0
} catch {
    if ($stage -eq 'pre') { exit 13 } else { exit 17 }
}
"""

def windows_exit_text(code: int) -> str:
    """Text chyby podľa návratového kódu povýšeného skriptu."""
    if code == 10:
        return T("Zariadenie sa medzitým zmenilo (iný kľúč, sériové číslo alebo veľkosť). Nič sa nezmazalo.")
    if code == 11:
        return T("Zariadenie už nie je vhodné na vymazanie (systémový disk, disk s touto aplikáciou, točivý disk alebo nie je USB/SD). Nič sa nezmazalo.")
    if code == 12:
        return T("Prepísanie celého zariadenia zlyhalo (diskpart). Zariadenie môže byť čiastočne vymazané – nepovažujte ho za použiteľné. Naformátujte ho znova.")
    if code == 13:
        return T("Zariadenie sa nepodarilo pripraviť na vymazanie (povýšený skript zlyhal). Nič sa nezmazalo.")
    if code == 14:
        return T("FAT32 sa vo Windowse dá vytvoriť len na zariadení do 32 GB. Zvoľte exFAT.")
    if code == 15:
        return T("Po prepísaní sa nepodarilo overiť, že je zariadenie prázdne (bez oddielov) – nepovažujte ho za vymazané. Naformátujte ho znova.")
    if code == 16:
        return T("Po prepísaní sa nepodarilo overiť, že je zariadenie vynulované – nepovažujte ho za vymazané ani za použiteľné. Naformátujte ho znova.")
    if code == 17:
        return T("Zariadenie sa prepísalo, ale oddiel sa nepodarilo vytvoriť alebo naformátovať – naformátujte ho znova.")
    if code == 21:
        return cancelled_text(WipeCancelled("after"))
    if code == 22:
        return cancelled_text(WipeCancelled("before"))
    if code == 19:
        return T("Disk vybraný v diskparte nesedí s overeným zariadením. Nič sa nezmazalo.")
    if code == STATE_UNKNOWN:
        return T("Nepodarilo sa zistiť, či vymazávanie ešte beží – môže stále bežať. Zariadenie nevyťahujte; počkajte a potom ho naformátujte znova.")
    if code == LAUNCH_FAILED:
        return T("Pomocný povýšený príkaz sa nepodarilo spustiť. Nič sa nezmazalo.")
    return T("Vymazanie zlyhalo (kód %d).") % code


STOP_FILE_PLACEHOLDER = "C:\\Windows\\Temp\\rsc-wipe-stop\\stop"   # len pre testy, ktoré skript len skladajú


def windows_script(device: dict, fs: str, label: str, own_letters=None, stop_file: str | None = None) -> str:
    """Celý text povýšeného skriptu: hlavička z overených hodnôt (celé číslo, číslo, hex, písmená A-Z, dvojica
    pevných slov) + pevné telo. Žiadny voľný text sa sem nedostane. Povýšený skript znova overí celý odtlačok
    disku (veľkosť, sériové číslo, model, GUID/Signature, oddiely) a odmietne disk s písmenom tejto aplikácie
    alebo domova (own_letters; predvolene sa zistia teraz)."""
    label = validate_label(fs, label)
    number, size = device.get("number"), device.get("size")
    if isinstance(number, bool) or not isinstance(number, int) or number < 0 or number > 4096:
        raise WipeError(T("Nepodporované číslo disku."))
    if isinstance(size, bool) or not isinstance(size, int) or size <= 0:
        raise WipeError(T("Nepodporovaná veľkosť disku."))
    letters = _windows_own_letters() if own_letters is None else own_letters
    clean = sorted({str(x).upper().rstrip(":\\") for x in letters})
    if any(not re.fullmatch(r"[A-Z]", x) for x in clean):
        raise WipeError(T("Nepodporované písmeno disku."))

    def hexed(value) -> str:
        return norm_id(value).encode("utf-8").hex()
    numbered = sorted((_int(p.get("number")), _int(p.get("size"))) for p in device.get("partitions") or [])
    parts = ",".join(f"{n}:{z}" for n, z in numbered)
    win_dir = _windows_directory()
    if not re.fullmatch(r"[A-Za-z]:\\[A-Za-z0-9:\\ _.()-]*", win_dir) or ".." in win_dir:
        raise WipeError(T("Nepodarilo sa zistiť adresár Windows."))
    stop_file = STOP_FILE_PLACEHOLDER if stop_file is None else stop_file
    # Ide v hex ako ostatné hodnoty, takže môže mať aj diakritiku; musí byť absolútna a bez „..“.
    if not re.match(r"[A-Za-z]:\\", stop_file) or ".." in stop_file or any(ord(c) < 32 for c in stop_file):
        raise WipeError(T("Nepodarilo sa pripraviť dočasnú zložku pre zrušenie."))
    header = (f"$Number = {number}\n$Size = {size}\n$SerialHex = '{hexed(device.get('serial'))}'\n"
              f"$ModelHex = '{hexed(device.get('model_raw'))}'\n$FriendlyHex = '{hexed(device.get('friendly'))}'\n"
              f"$GuidHex = '{hexed(device.get('guid'))}'\n$SignatureHex = '{hexed(device.get('signature'))}'\n"
              f"$UniqueIdHex = '{hexed(device.get('unique_id'))}'\n$PartsExpected = '{parts}'\n$OwnLetters = '{''.join(clean)}'\n"
              f"$LabelHex = '{label.encode('utf-8').hex()}'\n"
              f"$Fs = '{'exFAT' if fs == 'exfat' else 'FAT32'}'\n$Fat32Limit = {FAT32_WINDOWS_LIMIT}\n"
              f"$WinDir = '{win_dir}'\n$StopFileHex = '{stop_file.encode('utf-8').hex()}'\n")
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
        return None if ctypes.GetLastError() == 1223 else LAUNCH_FAILED   # ERROR_CANCELLED; iná chyba = nespustilo sa, nič sa nezmazalo
    # Bez časového limitu: čaká sa, kým povýšený proces skončí (prepis veľkého média môže trvať hodiny).
    while True:
        waited = ctypes.windll.kernel32.WaitForSingleObject(info.hProcess, 1000)
        if waited != 0x102:   # WAIT_TIMEOUT
            break
        tick()
    code = wintypes.DWORD()
    got = ctypes.windll.kernel32.GetExitCodeProcess(info.hProcess, ctypes.byref(code))
    ctypes.windll.kernel32.CloseHandle(info.hProcess)
    if waited != 0 or not got or code.value == 259:   # WAIT_FAILED alebo STILL_ACTIVE: stav neznámy
        return STATE_UNKNOWN
    return code.value


def can_cancel() -> bool:
    """Zrušiť sa dá všade; vo Windowse cez zastavovací súbor, ktorý povýšený skript sleduje."""
    return True


def _wipe_windows(device: dict, fs: str, label: str, progress: Callable, cancelled: threading.Event) -> None:
    if fs == "fat32" and device["size"] > FAT32_WINDOWS_LIMIT:
        raise WipeError(T("FAT32 sa vo Windowse dá vytvoriť len na zariadení do 32 GB. Zvoľte exFAT."))
    folder = tempfile.mkdtemp(prefix="rscwipe")   # súkromná zložka (len pre tohto používateľa)
    stop_file = ntpath.join(folder, "stop")
    try:
        script = windows_script(device, fs, label, stop_file=stop_file)
        argv = windows_argv(script)
        started = time.monotonic()
        expected = max(30.0, device["size"] / WINDOWS_SPEED)
        progress(None, T("Čakám na povolenie Windowsu – v jeho okne kliknite Áno („Windows PowerShell“ je krok Rsync Commandera)."))
        if cancelled.is_set():
            raise WipeCancelled("before")

        def stop() -> None:
            if cancelled.is_set() and not os.path.exists(stop_file):
                try:
                    open(stop_file, "x").close()
                except OSError:
                    pass

        def tick() -> None:
            stop()
            progress(min(0.95, (time.monotonic() - started) / expected), T("Prepisujem celé zariadenie nulami…"))
        code = _run_elevated(argv, tick)
        if code is None:
            raise WipeError(T("Povolenie správcu sa neudelilo. Nič sa nezmazalo."))
        if code in (21, 22):
            raise WipeCancelled("after" if code == 21 else "before")
        if code != 0:
            if cancelled.is_set() and code == STATE_UNKNOWN:
                raise WipeCancelled("unsure")
            raise WipeError(windows_exit_text(code))
    finally:
        shutil.rmtree(folder, ignore_errors=True)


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
    if ON_MAC:
        # Na macOS maže jadro appky (diskutil): samo znova overí zariadenie podľa odtlačku z výpisu.
        _wipe_mac(device, fs, label, progress, cancelled)
        progress(1.0, T("Hotovo"))
        return done_text(fs, label)
    if sys.platform not in ("linux", "win32"):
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
