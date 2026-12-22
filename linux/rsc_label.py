"""„Premenovať USB kľúč, kartu alebo externý disk“: zmení sa LEN meno zväzku (popisok súborového systému), žiadne dáta,
žiadna tabuľka oddielov, žiadne formátovanie. Spoločné pre okno Qt (rsync_commander.py), rscc (rscc label-device) a
rscc ui – čistý Python bez Qt. Na macOS to robí jadro appky (`--label-list` / `--label-device`, DeviceLabel.swift);
toto jadro tam len volá príkazy a zrkadlí jeho pravidlá.

Zásady (bezpečnosť):
- ponúkajú sa len zväzky (oddiely so súborovým systémom) na zariadeniach, ktoré ponúka rsc_wipe.list_devices(): len USB
  a SD/MMC, nikdy interný disk, disk so systémom, domovským priečinkom, odkladacím priestorom, stránkovacím súborom
  alebo touto aplikáciou; dôvody odmietnutia sú tie isté;
- tesne pred zápisom sa všetko znova zistí a odtlačok (zariadenie + oddiel: cesta, veľkosť, systém súborov, meno, UUID)
  musí sedieť s tým, čo používateľ videl – inak sa nič nezmení;
- žiadny shell: príkazy sú zoznamy argumentov; meno ide ako JEDEN prvok (gdbus: ako doslovný text GVariant s únikmi,
  Windows: cez API SetVolumeLabelW alebo premennú prostredia, nikdy nie do textu skriptu); meno nikdy nezačína „-“;
- Linux: UDisks2 cez gdbus (Filesystem.SetLabel), bez sudo; polkit rozhoduje. Systémy FAT, exFAT, NTFS a XFS sa nedajú
  premenovať pripojené: zväzok sa odpojí, premenuje a znova pripojí (ext2/3/4 a btrfs sa premenujú pripojené);
- Windows: SetVolumeLabelW na ceste zväzku (\\\\?\\Volume{GUID}\\ – nezávisí od písmena, ktoré sa môže presunúť);
  ak zlyhá, rovnaká zmena cez PowerShell Set-Volume s PEVNÝM skriptom a menom v premennej prostredia. Povýšenie (UAC)
  sa nerobí: pri odmietnutí sa to len povie.

Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_label.T = …).
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import unicodedata
from typing import Callable

import rsc_wipe


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom; predvolene preklad z rsc_wipe
    return rsc_wipe.T(text)


class LabelError(Exception):
    """Premenovanie sa nespravilo alebo zlyhalo; text je pre používateľa."""


UDISKS = rsc_wipe.UDISKS
UDISKS_ROOT = rsc_wipe.UDISKS_ROOT

KIND_FAT, KIND_EXFAT, KIND_NTFS, KIND_EXT, KIND_BTRFS, KIND_XFS, KIND_GENERAL = (
    "fat", "exfat", "ntfs", "ext", "btrfs", "xfs", "general")
NEEDS_UNMOUNT = {KIND_FAT, KIND_EXFAT, KIND_NTFS, KIND_XFS}   # UDisks tieto systémy za chodu premenovať nevie
FAT_FS = {"vfat", "msdos", "fat", "fat12", "fat16", "fat32"}
EXFAT_FORBIDDEN = set('"*/:<>?\\|')
# lsblk fstype, ktoré nie sú súborové systémy na premenovanie (odkladací priestor, členy zväzkov): nezobrazujú sa vôbec.
NOT_VOLUMES = {"swap", "lvm2_member", "linux_raid_member", "zfs_member", "bcache", "ceph_bluestore", "drbd"}
LOCKED_FS = {"crypto_luks", "bitlocker"}
# Nástroje, ktoré UDisks2 volá, a balíky, ktoré ich dodávajú (text chyby, keď chýbajú).
TOOLS = {KIND_FAT: (("fatlabel", "dosfslabel"), "dosfstools"), KIND_EXFAT: (("exfatlabel", "tune.exfat"), "exfatprogs"),
         KIND_NTFS: (("ntfslabel",), "ntfs-3g"), KIND_EXT: (("e2label", "tune2fs"), "e2fsprogs"),
         KIND_BTRFS: (("btrfs",), "btrfs-progs"), KIND_XFS: (("xfs_admin",), "xfsprogs")}
WIN_ACCESS_DENIED = 5
GDBUS_TIMEOUT = 120    # s: voľba gdbus --timeout (odpojenie kľúča s množstvom nezapísaných dát trvá dlhšie než predvolených ~25 s)
RUN_TIMEOUT = 150      # s: limit podprocesu gdbus, o chvíľu dlhší než GDBUS_TIMEOUT
# Systémové oddiely, ktoré sa nepremenúvajú (len tieto typy, nič iné sa neuhaduje): GPT GUID (malými písmenami) a MBR 0xEF.
SYSTEM_GPT_TYPES = {"c12a7328-f81f-11d2-ba4b-00a0c93ec93b",   # EFI System Partition
                    "e3c9e316-0b5c-4db8-817d-f92df00215ae",   # Microsoft reserved
                    "de94bba4-06d1-4d40-a16a-bfd50179d6ac",   # Windows recovery environment
                    "21686148-6449-6e6f-744e-656564454649"}   # BIOS boot
SYSTEM_MBR_TYPES = {"ef", "0xef", "239"}
# Dôvody odmietnutia celého zariadenia, ktoré sú len šum (každý interný disk, loop…): v zozname „nedá sa premenovať“ sa nevypisujú.
NOISE_REASONS = {"not a whole disk", "virtual or unsupported device name", "not a USB stick or memory card", "internal bus",
                 "no medium", "not USB / SD / MMC"}


def kind_of(fs: str) -> str | None:
    """Druh súborového systému z hľadiska pravidiel mena a postupu; None = tu sa premenovať nedá."""
    name = (fs or "").lower()
    if name in FAT_FS:
        return KIND_FAT
    if name in ("exfat", "ntfs", "btrfs", "xfs"):
        return name
    if name in ("ext2", "ext3", "ext4"):
        return KIND_EXT
    if name in ("apfs", "hfs", "hfsplus"):
        return KIND_GENERAL
    return None


def fs_title(fs: str, given: str = "") -> str:
    name = (fs or "").lower()
    if given:
        return given
    return {"vfat": "FAT", "msdos": "FAT", "exfat": "exFAT", "ntfs": "NTFS", "btrfs": "Btrfs", "xfs": "XFS",
            "apfs": "APFS", "hfs": "HFS+"}.get(name, fs or "")


def changed_text() -> str:
    return T("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nezmenilo. Vyberte ho znova.")


def _host() -> str:
    return "windows" if rsc_wipe.ON_WINDOWS else ("mac" if rsc_wipe.ON_MAC else "linux")


# MARK: - Meno ---------------------------------------------------------------------------------------

def _utf16(text: str) -> int:
    return len(text.encode("utf-16-le", "surrogatepass")) // 2


def _trim(text: str) -> str:
    """Okraje bez medzier ako `whitespacesAndNewlines` v Swifte: Python `strip()` by navyše zahodil U+001C–U+001F
    (riadiace znaky), ktoré majú byť odmietnuté, nie ticho odstránené."""
    def blank(char: str) -> bool:
        return char.isspace() and not 0x1C <= ord(char) <= 0x1F
    start, end = 0, len(text)
    while start < end and blank(text[start]):
        start += 1
    while end > start and blank(text[end - 1]):
        end -= 1
    return text[start:end]


def _bad_char(char: str) -> bool:
    """Riadiace znaky, oddeľovače riadka a odseku a formátovacie znaky meniace smer písma (ako DeviceLabel.badScalar)."""
    code = ord(char)
    return unicodedata.category(char) in ("Cc", "Zl", "Zp") or 0x202A <= code <= 0x202E or 0x2066 <= code <= 0x2069


def check_name(raw: str, fs: str, platform: str | None = None) -> tuple[str | None, str | None]:
    """Skontroluje a upraví nové meno podľa súborového systému (rovnaké pravidlá ako DeviceLabel.check na macOS):
    (meno, None) alebo (None, vysvetlenie). FAT: najviac 11 znakov, ASCII, veľké písmená (pravidlá rsc_wipe);
    exFAT 11 jednotiek UTF-16 (rovnako ako pri formátovaní v rsc_wipe; na macOS 11 bajtov UTF-8); NTFS 32; ext2/3/4 16 bajtov;
    btrfs 255 bajtov; XFS 12 bajtov bez medzier. Nikdy prázdne, nikdy nezačína „-“, bez riadiacich znakov,
    zalomení riadka a lomítka."""
    platform = platform or _host()
    kind = kind_of(fs)
    text = _trim(raw or "")
    if not text:
        return None, T("Meno nesmie byť prázdne.")
    # Meno sa nikdy nezačína „-“: nástroj by ho mohol vziať za voľbu.
    if text.startswith("-"):
        return None, T("Meno nesmie začínať pomlčkou.")
    try:
        text.encode("utf-8")
        bad = False
    except UnicodeEncodeError:
        bad = True
    bad = bad or any(_bad_char(c) for c in text) or "/" in text
    if kind == KIND_FAT:
        problem = T("Meno: najviac %d znakov – písmená bez diakritiky, číslice, medzera, _ a -.") % 11
        if bad:
            return None, problem
        try:
            name = rsc_wipe.validate_label("fat32", text)
            if platform == "mac":
                rsc_wipe.mac_label_check(name)
        except rsc_wipe.WipeError:
            return None, problem
        return (name, None) if name else (None, problem)
    if kind == KIND_EXFAT or kind == KIND_NTFS:
        if platform == "mac" and kind == KIND_EXFAT:
            if bad or any(c in EXFAT_FORBIDDEN for c in text) or len(text.encode("utf-8")) > 11:
                return None, T("Meno: najviac 11 bajtov (písmeno s diakritikou má 2), bez lomítok, dvojbodky, úvodzoviek a znakov * ? < > |.")
            return text, None
        limit = rsc_wipe.label_limit("exfat") if kind == KIND_EXFAT else 32   # exFAT ako pri formátovaní: 11 jednotiek UTF-16
        if bad or any(c in EXFAT_FORBIDDEN for c in text) or _utf16(text) > limit:
            return None, T("Meno: najviac %d znakov, bez lomítok, dvojbodky, úvodzoviek a znakov * ? < > |.") % limit
        return text, None
    if kind in (KIND_EXT, KIND_BTRFS):
        limit = 16 if kind == KIND_EXT else 255
        if bad or len(text.encode("utf-8")) > limit:
            return None, T("Meno: najviac %d bajtov (písmeno s diakritikou má 2), bez lomítka.") % limit
        return text, None
    if kind == KIND_XFS:
        if bad or " " in text or len(text.encode("utf-8")) > 12:
            return None, T("Meno: najviac 12 bajtov, bez medzier a lomítok.")
        return text, None
    if kind == KIND_GENERAL:
        if bad or ":" in text or text.startswith(".") or len(text.encode("utf-8")) > 255:
            return None, T("Meno: najviac 255 bajtov, bez „/“ a „:“, nesmie začínať bodkou.")
        return text, None
    return None, T("Súborový systém sa tu premenovať nedá.")


# MARK: - Zväzky: spoločné ----------------------------------------------------------------------------

def _text(value) -> str:
    return rsc_wipe._text(value)


def _layout(device: dict) -> list:
    """Rozloženie zariadenia bez mien oddielov (premenovanie ho nemení): základ + podpis disku + oddiely."""
    signature = [_text(device.get(key)).lower() for key in ("ptuuid", "guid", "signature", "unique_id", "friendly", "model_raw")]
    parts = sorted([_text(p.get("name")), rsc_wipe._int(p.get("number")), _text(p.get("fstype")), _text(p.get("uuid")).lower(),
                    _text(p.get("partuuid")).lower(), _text(p.get("guid")).lower(), rsc_wipe._int(p.get("size"))]
                   for p in device.get("partitions") or [])
    return [list(rsc_wipe.identity(device, partitions=False)), signature, parts]


def make_identity(volume: dict, device: dict) -> str:
    """Odtlačok zväzku: rozloženie zariadenia + id, cesta, veľkosť, súborový systém, meno a UUID oddielu."""
    parts = [_layout(device), volume["platform"], volume["id"], volume.get("path", ""), volume["size"], volume["fs"],
             volume["name"], volume.get("uuid", ""), volume.get("volumePath", "")]
    return hashlib.sha256(json.dumps(parts, ensure_ascii=False, sort_keys=True, default=str).encode("utf-8", "surrogatepass")).hexdigest()


def is_system_partition(part_type: str) -> bool:
    """Je typ oddielu (GPT GUID so zátvorkami alebo bez, alebo MBR 0xEF) systémový: EFI, obnova, rezerva Microsoftu, BIOS boot?"""
    kind = _text(part_type).strip().strip("{}").strip().lower()
    return kind in SYSTEM_GPT_TYPES or kind in SYSTEM_MBR_TYPES


def refusal(volume: dict) -> str | None:
    """Dôvod, prečo sa zväzok nedá premenovať, alebo None."""
    if is_system_partition(volume.get("partType", "")):
        return T("Systémový oddiel (EFI/obnova) – nepremenúva sa.")
    if volume.get("locked"):
        return T("Zväzok je zamknutý (šifrovaný) – najprv ho odomknite.")
    if kind_of(volume["fs"]) is None:
        return T("Súborový systém „%s“ sa tu premenovať nedá.") % volume["fsTitle"]
    if volume.get("readonly"):
        return T("Zariadenie je len na čítanie (prepínač zámku na karte?).")
    return None


def make_title(volume: dict, media: str) -> str:
    return " · ".join([volume["name"] or volume["id"], volume["fsTitle"], rsc_wipe.human_size(volume["size"]),
                       media or volume["device"], volume.get("shown") or volume["id"]])


def _finish(volumes_ok: list, volumes_refused: list, volume: dict, device: dict) -> None:
    volume["identity"] = make_identity(volume, device)
    volume["title"] = make_title(volume, device.get("model") or "")
    reason = refusal(volume)
    if reason:
        volumes_refused.append({"id": volume["id"], "name": volume["name"] or volume["id"], "reason": reason})
    else:
        volumes_ok.append(volume)


def unformatted_entry(device: dict) -> dict:
    """Zariadenie je pripojené, ale nemá žiadny zväzok (bez oddielov alebo bez súborového systému): nie je naformátované."""
    return {"id": "", "name": device.get("model") or device.get("id") or "", "reason": T("Žiadny zväzok (prázdne, zašifrované alebo nečitateľné)."), "unformatted": True}


def device_refusals(refused: list) -> list[dict]:
    """Odmietnuté zariadenia z rsc_wipe (cesta, dôvod) bez šumu (interné disky, loop…)."""
    return [{"id": "", "name": path, "reason": reason} for path, reason in refused if reason not in NOISE_REASONS]


# MARK: - Zväzky: Linux --------------------------------------------------------------------------------

def parse_parttypes(json_text: str) -> dict:
    """{názov oddielu: typ malými písmenami} z `lsblk -J -o NAME,PARTTYPE` (GPT GUID, MBR „0xef“…); prázdny pri chybe."""
    found: dict = {}

    def walk(nodes) -> None:
        for node in nodes if isinstance(nodes, list) else []:
            if isinstance(node, dict):
                kind = _text(node.get("parttype")).strip().lower()
                if kind:
                    found[_text(node.get("name"))] = kind
                walk(node.get("children"))
    try:
        walk((json.loads(json_text) or {}).get("blockdevices"))
    except (ValueError, AttributeError):
        return {}
    return found


def _lsblk_parttypes() -> dict:
    """Typy oddielov: samostatné volanie lsblk (výpis vymazania PARTTYPE nežiada); bez neho (starý lsblk) prázdny slovník."""
    try:
        done = subprocess.run(["lsblk", "-J", "-o", "NAME,PARTTYPE"], capture_output=True, text=True, timeout=20)  # console-ok: not on Windows (lsblk)
    except (OSError, subprocess.SubprocessError):
        return {}
    return parse_parttypes(done.stdout) if done.returncode == 0 else {}


def linux_volumes(devices: list[dict], lsblk_text: str = "", parttypes: dict | None = None) -> tuple[list[dict], list[dict]]:
    """Zväzky zariadení z rsc_wipe.parse_lsblk (+ celé zariadenie bez tabuľky oddielov z toho istého výstupu lsblk).
    parttypes = {názov oddielu: typ} (parse_parttypes): systémové oddiely (EFI, obnova…) sa odmietnu."""
    parttypes = parttypes or {}
    top: dict = {}
    try:
        data = json.loads(lsblk_text) if lsblk_text else {}
        for node in data.get("blockdevices") or []:
            if isinstance(node, dict):
                top[_text(node.get("name"))] = node
    except ValueError:
        top = {}
    ok: list = []
    refused: list = []
    for device in devices:
        parts = list(device.get("partitions") or [])
        node = top.get(device["id"]) or {}
        if not parts and _text(node.get("fstype")):   # súborový systém na celom disku („superfloppy“)
            mounts = rsc_wipe._mounts(node)
            parts = [{"name": device["id"], "path": device["path"], "label": _text(node.get("label")), "fstype": _text(node.get("fstype")),
                      "uuid": _text(node.get("uuid")), "partuuid": "", "mountpoint": mounts[0] if mounts else "", "mountpoints": mounts,
                      "size": device["size"], "type": "disk"}]
        snapshot = dict(device, partitions=parts)
        before = len(ok) + len(refused)
        for part in parts:
            fstype = _text(part.get("fstype"))
            if part.get("type") not in ("part", "disk", "") or not fstype or fstype.lower() in NOT_VOLUMES:
                continue
            name = os.path.basename(_text(part.get("path")) or _text(part.get("name")))
            if not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", name):
                continue
            mounts = [m for m in part.get("mountpoints") or [] if isinstance(m, str) and m]
            volume = {"platform": "linux", "id": name, "path": _text(part.get("path")) or "/dev/" + name, "device": device["id"],
                      "media": device.get("model") or "", "name": _text(part.get("label")), "fs": fstype.lower(),
                      "fsTitle": fs_title(fstype), "size": rsc_wipe._int(part.get("size")), "mountPoint": mounts[0] if mounts else "",
                      "mountPoints": mounts, "uuid": _text(part.get("uuid")), "locked": fstype.lower() in LOCKED_FS,
                      "shown": _text(part.get("path")) or "/dev/" + name, "partType": parttypes.get(name, "")}
            _finish(ok, refused, volume, snapshot)
        # Len keď žiadny oddiel nemá súborový systém (swap či člen LVM sú naformátované, len to nie sú zväzky na premenovanie).
        if len(ok) + len(refused) == before and not any(_text(part.get("fstype")) for part in parts):
            refused.append(unformatted_entry(device))
    return ok, refused


def _linux_list() -> tuple[list[dict], list[dict]]:
    gone: list = []
    text = rsc_wipe._lsblk()
    devices = rsc_wipe.parse_lsblk(text, rsc_wipe._own_mount_points(), rsc_wipe._sd_types(), gone, rsc_wipe._sysfs_paths(),
                                   rsc_wipe._system_context()) if text else []
    ok, refused = linux_volumes(devices, text, _lsblk_parttypes() if text else {})
    return ok, device_refusals(gone) + refused


# MARK: - Zväzky: Windows -------------------------------------------------------------------------------

_MARK = "[pscustomobject]@{PartitionNumber=$p.PartitionNumber;DriveLetter=$dl;"
# Ten istý výpis ako pri vymazaní, len s cestou zväzku (\\?\Volume{GUID}\ – nezávisí od písmena) a veľkosťou zväzku navyše.
WINDOWS_LABEL_LIST_SCRIPT = (rsc_wipe.WINDOWS_LIST_SCRIPT.replace(_MARK, _MARK + "VolumePath=[string]$v.UniqueId;VolumeSize=[string]$v.Size;")
                             if _MARK in rsc_wipe.WINDOWS_LIST_SCRIPT else "")
# Pevný skript záložnej cesty (Set-Volume): všetko, čo je premenné, ide cez premenné prostredia, nikdy do textu.
WINDOWS_SET_SCRIPT = (
    "$ErrorActionPreference='Stop';"
    "try {"
    "$v=@(Get-Volume -UniqueId $env:RSC_LABEL_ID);"
    "if ($v.Count -ne 1) { exit 21 };"
    "if ([string]$v[0].FileSystemLabel -ne [string]$env:RSC_LABEL_OLD -or [string]$v[0].FileSystem -ne [string]$env:RSC_LABEL_FS "
    "-or [string]$v[0].Size -ne [string]$env:RSC_LABEL_SIZE) { exit 21 };"
    "$v[0] | Set-Volume -NewFileSystemLabel $env:RSC_LABEL_NAME;"
    "exit 0"
    "} catch { $m=[string]$_.Exception.Message; "
    "if ($m -match 'denied|0x80070005|privilege|elevat|permission') { exit 23 }; "
    "[Console]::Error.WriteLine($m); exit 1 }"
)
PS_CHANGED, PS_DENIED = 21, 23


def windows_volumes(devices: list[dict], extras: dict | None = None) -> tuple[list[dict], list[dict]]:
    """Zväzky zariadení z rsc_wipe.parse_windows; extras = {(číslo disku, číslo oddielu): {"VolumePath", "VolumeSize"}}."""
    extras = extras or {}
    ok: list = []
    refused: list = []
    for device in devices:
        before = len(ok) + len(refused)
        for part in device.get("partitions") or []:
            fs = _text(part.get("fstype"))
            if not fs or fs.lower() == "raw":
                continue
            extra = extras.get((device["number"], part.get("number"))) or {}
            letter = _text(part.get("mountpoint"))[:1].upper()
            shown = letter + ":" if letter else part["name"]
            volume = {"platform": "windows", "id": shown, "path": "", "device": device["id"], "media": device.get("model") or "",
                      "name": _text(part.get("label")), "fs": fs.lower(), "fsTitle": fs_title(fs, fs), "size": rsc_wipe._int(part.get("size")),
                      "mountPoint": _text(part.get("mountpoint")), "mountPoints": part.get("mountpoints") or [],
                      "uuid": _text(extra.get("VolumePath")), "volumePath": _text(extra.get("VolumePath")),
                      "volumeSize": _text(extra.get("VolumeSize")), "partition": part["name"], "shown": shown,
                      "partType": _text(extra.get("GptType")) or _text(extra.get("MbrType"))}
            if not volume["volumePath"] and not letter:
                refused.append({"id": shown, "name": volume["name"] or shown, "reason": T("Zväzok nie je pripojený – pripojte ho a skúste znova.")})
                continue
            _finish(ok, refused, volume, device)
        if len(ok) + len(refused) == before:
            refused.append(unformatted_entry(device))
    return ok, refused


def _windows_extras(text: str) -> dict:
    extras: dict = {}
    try:
        data = json.loads(text.lstrip("\ufeff"))
    except ValueError:
        return extras
    for disk in [data] if isinstance(data, dict) else data if isinstance(data, list) else []:
        parts = disk.get("Partitions") if isinstance(disk, dict) else None
        for part in [parts] if isinstance(parts, dict) else parts or []:
            if isinstance(part, dict) and isinstance(disk.get("Number"), int):
                extras[(disk["Number"], rsc_wipe._int(part.get("PartitionNumber")))] = part
    return extras


def _windows_list() -> tuple[list[dict], list[dict]]:
    if not WINDOWS_LABEL_LIST_SCRIPT:
        return [], []
    try:
        done = subprocess.run([rsc_wipe._windows_powershell(), "-NoProfile", "-NonInteractive", "-Command", WINDOWS_LABEL_LIST_SCRIPT],
                              capture_output=True, timeout=60, **rsc_wipe.NO_WINDOW)
        letters = rsc_wipe._windows_own_letters()
    except (OSError, subprocess.SubprocessError, rsc_wipe.WipeError):
        return [], []
    text = done.stdout.decode("utf-8", "replace")
    if done.returncode != 0 or not text.strip():
        return [], []
    gone: list = []
    devices = rsc_wipe.parse_windows(text, letters, gone)
    ok, refused = windows_volumes(devices, _windows_extras(text))
    return ok, device_refusals(gone) + refused


# MARK: - Zväzky: macOS (jadro appky) ---------------------------------------------------------------------

ENGINE: str | None = None


def _engine() -> str:
    engine = ENGINE or rsc_wipe.ENGINE or os.environ.get("RSYNCCOMMANDER_ENGINE", "")
    if not engine or not os.path.isfile(engine):
        raise LabelError(T("Jadro Rsync Commandera sa nenašlo."))
    return engine


def parse_mac(json_text: str) -> tuple[list[dict], list[dict]]:
    """Výstup `RsyncCommander --label-list` → zväzky v rovnakom tvare ako na Linuxe/Windowse."""
    try:
        data = json.loads(json_text)
    except ValueError:
        return [], []
    if not isinstance(data, dict):
        return [], []
    ok = []
    for raw in data.get("volumes") or []:
        if not isinstance(raw, dict):
            continue
        ident = _text(raw.get("id"))
        token = _text(raw.get("identity"))
        if not re.fullmatch(r"disk[0-9]+(s[0-9]+)?", ident) or not re.fullmatch(r"[0-9a-f]{64}", token):
            continue
        fs = _text(raw.get("fs")).lower()
        ok.append({"platform": "mac", "id": ident, "path": "/dev/" + ident, "device": _text(raw.get("device")), "media": _text(raw.get("media")),
                   "name": _text(raw.get("name")), "fs": fs, "fsTitle": _text(raw.get("fsTitle")) or fs_title(fs),
                   "size": rsc_wipe._int(raw.get("size")), "mountPoint": _text(raw.get("mountPoint")),
                   "mountPoints": [_text(raw.get("mountPoint"))] if _text(raw.get("mountPoint")) else [],
                   "title": _text(raw.get("title")) or ident, "identity": token, "shown": ident})
    refused = [{"id": _text(r.get("id")), "name": _text(r.get("name")), "reason": _text(r.get("reason")),
                "unformatted": r.get("unformatted") is True}
               for r in data.get("refused") or [] if isinstance(r, dict)]
    return ok, refused


def _mac_list() -> tuple[list[dict], list[dict]]:
    try:
        done = subprocess.run([_engine(), "--label-list"], capture_output=True, stdin=subprocess.DEVNULL, timeout=60)  # console-ok: not on Windows (macOS engine)
    except (OSError, subprocess.SubprocessError, LabelError):
        return [], []
    return parse_mac(done.stdout.decode("utf-8", "replace")) if done.returncode == 0 else ([], [])


def list_volumes() -> tuple[list[dict], list[dict]]:
    """(zväzky, ktoré sa dajú premenovať; odmietnuté ako {"id", "name", "reason"}) pre tento systém."""
    if rsc_wipe.ON_WINDOWS:
        return _windows_list()
    if rsc_wipe.ON_MAC:
        return _mac_list()
    return _linux_list()


def find_volume(volumes: list[dict], wanted: str) -> dict | None:
    """Zväzok podľa id („sdb1“, „E:“, „disk4s1“), cesty („/dev/sdb1“), písmena („E“, „E:\\“) alebo, ak je jednoznačné,
    mena či prípojného bodu."""
    key = (wanted or "").strip()
    if not key:
        return None
    low = key.lower()
    for volume in volumes:
        names = {volume["id"].lower(), (volume.get("path") or "").lower(), (volume.get("partition") or "").lower()}
        wanted_names = {low}
        if volume["platform"] == "windows" and re.fullmatch(r"[A-Za-z](:\\?)?", key):
            wanted_names.add(key[0].lower() + ":")
        if wanted_names & (names - {""}):
            return volume
    for pick in (lambda v: v["name"] == key, lambda v: v["name"].lower() == low, lambda v: key in v.get("mountPoints", [])):
        matches = [v for v in volumes if pick(v)]
        if len(matches) == 1:
            return matches[0]
    return None


# MARK: - Premenovanie --------------------------------------------------------------------------------------

class Hooks:
    """Vonkajšie závislosti; v teste sa nahrádzajú predstieranými."""

    def __init__(self) -> None:
        self.list: Callable[[], tuple[list, list]] = list_volumes
        self.run: Callable[[list, int], subprocess.CompletedProcess] = rsc_wipe._run              # gdbus (argv, časový limit)
        self.udisks: Callable[[], bool] = rsc_wipe.udisks_available
        self.which: Callable[[str], str | None] = _which
        self.windows_api: Callable[[str, str], int] = _windows_set_label                           # (cesta zväzku, meno) → kód chyby, 0 = ok
        self.windows_powershell: Callable[[dict], subprocess.CompletedProcess] = _windows_powershell_set
        self.engine_run: Callable[[list], subprocess.CompletedProcess] = _engine_run


def _which(tool: str) -> str | None:
    extra = os.pathsep.join(["/usr/sbin", "/sbin", "/usr/local/sbin"])
    return shutil.which(tool, path=os.environ.get("PATH", "") + os.pathsep + extra)


def gvariant_string(text: str) -> str:
    """Doslovný text GVariant pre gdbus: v apostrofoch, „\\“ a „'“ s únikom; riadiace znaky tu už neprejdú."""
    return "'" + text.replace("\\", "\\\\").replace("'", "\\'") + "'"


def gdbus_set_label_argv(partition_name: str, name: str, timeout: int | None = GDBUS_TIMEOUT) -> list[str]:
    """Filesystem.SetLabel(label, {}) s `--timeout` (pred parametrami); meno je JEDEN prvok zoznamu a nikdy nezačína „-“
    (ani bez apostrofov)."""
    if name.startswith("-"):
        raise LabelError(T("Meno nesmie začínať pomlčkou."))
    return rsc_wipe._gdbus(rsc_wipe.object_path(partition_name), f"{UDISKS}.Filesystem.SetLabel", gvariant_string(name), "{}", timeout=timeout)


def parse_mount_path(text: str) -> str:
    """Cesta z výstupu Filesystem.Mount: „('/media/user/MENO',)“."""
    match = re.search(r"\('((?:[^'\\]|\\.)*)',?\)", text or "")
    return re.sub(r"\\(.)", r"\1", match.group(1)) if match else ""


def _problem_line(done: subprocess.CompletedProcess) -> str:
    return rsc_wipe._error_text(done)


def _short(text: str) -> str:
    """Text chyby UDisks bez technickej predpony („Error: GDBus.Error:org.freedesktop.UDisks2.Error.X: “)."""
    return re.sub(r"^(Error: )?(GDBus\.Error:)?org\.freedesktop\.UDisks2\.Error\.[A-Za-z]+: ", "", (text or "").strip()).strip()


def _missing_tool_text(kind: str | None, fs: str, text: str, hooks: Hooks) -> str:
    """Text o chýbajúcom balíku, ak chyba UDisks vyzerá ako chýbajúci nástroj a nástroj naozaj nie je; inak prázdny."""
    if kind not in TOOLS:
        return ""
    if not re.search(r"NotSupported|not found|No such file|not installed|Don.t know how|command not found|Error spawning|Failed to execute|utility", text or "", re.I):
        return ""
    tools, package = TOOLS[kind]
    if any(hooks.which(tool) for tool in tools):
        return ""
    return T("Na premenovanie súborového systému %s chýba nástroj. Nainštalujte balík %s a skúste znova.") % (fs_title(fs), package)


def _explain(done: subprocess.CompletedProcess, kind: str | None, fs: str, hooks: Hooks) -> str:
    text = (done.stderr or "") + (done.stdout or "")
    line = _short(_problem_line(done))
    missing = _missing_tool_text(kind, fs, text, hooks)
    if missing:
        return missing
    if re.search(r"NotAuthorized", text or ""):
        return T("Systém nepovolil premenovanie tohto zväzku (chýba oprávnenie).")
    return line or T("Premenovanie sa nepodarilo.")


def _result(name: str, old_mount: str, new_mount: str, note: str = "") -> dict:
    return {"ok": True, "name": name, "oldMount": old_mount, "newMount": new_mount, "note": note}


AMBIGUOUS = re.compile(r"Timeout was reached|NoReply|did not receive a reply|timed out|Disconnected", re.I)


def _timeout_text(problem: BaseException) -> str:
    return T("časový limit") if isinstance(problem, subprocess.TimeoutExpired) else (str(problem) or type(problem).__name__)


def _rename_linux(volume: dict, name: str, hooks: Hooks) -> dict:
    if not hooks.udisks():
        raise LabelError(T("Na premenovanie treba UDisks2 (služba udisks2 a príkaz gdbus). Nainštalujte balík udisks2 a skúste znova."))
    part = os.path.basename(volume["path"])
    kind = kind_of(volume["fs"])
    old_mount = volume["mountPoint"]
    old_name = volume["name"]
    mounted = bool(volume["mountPoints"])
    state = {"unmounted": False}

    def current() -> dict | None:
        """Zväzok znova zistený z výpisu (skutočný stav po nejasnej chybe); None = zmizol alebo výpis zlyhal."""
        try:
            return next((v for v in hooks.list()[0] if v["id"] == volume["id"]), None)
        except Exception:  # noqa: BLE001
            return None

    def verify() -> None:
        """Po odpojení (môže trvať dlho) ešte raz overiť, že je to to isté zariadenie (odtlačok nezávisí od prípojných bodov);
        ak nie, nič sa nepíše a nič sa nepripája – je to iné zariadenie."""
        now = current()
        if now is None:
            # Výpis po odpojení zlyhal alebo nič nevrátil: zariadenie sa nedá overiť, takže sa nepíše, no zväzok sa
            # pripojí znova a povie sa to pravdivo (nie „nič sa nezmenilo“ pri odpojenom zväzku).
            _mount, problem = remount()
            raise LabelError(T("Stav zariadenia sa po odpojení nepodarilo overiť – meno sa nezmenilo.") + " "
                             + (T("Zväzok je znova pripojený.") if not problem
                                else T("Zväzok sa nepodarilo znova pripojiť (%s) – pripojte ho ručne.") % (problem or "?")))
        if now.get("identity") != volume["identity"]:
            state["unmounted"] = False   # iné zariadenie: nič sa nepíše ani nepripája
            raise LabelError(changed_text())

    def unmount() -> None:
        state["unmounted"] = True   # počas príkazu: aj prerušený príkaz mohol zväzok odpojiť, tak sa pri prerušení vráti
        try:
            done = hooks.run(rsc_wipe.gdbus_unmount_argv(part, GDBUS_TIMEOUT), RUN_TIMEOUT)
        except (OSError, subprocess.SubprocessError) as problem:
            state["unmounted"] = False
            done, detail = None, _timeout_text(problem)
        else:
            state["unmounted"] = False
            detail = _short(_problem_line(done)) if done.returncode != 0 else ""
        text = ((done.stderr or "") + (done.stdout or "")) if done is not None else ""
        if done is not None and done.returncode == 0:
            state["unmounted"] = True
            return
        if done is not None and "NotMounted" in text:
            return
        # Chyba alebo časový limit: UDisks mohol odpojenie predsa dokončiť – skutočný stav sa zistí z výpisu.
        now = current()
        if now is None or now.get("identity") != volume["identity"]:
            raise LabelError(changed_text())
        if now["mountPoints"]:
            raise LabelError(T("Zväzok sa nepodarilo odpojiť (%s) – zatvorte súbory a programy, ktoré ho používajú, a skúste znova. Nič sa nezmenilo.")
                             % (detail or "?"))
        state["unmounted"] = True   # odpojený je, aj keď príkaz hlásil chybu

    def remount() -> tuple[str, str]:
        """(nový prípojný bod, text chyby) – po odpojení sa zväzok vždy skúsi pripojiť znova (jediný pokus; príznak sa zruší
        až po ňom, takže prerušený pokus sa v `except BaseException` nižšie zopakuje)."""
        result = remount_once()
        state["unmounted"] = False
        return result

    def remount_once() -> tuple[str, str]:
        try:
            done = hooks.run(rsc_wipe.gdbus_mount_argv(part, GDBUS_TIMEOUT), RUN_TIMEOUT)
        except (OSError, subprocess.SubprocessError) as problem:
            problem_text = _timeout_text(problem)
        else:
            if done.returncode == 0:
                return parse_mount_path(done.stdout), ""
            problem_text = _short(_problem_line(done))
        now = current()   # nejasná chyba: možno sa predsa pripojil
        if now is not None and now.get("path") == volume["path"] and now["mountPoints"]:
            return now["mountPoint"], ""
        return "", problem_text

    def set_label() -> subprocess.CompletedProcess:
        state["ambiguous"] = False
        try:
            return hooks.run(argv, RUN_TIMEOUT)
        except (OSError, subprocess.SubprocessError) as problem:
            state["ambiguous"] = True   # časový limit podprocesu: UDisks mohol premenovať aj tak
            return subprocess.CompletedProcess(argv, 1, "", _timeout_text(problem))

    argv = gdbus_set_label_argv(part, name)   # skôr než sa čokoľvek odpojí
    try:
        if mounted and kind in NEEDS_UNMOUNT:
            unmount()
            if state["unmounted"]:
                verify()
        done = set_label()
        if done.returncode != 0 and mounted and not state["unmounted"] \
                and re.search(r"mounted|busy|NotSupported|DeviceBusy|online", (done.stderr or "") + (done.stdout or ""), re.I):
            unmount()   # tento systém za chodu premenovať nevie: odpojí sa a skúsi sa znova
            if state["unmounted"]:
                verify()
            done = set_label()
        if done.returncode != 0:
            text = (done.stderr or "") + (done.stdout or "")
            after = current()
            if after is not None and after.get("path") == volume["path"] and after["name"] == name:
                done = subprocess.CompletedProcess(argv, 0, "", "")   # nejasná chyba, no meno je už nové: premenovanie prebehlo
            else:
                message = T("Premenovanie sa nepodarilo: %s") % _explain(done, kind, volume["fs"], hooks)
                if state.get("ambiguous") or AMBIGUOUS.search(text):   # nejasný výsledok: povie sa skutočný stav
                    message += " " + (T("Meno zväzku ostalo „%s“.") % after["name"] if after else T("Meno zväzku sa nepodarilo overiť."))
                if state["unmounted"]:
                    _mount, problem = remount()
                    message += " " + (T("Zväzok je znova pripojený.") if not problem
                                      else T("Zväzok sa nepodarilo znova pripojiť (%s) – pripojte ho ručne.") % (problem or "?"))
                raise LabelError(message)
        new_mount = old_mount
        note = ""
        if state["unmounted"]:
            new_mount, problem = remount()
            if problem or not new_mount:
                note = T("Premenované na „%s“, ale zväzok sa znova nepripojil (%s). Pripojte ho ručne.") % (name, problem or "?")
                new_mount = ""
        after = current()   # skutočné meno a prípojný bod po premenovaní (ext4 a btrfs si ponechajú starý prípojný bod)
        if after:
            name = after["name"] or name
            new_mount = after["mountPoint"] or new_mount
        return _result(name, old_mount, new_mount, note)
    except BaseException:
        if state["unmounted"]:   # prerušenie (Ctrl+C…) alebo neočakávaná chyba: zväzok sa nenechá odpojený
            try:
                remount()
            except BaseException:  # noqa: BLE001 – už sa nedá nič viac
                pass
        raise


def _windows_set_label(root: str, name: str) -> int:
    """SetVolumeLabelW(root, name): 0 = hotovo, inak kód chyby Windowsu. Meno ide ako samostatný argument API, nie cez shell."""
    import ctypes
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)   # type: ignore[attr-defined]
    kernel32.SetVolumeLabelW.argtypes = [ctypes.c_wchar_p, ctypes.c_wchar_p]
    kernel32.SetVolumeLabelW.restype = ctypes.c_int
    if kernel32.SetVolumeLabelW(root, name):
        return 0
    return ctypes.get_last_error() or 1


def windows_set_env(volume: dict, name: str) -> dict:
    """Premenné prostredia záložného skriptu: pôvodné hodnoty na overenie a nové meno."""
    return {"RSC_LABEL_ID": volume.get("volumePath", ""), "RSC_LABEL_OLD": volume["name"], "RSC_LABEL_FS": volume["fsTitle"],
            "RSC_LABEL_SIZE": volume.get("volumeSize", ""), "RSC_LABEL_NAME": name}


def _windows_powershell_set(env_extra: dict) -> subprocess.CompletedProcess:
    argv = rsc_wipe.windows_argv(WINDOWS_SET_SCRIPT)
    env = dict(os.environ)
    env.update(env_extra)
    return subprocess.run(argv, capture_output=True, text=True, timeout=60, env=env, **rsc_wipe.NO_WINDOW)


def windows_root(volume: dict) -> str:
    """Koreň zväzku pre SetVolumeLabelW: cesta zväzku (nezávisí od písmena), inak „E:\\“."""
    if volume.get("volumePath"):
        return volume["volumePath"]
    return volume["mountPoint"] if volume["mountPoint"].endswith("\\") else volume["mountPoint"] + "\\"


def _rename_windows(volume: dict, name: str, hooks: Hooks) -> dict:
    denied = False
    detail = ""
    try:
        code = hooks.windows_api(windows_root(volume), name)
    except (OSError, AttributeError, ImportError) as problem:
        code, detail = 1, str(problem)
    if code == 0:
        return _finish_windows(volume, name, hooks)
    denied = code == WIN_ACCESS_DENIED
    # Záloha: ten istý zápis cez PowerShell Set-Volume (pevný skript, meno v premennej prostredia), bez povýšenia.
    if volume.get("volumePath"):
        try:
            done = hooks.windows_powershell(windows_set_env(volume, name))
        except (OSError, subprocess.SubprocessError, rsc_wipe.WipeError) as problem:
            detail = detail or str(problem)
        else:
            if done.returncode == 0:
                return _finish_windows(volume, name, hooks)
            if done.returncode == PS_CHANGED:
                raise LabelError(changed_text())
            denied = denied or done.returncode == PS_DENIED
            if done.returncode not in (PS_DENIED,):
                detail = detail or ((done.stderr or "").strip().splitlines() or [""])[-1][:300]
    if denied:
        raise LabelError(T("Windows nepovolil premenovanie tohto zväzku (chýbajú práva správcu). Spustite Rsync Commander ako správca a skúste znova."))
    raise LabelError(T("Premenovanie sa nepodarilo: %s") % (detail or T("kód chyby Windowsu %d") % code))


def _finish_windows(volume: dict, name: str, hooks: Hooks) -> dict:
    try:   # písmeno ostáva; skutočné meno sa prečíta znova (FAT ho môže zmeniť)
        after = next((v for v in hooks.list()[0] if v["id"] == volume["id"]), None)
    except Exception:  # noqa: BLE001
        after = None
    return _result((after or {}).get("name") or name, volume["mountPoint"], (after or {}).get("mountPoint") or volume["mountPoint"])


def _engine_run(argv: list) -> subprocess.CompletedProcess:
    return subprocess.run(argv, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=120)  # console-ok: not on Windows (macOS engine)


def _rename_mac(volume: dict, name: str, hooks: Hooks) -> dict:
    # Jadro samo znova overí odtlačok; meno ide ako samostatný argument (nikdy nezačína „-“, to sme overili vyššie).
    try:
        done = hooks.engine_run([_engine(), "--label-device", volume["id"], name, volume["identity"]])
    except (OSError, subprocess.SubprocessError) as problem:
        raise LabelError(T("Premenovanie sa nepodarilo.") + " " + str(problem)) from None
    try:
        data = json.loads((done.stdout or "").strip().splitlines()[-1])
    except (ValueError, IndexError):
        data = {}
    if done.returncode == 0 and isinstance(data, dict) and data.get("ok") is True:
        return _result(_text(data.get("name")) or name, volume["mountPoint"], _text(data.get("mountPoint")))
    if isinstance(data, dict) and data.get("error"):
        raise LabelError(_text(data.get("error")))
    raise LabelError(T("Premenovanie sa nepodarilo."))


def valid_id(platform: str, ident: str) -> bool:
    if platform == "mac":
        return bool(re.fullmatch(r"disk[0-9]+(s[0-9]+)?", ident))
    if platform == "windows":
        return bool(re.fullmatch(r"[A-Z]:|[0-9]+:[0-9]+", ident))
    return bool(re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", ident))


def rename(volume: dict, new_name: str, hooks: Hooks | None = None) -> dict:
    """Premenuje zväzok (hodnota z list_volumes()). Vráti {"ok": True, "name", "oldMount", "newMount", "note"}; pri zlyhaní
    LabelError s textom pre používateľa. Tesne pred zápisom sa zväzky zistia znova a odtlačok musí sedieť (na macOS to
    robí jadro). Beží v pracovnom vlákne; nikdy nespúšťa shell."""
    hooks = hooks or Hooks()
    platform = volume.get("platform", "")
    ident = str(volume.get("id", ""))
    if platform not in ("linux", "windows", "mac") or not valid_id(platform, ident) or not volume.get("identity"):
        raise LabelError(changed_text())
    if platform == "mac":
        name, problem = check_name(new_name, volume["fs"], "mac")
        if name is None:
            raise LabelError(problem or changed_text())
        return _rename_mac(volume, name, hooks)
    ok, refused = hooks.list()
    now = next((v for v in ok if v["id"] == ident), None)
    if now is None:
        reason = next((r["reason"] for r in refused if r.get("id") == ident), "")
        raise LabelError(reason or changed_text())
    if now["identity"] != volume["identity"]:
        raise LabelError(changed_text())
    name, problem = check_name(new_name, now["fs"], platform)
    if name is None:
        raise LabelError(problem or changed_text())
    if name == now["name"]:
        return _result(name, now["mountPoint"], now["mountPoint"])
    try:
        if platform == "windows":
            return _rename_windows(now, name, hooks)
        return _rename_linux(now, name, hooks)
    except (OSError, subprocess.SubprocessError) as problem:   # napr. časový limit gdbus alebo PowerShellu
        raise LabelError(T("Premenovanie sa nepodarilo: %s") % (str(problem) or type(problem).__name__)) from None


def done_text(result: dict) -> str:
    text = T("Premenované na „%s“.") % result["name"]
    return text + (" " + result["note"] if result.get("note") else "")


def follow_path(path: str, old_mount: str, new_mount: str) -> str | None:
    """Cesta v paneli po premenovaní: ak bola pod starým prípojným bodom, tá istá podcesta pod novým; inak None."""
    old = old_mount.rstrip("/\\") if old_mount not in ("/", "\\") else old_mount
    if not old or not new_mount:
        return None
    if path == old or path == old_mount:
        return new_mount
    for sep in ("/", "\\"):
        if path.startswith(old + sep):
            return new_mount.rstrip("/\\") + sep + path[len(old) + 1:]
    return None
