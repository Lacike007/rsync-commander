"""Test „Vymazať celý USB kľúč alebo kartu“ (rsc_wipe.py) – bez skutočných zariadení: pevné výpisy lsblk a Get-Disk,
overenie názvu, rovnaké zariadenie, príkazy (gdbus, PowerShell) skladané správne. Nič sa nikam nezapisuje.
Spúšťa scripts/test.sh."""
from __future__ import annotations

import base64
import json
import re
import subprocess
import sys
import ctypes
import os
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_wipe  # noqa: E402


class FakeKernel:
    def GetSystemWindowsDirectoryW(self, buffer, size):  # noqa: N802
        buffer.value = "C:\\RealWin"
        return len("C:\\RealWin")


class FakeWindll:
    kernel32 = FakeKernel()


if not hasattr(ctypes, "windll"):
    ctypes.windll = FakeWindll()   # test beží aj mimo Windowsu

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


GB = 10**9


def disk(name, size, tran="usb", rm=True, hotplug=True, serial="SER" , model="Cruzer", vendor="SanDisk", children=None, typ="disk",
         rota=False, majmin=None):
    return {"name": name, "path": "/dev/" + name, "type": typ, "rm": rm, "hotplug": hotplug, "tran": tran, "size": size,
            "model": model, "vendor": vendor, "serial": serial, "mountpoints": [None], "label": None, "fstype": None,
            "uuid": None, "ptuuid": "PT-" + name, "partuuid": None, "rota": rota, "maj:min": majmin or "8:0",
            "children": children or []}


def part(name, size, mounts=None, label=None, fstype="vfat", typ="part", uuid=None, partuuid=None, majmin=None):
    return {"name": name, "path": "/dev/" + name, "type": typ, "size": size, "mountpoints": mounts or [None],
            "label": label, "fstype": fstype, "uuid": uuid or "UU-" + name, "partuuid": partuuid or "PU-" + name,
            "maj:min": majmin or "8:1"}


LSBLK = json.dumps({"blockdevices": [
    disk("sda", 500 * GB, tran="sata", rm=False, hotplug=False, children=[part("sda1", 500 * GB, ["/"], fstype="ext4")]),
    disk("nvme0n1", 1000 * GB, tran="nvme", rm=False, hotplug=False),
    disk("sdb", 16 * GB, children=[part("sdb1", 16 * GB, ["/media/u/KLUC"], "KLUC")]),
    disk("sdc", 64 * GB, serial=None),
    disk("sdd", 8 * GB, tran="usb", children=[part("sdd1", 7 * GB, ["/"], fstype="ext4"), part("sdd2", GB, ["[SWAP]"], fstype="swap")]),
    disk("sde", 32 * GB, children=[part("sde1", 32 * GB, ["/home"], fstype="ext4")]),
    disk("sdf", 4 * GB, children=[part("sdf1", 4 * GB, ["/boot/efi"])]),
    disk("sdg", 3 * 10**12),
    disk("sdh", 500 * GB, serial="BIG"),
    disk("sdi", 0, serial="EMPTY"),
    disk("loop0", 100 * 10**6, tran=None, rm=False, hotplug=False, typ="loop"),
    disk("zram0", GB, tran=None, rm=False, hotplug=False),
    disk("mmcblk0", 32 * GB, tran=None, rm=False, hotplug=False, children=[part("mmcblk0p1", GB, ["/boot"]), part("mmcblk0p2", 31 * GB, ["/"], fstype="ext4")]),
    disk("mmcblk1", 64 * GB, tran=None, rm=False, hotplug=False, serial="0x1234", children=[part("mmcblk1p1", 64 * GB, [], "KARTA", "exfat")]),
    disk("sdj", 16 * GB, tran="sata", rm=True, hotplug=True),
    disk("sdk", 16 * GB, tran="usb", children=[part("sdk1", 16 * GB, ["/media/u/APP"])]),
    {"name": "sdb1", "path": "/dev/sdb1", "type": "part", "rm": True, "hotplug": True, "tran": "usb", "size": GB, "mountpoints": [None]},
    disk("sdl", 16 * GB, tran="usb", children=[{"name": "luks", "path": "/dev/mapper/luks", "type": "crypt", "size": 15 * GB, "mountpoints": ["/home"], "label": None, "fstype": "ext4"}]),
]})
refused: list = []
found = {d["id"]: d for d in rsc_wipe.parse_lsblk(LSBLK, system_mounts={"/media/u/APP"}, sd_types={"mmcblk0": "MMC", "mmcblk1": "SD"}, refused=refused)}
why = dict(refused)
check(set(found) == {"sdb", "sdc", "sdh", "mmcblk1"}, f"Linux: prijaté len kľúč, karta a veľké zariadenia ({sorted(found)})")
check("sdb" in found and found["sdb"]["bus"] == "USB" and found["sdb"]["partitions"][0]["label"] == "KLUC"
      and found["sdb"]["partitions"][0]["mountpoint"] == "/media/u/KLUC", "Linux: kľúč s oddielom, menom a prípojným bodom")
check(found["mmcblk1"]["bus"] == "SD/MMC", "Linux: SD karta v čítačke (mmcblk, typ SD) je prijatá")
check("/dev/mmcblk0" in why, "Linux: eMMC so systémom odmietnutá")
check("/dev/sda" in why and "/dev/nvme0n1" in why, "Linux: interný SATA a NVMe odmietnuté")
check("/dev/sdd" in why and "/dev/sde" in why and "/dev/sdf" in why and "/dev/sdl" in why,
      "Linux: USB disk s koreňom, odkladacím priestorom, /home, /boot/efi (aj cez šifrovanú vrstvu) odmietnutý")
check("/dev/sdk" in why, "Linux: disk s touto aplikáciou (dodaný prípojný bod) odmietnutý")
check("/dev/sdb1" not in found and all(d["path"] != "/dev/sdb1" for d in found.values()) and why.get("/dev/sdb1"), "Linux: oddiel (nie disk) odmietnutý")
check("/dev/loop0" in why and "/dev/zram0" in why, "Linux: loop a virtuálne zariadenia odmietnuté")
check("/dev/sdg" in why and "2 TB" in why["/dev/sdg"], "Linux: nad 2 TB odmietnuté")
check("/dev/sdi" in why, "Linux: prázdna čítačka (veľkosť 0) odmietnutá")
check("/dev/sdj" in why, "Linux: SATA zariadenie s príznakom RM aj keď hotplug odmietnuté")
check(found["sdh"]["big"] and any("500.0 GB" in w for w in found["sdh"]["warnings"]) and not found["sdb"]["big"], "Linux: nad 128 GB výrazné upozornenie")
check(rsc_wipe.BIG_SIZE == 128 * GB, "Linux: prah upozornenia je 128 GB")
check(rsc_wipe.parse_lsblk(json.dumps({"blockdevices": [disk("sdq", 130 * GB)]}))[0]["big"]
      and not rsc_wipe.parse_lsblk(json.dumps({"blockdevices": [disk("sdq", 127 * GB)]}))[0]["big"], "Linux: 130 GB upozornenie, 127 GB nie")
check(found["sdc"]["serial"] == "" and any("sériové" in w for w in found["sdc"]["warnings"]) and not found["sdb"]["warnings"],
      "Linux: chýbajúce sériové číslo = upozornenie, nepád")
# staršie lsblk: RM/HOTPLUG ako reťazce, jeden prípojný bod
OLD = json.dumps({"blockdevices": [{"name": "sdb", "path": "/dev/sdb", "type": "disk", "rm": "1", "hotplug": "1", "tran": "usb",
                                    "size": "16008609792", "model": "Cruzer", "vendor": "SanDisk ", "serial": "X1", "mountpoint": None,
                                    "children": [{"name": "sdb1", "path": "/dev/sdb1", "type": "part", "size": "16000000000", "mountpoint": "/media/u/K"}]}]})
old = rsc_wipe.parse_lsblk(OLD)
check(len(old) == 1 and old[0]["size"] == 16008609792 and old[0]["vendor"] == "SanDisk" and old[0]["partitions"][0]["mountpoint"] == "/media/u/K",
      "Linux: staršie lsblk (reťazce, MOUNTPOINT)")
check(rsc_wipe.parse_lsblk("nie je json") == [] and rsc_wipe.parse_lsblk("{}") == [] and rsc_wipe.parse_lsblk('{"blockdevices": [1, null]}') == [],
      "Linux: nezmyselný vstup nespadne")

# Linux: zbernica, sysfs, točivé disky
def lsblk_of(*disks):
    return json.dumps({"blockdevices": list(disks)})


def parsed(*disks, **kw):
    why_: list = []
    got = {d["id"]: d for d in rsc_wipe.parse_lsblk(lsblk_of(*disks), refused=why_, **kw)}
    return got, dict(why_)


got, why2 = parsed(disk("sdr", 16 * GB, tran=None), disk("sds", 16 * GB, tran="sata"), disk("sdt", 16 * GB, tran="usb"),
                   disk("mmcblk2", 16 * GB, tran=None), disk("mmcblk3", 16 * GB, tran=None, rm=False, hotplug=False),
                   sd_types={"mmcblk3": "SD"})
check(set(got) == {"sdt", "mmcblk3"} and "/dev/sdr" in why2 and "/dev/mmcblk2" in why2,
      f"Linux: len tran=usb alebo mmcblk typu SD; ostatné (aj rm+hotplug bez tran, mmcblk bez typu) nie ({sorted(got)})")
got, why2 = parsed(disk("sdu", 16 * GB, tran="mmc"), disk("sdv", 16 * GB, tran="sd"), disk("sdw", 16 * GB, tran="", rm=True, hotplug=True))
check(not got, "Linux: tran mmc/sd/prázdny bez mmcblk sa neponúka (žiadne všeobecné záložné pravidlo)")
paths = {"sdx": "/sys/devices/pci0000:00/0000:00:14.0/usb2/2-1/2-1:1.0/host6/target6:0:0/6:0:0:0/block/sdx",
         "sdy": "/sys/devices/pci0000:00/0000:00:1f.2/ata1/host0/target0:0:0/0:0:0:0/block/sdy"}
got, why2 = parsed(disk("sdx", 16 * GB), disk("sdy", 16 * GB), disk("sdz", 16 * GB), sysfs_paths=paths)
check(set(got) == {"sdx"} and "USB" in why2["/dev/sdy"] and "/dev/sdz" in why2,
      "Linux: USB musí byť v /sys naozaj za portom USB (sdy cez ata a sdz bez cesty odmietnuté)")
got, _ = parsed(disk("sdy", 16 * GB), sysfs_paths=None)
check("sdy" in got, "Linux: nečitateľné /sys kontrolu USB len preskočí")
got, why2 = parsed(disk("sdaa", 16 * GB, rota=True), disk("sdab", 1000 * GB, rota=True), disk("sdac", 16 * GB, rota=True),
                   disk("sdad", 1000 * GB, rota="1"))
check("/dev/sdab" in why2 and "spinning" in why2["/dev/sdab"] and "/dev/sdad" in why2 and "sdaa" in got and "sdac" in got,
      "Linux: točivý disk (ROTA=1) od 128 GB odmietnutý, malý kľúč s ROTA=1 (bežné) prejde")

# živé systémy a ďalšie používanie
def refused_by(context=None, children=None, **kw):
    got_, why_ = parsed(disk("sdl1", 16 * GB, children=children or [part("sdl1p1", 16 * GB, ["/media/u/K"], "K")], majmin="8:16"),
                        context=context, **kw)
    return got_, why_.get("/dev/sdl1", "")


for live in ("/run/live/medium", "/cdrom", "/run/archiso/bootmnt", "/lib/live/mount/medium", "/run/initramfs/live", "/rofs",
             "/run/live/medium/", "/cdrom/casper"):
    got_, reason = refused_by(children=[part("sdl1p1", 16 * GB, [live])])
    check("sdl1" not in got_ and "live" in reason, f"Linux: médium živého systému {live} odmietnuté")
got_, reason = refused_by(children=[part("sdl1p1", 16 * GB, ["/media/u/cdrom-photos"])])
check("sdl1" in got_, "Linux: podobný názov (cdrom-photos) nie je živé médium")
MOUNTINFO = ("36 35 8:17 / /run/live/medium rw,relatime shared:1 - iso9660 /dev/sdl1p1 ro\n"
             "37 35 8:17 / /media/u/with\\040space rw - vfat /dev/sdl1p1 rw\n"
             "bad line\n")
mi = rsc_wipe.parse_mountinfo(MOUNTINFO)
check(mi == [("8:17", "/run/live/medium"), ("8:17", "/media/u/with space")], f"mountinfo: major:minor a prípojný bod ({mi})")
got_, reason = refused_by(context={"mountinfo": mi}, children=[part("sdl1p1", 16 * GB, [None], majmin="8:17")])
check("sdl1" not in got_ and "live" in reason, "Linux: lsblk bez prípojného bodu, ale mountinfo ukáže /run/live/medium → odmietnuté")
got_, reason = refused_by(context={"mountinfo": [("9:9", "/run/live/medium")]})
check("sdl1" in got_, "Linux: mountinfo iného zariadenia nevadí")
check(rsc_wipe.parse_swaps("Filename\t\tType\tSize\tUsed\tPriority\n/dev/sdl1p2 partition 100 0 -2\n/media/u/K/swapfile file 5 0 -3\n")
      == ["/dev/sdl1p2", "/media/u/K/swapfile"], "swaps: zariadenia a súbory")
got_, reason = refused_by(context={"swaps": ["/dev/sdl1p1"]})
check("sdl1" not in got_ and "swap" in reason, "Linux: oddiel použitý ako swap (z /proc/swaps) odmietnutý")
got_, reason = refused_by(context={"swaps": ["/media/u/K/swapfile"]})
check("sdl1" not in got_ and "swap" in reason, "Linux: swap súbor na zariadení odmietnutý")
LOSETUP = json.dumps({"loopdevices": [{"name": "/dev/loop0", "back-file": "/media/u/K/image.img"}, {"name": "/dev/loop1", "back-file": "/x/y.iso (deleted)"}]})
check(rsc_wipe.parse_losetup(LOSETUP) == ["/media/u/K/image.img", "/x/y.iso"] and rsc_wipe.parse_losetup("zle") == [], "losetup: súbory pod loop zariadeniami")
got_, reason = refused_by(context={"loops": rsc_wipe.parse_losetup(LOSETUP)})
check("sdl1" not in got_ and "loop" in reason, "Linux: zariadenie, na ktorom leží súbor pod loop zariadením, odmietnuté")
got_, reason = refused_by(context={"loops": ["/dev/sdl1p1"]})
check("sdl1" not in got_ and "loop" in reason, "Linux: oddiel pod loop zariadením odmietnutý")
CMDLINE = ("BOOT_IMAGE=/vmlinuz root=live:LABEL=Fedora-Live live-media=/dev/disk/by-id/usb-X-part1 resume=UUID=ABCD-1234 "
           "archisodevice=/dev/sdl1p1 archisolabel=ARCH_2026 root=PARTUUID=1111-22 quiet splash")
refs = rsc_wipe.parse_cmdline_refs(CMDLINE, resolve=lambda path: "/dev/sdl1p9")
check(("label", "Fedora-Live") in refs and ("path", "/dev/sdl1p9") in refs and ("uuid", "ABCD-1234") in refs
      and ("path", "/dev/sdl1p1") in refs and ("label", "ARCH_2026") in refs and ("partuuid", "1111-22") in refs, f"cmdline: odkazy ({refs})")
check(rsc_wipe.parse_cmdline_refs("root=nfs:1.2.3.4:/x quiet init=/sbin/init") == [], "cmdline: sieťový koreň nie je zariadenie")
for ref, kid in ((("path", "/dev/sdl1p1"), None), (("uuid", "uu-sdl1p1"), None), (("partuuid", "PU-SDL1P1"), None), (("label", "K"), None)):
    got_, reason = refused_by(context={"refs": [ref]})
    check("sdl1" not in got_ and "command line" in reason, f"Linux: zariadenie z /proc/cmdline ({ref[0]}) odmietnuté")
got_, reason = refused_by(context={"refs": [("label", "INY")]})
check("sdl1" in got_, "Linux: cudzí odkaz z cmdline nevadí")

# identita: oddiely a podpisy
base = rsc_wipe.parse_lsblk(lsblk_of(disk("sdq1", 16 * GB, children=[part("sdq1p1", 16 * GB, [], "KLUC", uuid="AAAA")])))[0]
check(rsc_wipe.same_device(base, dict(base)), "identita: rovnaký kľúč s oddielmi")
for what, changed in (("label", [dict(base["partitions"][0], label="INA")]), ("UUID", [dict(base["partitions"][0], uuid="BBBB")]),
                      ("PARTUUID", [dict(base["partitions"][0], partuuid="X")]), ("fstype", [dict(base["partitions"][0], fstype="ntfs")]),
                      ("veľkosť oddielu", [dict(base["partitions"][0], size=1)]), ("počet oddielov", [])):
    check(not rsc_wipe.same_device(base, dict(base, partitions=changed)), f"identita: iný {what} oddielu = iný kľúč")
check(not rsc_wipe.same_device(base, dict(base, ptuuid="INE")), "identita: iný PTUUID disku = iný kľúč")
check(rsc_wipe.same_device(base, dict(base, partitions=[], ptuuid="NOVE"), partitions=False)
      and not rsc_wipe.same_device(base, dict(base, size=1), partitions=False), "identita: základ bez oddielov ignoruje oddiely a PTUUID, nie veľkosť")
check(rsc_wipe.identity_note(base) == "" and "sériové" in rsc_wipe.identity_note(dict(base, serial="  ")), "identita: riadok o chýbajúcom sériovom čísle")
check(all(x in rsc_wipe.detail_line(base) for x in ("/dev/sdq1", "SER", "16.0 GB", "Cruzer", "oddiely: 1")), f"detail_line: {rsc_wipe.detail_line(base)}")

# Windows
def wdisk(number, bus, size, boot=False, system=False, serial="WX12", partitions=None, ro=False, ok=True, media="Unspecified", removable="Removable Media"):
    return {"Number": number, "FriendlyName": "Kingston DataTraveler", "Model": "DataTraveler 3.0", "Manufacturer": "Kingston",
            "SerialNumber": serial, "Size": size, "BusType": bus, "IsBoot": boot, "IsSystem": system, "IsReadOnly": ro,
            "PartitionStyle": "MBR", "Guid": "", "Signature": "1234567", "UniqueId": "USBSTOR\\" + str(number), "MediaType": media,
            "DiskMediaType": removable, "PartitionsOk": ok, "Partitions": partitions}


WIN = json.dumps([
    wdisk(0, "NVMe", 512 * GB, True, True, partitions=[{"PartitionNumber": 1, "DriveLetter": "C", "Size": 500 * GB, "Label": "", "FileSystem": "NTFS"}]),
    wdisk(1, 7, 16 * GB, partitions={"PartitionNumber": 1, "DriveLetter": "E", "Size": 16 * GB, "Label": "KLUC", "FileSystem": "exFAT"}),
    wdisk(2, "SD", 64 * GB, serial="  ", partitions=[]),
    wdisk(3, "USB", 1000 * GB, serial="HDD", partitions=[{"PartitionNumber": 1, "DriveLetter": "F", "Size": 1000 * GB, "Label": "Zaloha", "FileSystem": "NTFS"}]),
    wdisk(4, "USB", 8 * GB, boot=True),
    wdisk(5, "SATA", 8 * GB),
    wdisk(6, 15, 8 * GB),
    wdisk(7, "USB", 3 * 10**12),
    wdisk(8, 12, 32 * GB, serial="SDX", partitions=[{"PartitionNumber": 1, "DriveLetter": "G", "Size": 1, "Label": "", "FileSystem": "FAT32"}]),
    wdisk(9, "USB", 8 * GB, ro=True),
    wdisk(10, "MMC", 4 * GB),
])
wrefused: list = []
wfound = {d["id"]: d for d in rsc_wipe.parse_windows(WIN, own_letters={"G:"}, refused=wrefused)}
check(set(wfound) == {"1", "2", "3", "10"}, f"Windows: prijaté USB, SD, MMC ({sorted(wfound)})")
check(wfound["1"]["number"] == 1 and wfound["1"]["partitions"][0]["label"] == "KLUC" and wfound["1"]["partitions"][0]["mountpoint"] == "E:\\",
      "Windows: kľúč s oddielom (jediný oddiel ako objekt) a písmenom")
check(not any(d["id"] in ("0", "4") for d in wfound.values()), "Windows: systémový/zavádzací disk odmietnutý")
check(all(d["id"] not in ("5", "6", "7", "8", "9") for d in wfound.values()), "Windows: SATA, virtuálny, nad 2 TB, disk s aplikáciou, len na čítanie odmietnuté")
check(wfound["3"]["big"] and wfound["2"]["serial"] == "" and any("sériové" in w for w in wfound["2"]["warnings"]), "Windows: veľký disk = upozornenie, chýbajúce sériové číslo")
check(rsc_wipe.parse_windows("") == [] and rsc_wipe.parse_windows("{}") == [] and len(rsc_wipe.parse_windows(json.dumps(wdisk(1, 7, GB)))) == 1,
      "Windows: prázdny vstup, jediný objekt")

def wparsed(*nodes, **kw):
    why_: list = []
    got_ = {d["id"]: d for d in rsc_wipe.parse_windows(json.dumps(list(nodes)), refused=why_, **kw)}
    return got_, dict(why_)


w_ok, _ = wparsed(wdisk(20, "USB", 8 * GB))
check("20" in w_ok, "Windows: úplný výpis prejde")
for what, node in (("IsBoot chýba", {k: v for k, v in wdisk(21, "USB", 8 * GB).items() if k != "IsBoot"}),
                   ("IsSystem chýba", {k: v for k, v in wdisk(21, "USB", 8 * GB).items() if k != "IsSystem"}),
                   ("IsReadOnly chýba", {k: v for k, v in wdisk(21, "USB", 8 * GB).items() if k != "IsReadOnly"}),
                   ("IsBoot nie je bool", dict(wdisk(21, "USB", 8 * GB), IsBoot="False")),
                   ("IsSystem je číslo", dict(wdisk(21, "USB", 8 * GB), IsSystem=0)),
                   ("IsReadOnly null", dict(wdisk(21, "USB", 8 * GB), IsReadOnly=None)),
                   ("oddiely sa nepodarilo vypísať", wdisk(21, "USB", 8 * GB, ok=False)),
                   ("PartitionsOk chýba", {k: v for k, v in wdisk(21, "USB", 8 * GB).items() if k != "PartitionsOk"}),
                   ("PartitionsOk nie je bool", dict(wdisk(21, "USB", 8 * GB), PartitionsOk="True")),
                   ("MediaType HDD", wdisk(21, "USB", 8 * GB, media="HDD")), ("MediaType 3", wdisk(21, "USB", 8 * GB, media="3"))):
    got_, why_ = wparsed(node)
    check("21" not in got_ and why_, f"Windows: {what} = odmietnuté")
w_ok, _ = wparsed(wdisk(22, "USB", 8 * GB, media="SSD"), wdisk(23, "USB", 8 * GB, media="Unspecified"))
check(set(w_ok) == {"22", "23"}, "Windows: SSD a neurčený typ média prejdú")
check(all(WL in rsc_wipe.WINDOWS_LIST_SCRIPT for WL in ("PartitionsOk", "MediaType", "Guid=[string]$d.Guid", "Signature", "UniqueId", "-ErrorAction Stop")),
      "Windows: výpis pýta GUID, Signature, UniqueId, MediaType a chybu výpisu oddielov")
check(rsc_wipe.norm_id("  AB\x00 C\t  D \x7f") == "AB C D" and rsc_wipe.norm_id(None) == "" and rsc_wipe.norm_id("A\x00") == "A",
      "norm_id: bez riadiacich znakov, medzery zhustené")
padded = rsc_wipe.parse_windows(json.dumps([wdisk(24, "USB", 8 * GB, serial="WX 12\x00\x00  ")]))[0]
check(padded["serial"] == "WX 12" and rsc_wipe.same_device(padded, dict(padded, serial="wx  12")), "Windows: sériové číslo s NUL a medzerami sa normalizuje rovnako na oboch stranách")
wsig = rsc_wipe.parse_windows(json.dumps([wdisk(25, "USB", 8 * GB, partitions=[{"PartitionNumber": 1, "DriveLetter": "H", "Size": 5, "Label": "A", "FileSystem": "NTFS", "Guid": "{G}"}])]))[0]
check(wsig["signature"] == "1234567" and wsig["unique_id"] == "USBSTOR\\25" and wsig["friendly"] == "Kingston DataTraveler"
      and wsig["partitions"][0]["number"] == 1 and wsig["partitions"][0]["guid"] == "{G}", "Windows: odtlačok disku (Signature, UniqueId, názov, GUID oddielu)")
check(not rsc_wipe.same_device(wsig, dict(wsig, signature="999")) and not rsc_wipe.same_device(wsig, dict(wsig, unique_id="X"))
      and not rsc_wipe.same_device(wsig, dict(wsig, guid="{N}")) and not rsc_wipe.same_device(wsig, dict(wsig, partitions=[])),
      "Windows: iná Signature, UniqueId, GUID alebo oddiely = iný kľúč")

# find_device
check(rsc_wipe.find_device(list(found.values()), "/dev/sdb")["id"] == "sdb" and rsc_wipe.find_device(list(found.values()), "SDB")["id"] == "sdb"
      and rsc_wipe.find_device(list(found.values()), "sda") is None, "výber zariadenia podľa id a cesty")
check(rsc_wipe.find_device(list(wfound.values()), "disk1")["id"] == "1" and rsc_wipe.find_device(list(wfound.values()), "0") is None,
      "výber zariadenia vo Windowse (disk1, 1)")

# same_device
a = found["sdb"]
b = dict(a)
check(rsc_wipe.same_device(a, dict(b)), "same_device: rovnaké zariadenie")
check(not rsc_wipe.same_device(a, dict(b, serial="INY")), "same_device: iné sériové číslo = vymenený kľúč")
check(not rsc_wipe.same_device(a, dict(b, size=a["size"] + 1)) and not rsc_wipe.same_device(a, dict(b, model="Iny"))
      and not rsc_wipe.same_device(a, dict(b, id="sdc", path="/dev/sdc")), "same_device: iná veľkosť, model, názov")
check(not rsc_wipe.same_device(a, None) and not rsc_wipe.same_device(None, a), "same_device: zmiznuté zariadenie")
check(not rsc_wipe.same_device(found["sdc"], dict(found["sdc"], serial="NOVE")), "same_device: kľúč bez sériového čísla vs. s číslom")

# Názov oddielu (pravidlá pre macOS a limit Windowsu sa skúšajú nižšie zvlášť)
saved_platform = (rsc_wipe.ON_MAC, rsc_wipe.ON_WINDOWS)
rsc_wipe.ON_MAC = rsc_wipe.ON_WINDOWS = False
ok_label = rsc_wipe.validate_label
check(ok_label("exfat", " Foto ") == "Foto" and ok_label("fat32", "foto") == "FOTO" and ok_label("exfat", "") == "", "názov: orezanie, FAT32 veľkými, prázdny môže byť")
check(ok_label("exfat", "a" * 11) and ok_label("fat32", "A" * 11), "názov: hranice dĺžky")
for fs, text, what in (("exfat", "a" * 12, "12 znakov exFAT (mkfs.exfat, diskutil aj Format-Volume viac neberú)"), ("fat32", "A" * 12, "12 znakov FAT32"), ("exfat", 'a"b', "úvodzovka"),
                       ("exfat", "a/b", "lomka"), ("exfat", "a\\b", "opačná lomka"), ("exfat", "a:b", "dvojbodka"),
                       ("exfat", "a.b", "bodka"), ("exfat", "a'b", "apostrof"), ("exfat", "a\nb", "nový riadok"),
                       ("exfat", "a;b", "bodkočiarka"), ("fat32", "ČAS", "FAT32 nie ASCII"), ("ntfs", "a", "neznámy systém súborov"),
                       ("exfat", "a[b]", "hranaté zátvorky"), ("exfat", "a=b", "rovná sa"), ("exfat", "a\x00b", "nulový znak")):
    try:
        ok_label(fs, text)
        check(False, f"názov odmietnutý: {what}")
    except rsc_wipe.WipeError:
        check(True, f"názov odmietnutý: {what}")
check(ok_label("exfat", "Fotky ľščť") == "Fotky ľščť", "názov: exFAT môže mať diakritiku")

# Windows: Format-Volume pri exFAT s viac než 11 znakmi ticho vytvorí PRÁZDNY názov
rsc_wipe.ON_WINDOWS = True
check(ok_label("exfat", "a" * 11) == "a" * 11 and ok_label("fat32", "A" * 11) == "A" * 11, "názov (Windows): 11 znakov prejde")
for count in (12, 15):
    try:
        ok_label("exfat", "a" * count)
        check(False, f"názov (Windows): exFAT {count} znakov sa odmietne")
    except rsc_wipe.WipeError:
        check(True, f"názov (Windows): exFAT {count} znakov sa odmietne")
rsc_wipe.ON_WINDOWS = False
check(ok_label("exfat", "a" * 11) == "a" * 11, "názov (Linux): exFAT 11 znakov prejde")

# macOS: rovnaké pravidlo ako DeviceWipe.label (Swift) – neprázdne, bez diakritiky a bodiek, nezačína „-“
rsc_wipe.ON_MAC = True
check(ok_label("exfat", " Foto_1-a ") == "Foto_1-a" and ok_label("fat32", "foto 1") == "FOTO 1", "názov (macOS): povolené znaky prejdú")
for text, what in (("", "prázdny"), ("-Foto", "začína pomlčkou"), ("Fotky ľščť", "diakritika"), ("a.b", "bodka"), ("a'b", "apostrof"), ("a$b", "dolár")):
    try:
        ok_label("exfat", text)
        check(False, f"názov (macOS) odmietnutý: {what}")
    except rsc_wipe.WipeError:
        check(True, f"názov (macOS) odmietnutý: {what}")
rsc_wipe.ON_MAC = rsc_wipe.ON_WINDOWS = False   # zvyšok testu skúša Linux a Windows (macOS ho nepoužíva)

# SD / MMC musí byť vymeniteľné médium (eMMC hlási typ MMC, ale je pevná)
sdr: list = []
sd_found = {d["id"] for d in rsc_wipe.parse_windows(json.dumps([wdisk(50, "SD", 8 * GB), wdisk(51, "MMC", 8 * GB, removable="Fixed hard disk media"),
                                                                wdisk(52, "MMC", 8 * GB, removable=""), wdisk(53, "USB", 8 * GB, removable="")]), refused=sdr)}
check(sd_found == {"50", "53"} and len(sdr) == 2, f"Windows: MMC/SD len ako vymeniteľné médium ({sorted(sd_found)})")
check("Win32_DiskDrive" in rsc_wipe.WINDOWS_LIST_SCRIPT and "removable media" in rsc_wipe.WINDOWS_WIPE_BODY, "Windows: výpis aj povýšený skript pýtajú MediaType Win32_DiskDrive")

# Povýšený skript: bezpečná cesta modulov, diskpart s plnou cestou a overenie vybraného disku pred clean all
body = rsc_wipe.WINDOWS_WIPE_BODY
check(body.index("$env:PSModulePath") < body.index("Get-Disk") and body.index("$env:PSModulePath") < 200 and "System32\\WindowsPowerShell\\v1.0\\Modules" in body, "Windows: PSModulePath sa nastaví hneď na začiatku")
check("| diskpart" not in body and body.count('"$WinDir\\System32\\diskpart.exe"') == 1 and "$env:SystemRoot" not in body and body.count("& $diskpart") == 1 and "$psi.FileName = $diskpart" in body, "Windows: diskpart sa volá plnou cestou")
check("(?im)^[^\\r\\n]*[:\\uFF1A]\\s*\\{?" in body and "Disk ID" not in body, "Windows: ID disku z diskpartu sa hľadá na konci riadku s dvojbodkou")
check(body.index("detail disk") < body.index("clean all") and "exit 19" in body, "Windows: pred clean all sa overí disk vybraný v diskparte (kód 19)")
check("Nič sa nezmazalo" in rsc_wipe.windows_exit_text(19) and "čiastočne" in rsc_wipe.windows_exit_text(12) and "naformátujte" in rsc_wipe.windows_exit_text(12).lower(),
      "Windows: texty kódov 12 a 19")
check("nevyťahujte" in rsc_wipe.windows_exit_text(rsc_wipe.STATE_UNKNOWN), "Windows: neznámy stav behu = zariadenie nevyťahovať")

# Linux: ak sa nedá prečítať /proc, nič sa nenaponúka
LSB = json.dumps({"blockdevices": [{"name": "sdk", "path": "/dev/sdk", "type": "disk", "rm": True, "hotplug": True, "tran": "usb",
                                    "size": 16 * GB, "model": "Cruzer", "serial": "S1", "rota": False, "children": []}]})
check(len(rsc_wipe.parse_lsblk(LSB, context={"unreadable": []})) == 1, "Linux: čitateľné /proc = zariadenie sa ponúkne")
unread_why: list = []
check(rsc_wipe.parse_lsblk(LSB, refused=unread_why, context={"unreadable": ["/proc/self/mountinfo"]}) == [] and "mountinfo" in unread_why[0][1],
      f"Linux: nečitateľné mountinfo = nič sa nenaponúka ({unread_why})")
for name in ("/proc/swaps", "/proc/cmdline"):
    check(rsc_wipe.parse_lsblk(LSB, context={"unreadable": [name]}) == [], f"Linux: nečitateľné {name} = nič sa nenaponúka")
real_read = Path.read_text


def unreadable_read(self, *a, **kw):
    if str(self) in ("/proc/swaps", "/proc/cmdline", "/proc/self/mountinfo"):
        raise OSError("denied")
    return real_read(self, *a, **kw)


Path.read_text = unreadable_read
try:
    ctx = rsc_wipe._system_context()
finally:
    Path.read_text = real_read
check(sorted(ctx["unreadable"]) == ["/proc/cmdline", "/proc/self/mountinfo", "/proc/swaps"], f"Linux: _system_context hlási nečitateľné súbory ({ctx['unreadable']})")

# rscc wipe-device --yes: rovnaká veľkosť a model bez sériového čísla = odmietnuť (kód 3)
import io  # noqa: E402
import rscc  # noqa: E402
twins = [dict(id=f"sd{x}", path=f"/dev/sd{x}", platform="linux", vendor="SanDisk", model="Cruzer", serial="", size=16 * GB, bus="USB",
              partitions=[], warnings=[]) for x in "bc"]
class FakeWipe:
    WipeError = rsc_wipe.WipeError
    validate_label = staticmethod(rsc_wipe.validate_label)
    norm_id = staticmethod(rsc_wipe.norm_id)
    find_device = staticmethod(rsc_wipe.find_device)
    describe = staticmethod(rsc_wipe.describe)
    detail_line = staticmethod(rsc_wipe.detail_line)
    identity_note = staticmethod(rsc_wipe.identity_note)
    warning_text = staticmethod(rsc_wipe.warning_text)
    can_cancel = staticmethod(lambda: False)
    wiped = False
    def __init__(self, devices):
        self.devices = devices
    def list_devices(self):
        return self.devices
    def wipe(self, *a, **kw):
        FakeWipe.wiped = True
        return "ok"
saved_wiper, saved_stderr, saved_stdout = rscc.wiper, sys.stderr, sys.stdout
try:
    rscc.wiper = lambda: FakeWipe(twins)
    sys.stdout = io.StringIO()
    sys.stderr = io.StringIO()
    code_twins = rscc.cmd_wipe_device(["sdb", "--yes", "--expect-size", str(16 * GB), "--expect-model", "Cruzer"])
    twins_err = sys.stderr.getvalue()
    twins_wiped = FakeWipe.wiped
    rscc.wiper = lambda: FakeWipe(twins[:1])
    sys.stderr = io.StringIO()
    code_one = rscc.cmd_wipe_device(["sdb", "--yes", "--expect-size", str(16 * GB), "--expect-model", "Cruzer"])
    sys.stderr = io.StringIO()
    code_digit = None
    try:
        rscc.cmd_wipe_device(["sdb", "--yes", "--expect-size", "\u0663"])
        code_digit = 0
    except rscc.UsageError:
        code_digit = "usage"
finally:
    rscc.wiper, sys.stderr, sys.stdout = saved_wiper, saved_stderr, saved_stdout
check(code_twins == rscc.EXIT_USAGE and not twins_wiped, f"rscc: dva rovnaké zariadenia bez sériového čísla s --yes = odmietnuté (kód {code_twins}, {twins_err.strip()[:60]})")
check(code_one == rscc.EXIT_OK and FakeWipe.wiped, f"rscc: jediné zariadenie s rovnakou veľkosťou a modelom sa vymaže (kód {code_one})")
check(code_digit == "usage", "rscc: --expect-size prijíma len ASCII číslice (arabská číslica sa odmietne)")

# gdbus príkazy
check(rsc_wipe.gdbus_format_argv("sdb") == ["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path",
      "/org/freedesktop/UDisks2/block_devices/sdb", "--method", "org.freedesktop.UDisks2.Block.Format", "--timeout", "604800",
      "dos", "{'erase': <'zero'>}"], "gdbus: Block.Format('dos', erase zero)")
create = rsc_wipe.gdbus_create_argv("sdb", "exfat", "Foto")
check(create[create.index("uint64 0") + 1:] == ["0x07", "", "{}", "exfat", "{'label': <'Foto'>}"], f"gdbus: exFAT typ 0x07, označenie ({create[-5:]})")
create = rsc_wipe.gdbus_create_argv("mmcblk1", "fat32", "foto")
check(create[create.index("uint64 0") + 1:] == ["0x0c", "", "{}", "vfat", "{'label': <'FOTO'>}"] and create[7] == "--method"
      and create[6].endswith("/block_devices/mmcblk1"), "gdbus: FAT32 typ 0x0c, vfat, označenie veľkými")
check(rsc_wipe.gdbus_create_argv("sdb", "exfat", "")[-1] == "{}", "gdbus: bez označenia prázdne voľby")
for bad in ("sdb; rm -rf /", "../x", "sd b", "", "sdb'"):
    try:
        rsc_wipe.gdbus_format_argv(bad)
        check(False, f"gdbus: zlý názov zariadenia odmietnutý ({bad!r})")
    except rsc_wipe.WipeError:
        check(True, f"gdbus: zlý názov zariadenia odmietnutý ({bad!r})")
try:
    rsc_wipe.gdbus_create_argv("sdb", "exfat", "a'}; x <'")
    check(False, "gdbus: zlé označenie odmietnuté")
except rsc_wipe.WipeError:
    check(True, "gdbus: zlé označenie odmietnuté")
check(rsc_wipe.gdbus_unmount_argv("sdb1")[-1] == "{}" and rsc_wipe.gdbus_unmount_argv("sdb1")[6].endswith("block_devices/sdb1"), "gdbus: odpojenie oddielu")
check(all(isinstance(x, str) for x in rsc_wipe.gdbus_format_argv("sdb")), "gdbus: len zoznam argumentov (žiadny shell)")

# priebeh úlohy
JOBS = "node /org/freedesktop/UDisks2/jobs/7 {\n  interface x\n}\nnode /org/freedesktop/UDisks2/jobs/8 {\n}\n"
check(rsc_wipe.parse_job_nodes(JOBS) == ["/org/freedesktop/UDisks2/jobs/7", "/org/freedesktop/UDisks2/jobs/8"], "úlohy: zoznam uzlov")
props = rsc_wipe.parse_job_props("({'Operation': <'format-erase'>, 'Progress': <0.42>, 'ProgressValid': <true>, "
                                 "'Objects': <[objectpath '/org/freedesktop/UDisks2/block_devices/sdb']>},)")
check(props["progress"] == 0.42 and props["objects"] == ["/org/freedesktop/UDisks2/block_devices/sdb"] and props["operation"] == "format-erase",
      "úlohy: priebeh a objekty z GetAll")
check(rsc_wipe.parse_job_props("({'Progress': <0.9>, 'ProgressValid': <false>},)")["progress"] is None, "úlohy: neplatný priebeh = neznámy")

# Windows skript
dev = wfound["1"]
script = rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C", "D:"})
header = script.split("$ErrorActionPreference")[0]
real_win_hdr = not isinstance(ctypes.windll, FakeWindll)
check(re.fullmatch(r"\$Number = 1\n\$Size = 16000000000\n\$SerialHex = '[0-9a-f]*'\n\$ModelHex = '[0-9a-f]*'\n\$FriendlyHex = '[0-9a-f]*'\n"
                   r"\$GuidHex = '[0-9a-f]*'\n\$SignatureHex = '[0-9a-f]*'\n\$UniqueIdHex = '[0-9a-f]*'\n\$PartsExpected = '[0-9:,]*'\n"
                   r"\$OwnLetters = '[A-Z]*'\n\$LabelHex = '[0-9a-f]*'\n\$Fs = '(exFAT|FAT32)'\n\$Fat32Limit = \d+\n\$WinDir = '[A-Za-z]:\\[A-Za-z0-9:\\ _.()-]*'\n\$StopFileHex = '[0-9a-f]*'\n\n?", header)
      is not None, f"Windows: hlavička skriptu má len číslo, veľkosť, hex, čísla oddielov, písmená a pevné slovo ({header!r})")
check("$WinDir = 'C:\\RealWin'" in header or real_win_hdr, "Windows: $WinDir v hlavičke")
check("$OwnLetters = 'CD'" in header and "$PartsExpected = '1:16000000000'" in header, "Windows: písmená aplikácie a oddiely v hlavičke")
check(bytes.fromhex(re.search(r"ModelHex = '([0-9a-f]*)'", script).group(1)).decode() == "DataTraveler 3.0"
      and bytes.fromhex(re.search(r"FriendlyHex = '([0-9a-f]*)'", script).group(1)).decode() == "Kingston DataTraveler"
      and bytes.fromhex(re.search(r"SignatureHex = '([0-9a-f]*)'", script).group(1)).decode() == "1234567", "Windows: model, názov a Signature idú ako hex")
for token in ("Norm $d.Model", "Norm $d.FriendlyName", "Norm $d.Guid", "Norm $d.Signature", "Norm $d.UniqueId", "$PartsExpected", "$OwnLetters.Contains",
              "Get-PhysicalDisk", "'HDD'", "$d.IsBoot -ne $false", "exit 15", "'RAW'", "Get-Partition -DiskNumber $Number"):
    check(token in script, f"Windows: povýšený skript obsahuje {token}")
check(script.index("exit 10") < script.index("diskpart") and script.index("$OwnLetters.Contains") < script.index("diskpart")
      and script.index("'RAW'") > script.index("diskpart") and script.index("Initialize-Disk") > script.index("'RAW'"),
      "Windows: všetky overenia pred diskpartom, kontrola RAW a prázdnych oddielov až po ňom a pred novým oddielom")
for bad_letters in ({"1"}, {"AB"}, {"C;calc"}, {"é"}):
    try:
        rsc_wipe.windows_script(dev, "exfat", "x", own_letters=bad_letters)
        check(False, f"Windows: zlé písmeno disku odmietnuté ({bad_letters})")
    except rsc_wipe.WipeError:
        check(True, f"Windows: zlé písmeno disku odmietnuté ({bad_letters})")
nos = dict(dev, serial="")
check("$SerialHex = ''" in rsc_wipe.windows_script(nos, "exfat", "x", own_letters=set()) and "$OwnLetters = ''" in rsc_wipe.windows_script(nos, "exfat", "x", own_letters=set()),
      "Windows: bez sériového čísla ostane v hlavičke prázdne a overí sa zvyšok odtlačku")
saved_letters = rsc_wipe._windows_own_letters
rsc_wipe._windows_own_letters = lambda: {"K"}
check("$OwnLetters = 'K'" in rsc_wipe.windows_script(dev, "exfat", "x"), "Windows: písmená aplikácie sa bez zadania zistia samy")
rsc_wipe._windows_own_letters = saved_letters
# cesta k PowerShellu zo systémového adresára Windows, nie z premennej prostredia
# (Na skutočnom Windowse vráti skutočný adresár – podstatné je, že nie D:\\Evil; premenná sa potom vráti.)
real_windows = not isinstance(ctypes.windll, FakeWindll)
saved_root = os.environ.get("SystemRoot")
os.environ["SystemRoot"] = "D:\\Evil"
try:
    ps = rsc_wipe._windows_powershell()
finally:
    if saved_root is None:
        os.environ.pop("SystemRoot", None)
    else:
        os.environ["SystemRoot"] = saved_root
expected_ps = ((saved_root or "C:\\Windows") if real_windows else "C:\\RealWin") + "\\System32\\WindowsPowerShell\\v1.0\\powershell.exe"
check(ps.lower() == expected_ps.lower() and "evil" not in ps.lower(), f"Windows: PowerShell z GetSystemWindowsDirectoryW, nie z SystemRoot ({ps} / {expected_ps})")
check(all("kód" not in rsc_wipe.windows_exit_text(c) for c in (10, 11, 12, 13, 14, 15)) and "kód 99" in rsc_wipe.windows_exit_text(99), "Windows: každý návratový kód 10–15 má vlastný text")
check(bytes.fromhex(re.search(r"SerialHex = '([0-9a-f]*)'", script).group(1)).decode() == "WX12"
      and bytes.fromhex(re.search(r"LabelHex = '([0-9a-f]*)'", script).group(1)).decode() == "Foto", "Windows: sériové číslo a názov idú ako hex")
check(script.endswith(rsc_wipe.WINDOWS_WIPE_BODY) and "clean all" in script and "Initialize-Disk" in script and "-PartitionStyle MBR" in script
      and "-UseMaximumSize" in script and "Format-Volume" in script and "-Confirm:$false" in script, "Windows: pevné telo (clean all, MBR, New-Partition, Format-Volume)")
check("$d.Size -ne $Size" in script and "SerialNumber" in script and "IsBoot" in script, "Windows: skript sám znova overí disk (veľkosť, sériové číslo, systém)")
check("FAT32" in rsc_wipe.windows_script(dev, "fat32", "x") and "x".upper().encode().hex() in rsc_wipe.windows_script(dev, "fat32", "x"), "Windows: FAT32 s názvom veľkými")
argv = rsc_wipe.windows_argv(script)
check(argv[1:6] == ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-EncodedCommand"] and len(argv) == 7
      and base64.b64decode(argv[6]).decode("utf-16-le") == script, "Windows: argumenty PowerShellu = -EncodedCommand s presne týmto skriptom (žiadny súbor)")
for bad_dev in (dict(dev, number="1; calc"), dict(dev, number=-1), dict(dev, number=True), dict(dev, size="1"), dict(dev, size=0)):
    try:
        rsc_wipe.windows_script(bad_dev, "exfat", "x")
        check(False, f"Windows: nepovolené číslo/veľkosť odmietnuté ({bad_dev['number']!r}, {bad_dev['size']!r})")
    except rsc_wipe.WipeError:
        check(True, f"Windows: nepovolené číslo/veľkosť odmietnuté ({bad_dev['number']!r}, {bad_dev['size']!r})")
try:
    rsc_wipe.windows_script(dev, "exfat", "a'; calc; '")
    check(False, "Windows: škodlivý názov odmietnutý")
except rsc_wipe.WipeError:
    check(True, "Windows: škodlivý názov odmietnutý")
evil = dict(dev, serial="'; calc; '")
check("calc" not in rsc_wipe.windows_script(evil, "exfat", "x").split("$ErrorActionPreference")[0], "Windows: sériové číslo sa do skriptu nikdy nedostane ako text")

# L6: PARTLABEL, PARTUUID v root= a live-media=, členovia pripojeného poľa md
refs2 = rsc_wipe.parse_cmdline_refs("root=PARTLABEL=moj-root live-media=PARTUUID=AB-12 live-media=PARTLABEL=zivy")
check(refs2 == [("partlabel", "moj-root"), ("partuuid", "AB-12"), ("partlabel", "zivy")], f"cmdline: PARTLABEL a PARTUUID v root= / live-media= ({refs2})")
got_, reason = refused_by(context={"refs": [("partlabel", "K-LABEL")]}, children=[dict(part("sdl1p1", 16 * GB, ["/media/u/K"], "K"), partlabel="K-LABEL")])
check("sdl1" not in got_ and "command line" in reason and "partlabel" in reason, "Linux: PARTLABEL z /proc/cmdline odmietnutý")
got_, reason = refused_by(context={"refs": [("partlabel", "INY")]}, children=[dict(part("sdl1p1", 16 * GB, ["/media/u/K"], "K"), partlabel="K-LABEL")])
check("sdl1" in got_, "Linux: iný PARTLABEL nevadí")
md_ctx = {"md": [{"name": "md0", "slaves": ["sdl1p1"], "majmin": "9:0"}], "mountinfo": [("9:0", "/data")]}
got_, reason = refused_by(context=md_ctx, children=[part("sdl1p1", 16 * GB, [None], majmin="8:17")])
check("sdl1" not in got_ and "md RAID" in reason, "Linux: člen pripojeného poľa md odmietnutý")
got_, reason = refused_by(context={"md": md_ctx["md"], "mountinfo": []}, children=[part("sdl1p1", 16 * GB, [None], majmin="8:17")])
check("sdl1" in got_, "Linux: člen nepripojeného poľa md sa neodmieta")
got_, reason = refused_by(context={"md": md_ctx["md"], "swaps": ["/dev/md0"]}, children=[part("sdl1p1", 16 * GB, [None], majmin="8:17")])
check("sdl1" not in got_ and "md RAID" in reason, "Linux: člen poľa md použitého ako swap odmietnutý")
got_, reason = refused_by(context={"md": [{"name": "md1", "slaves": ["sdz9"], "majmin": "9:1"}], "mountinfo": [("9:1", "/")]})
check("sdl1" in got_, "Linux: cudzie pole md nevadí")

# wipe() s predstieraným prostredím: odmietnutie zmeneného zariadenia, FAT32 > 32 GB vo Windowse, príkazy v poradí
saved = (rsc_wipe.recheck, rsc_wipe.ON_WINDOWS, rsc_wipe.ON_MAC, rsc_wipe.sys.platform)
try:
    rsc_wipe.ON_MAC = False
    rsc_wipe.sys.platform = "linux"
    rsc_wipe.recheck = lambda d: dict(d, serial="INY")
    try:
        rsc_wipe.wipe(found["sdb"], "exfat", "x")
        check(False, "wipe: vymenený kľúč odmietnutý")
    except rsc_wipe.WipeError as problem:
        check("medzitým" in str(problem), "wipe: vymenený kľúč odmietnutý pred zápisom")
    rsc_wipe.recheck = lambda d: None
    try:
        rsc_wipe.wipe(found["sdb"], "exfat", "x")
        check(False, "wipe: zmiznuté zariadenie odmietnuté")
    except rsc_wipe.WipeError:
        check(True, "wipe: zmiznuté zariadenie odmietnuté")
    try:
        rsc_wipe.wipe(found["sdb"], "ntfs", "x")
        check(False, "wipe: neznámy súborový systém odmietnutý")
    except rsc_wipe.WipeError:
        check(True, "wipe: neznámy súborový systém odmietnutý")

    # Linux: celý priebeh s predstieraným subprocessom
    calls: list = []

    class FakeProcess:
        returncode = 0

        def __init__(self, argv, **_kw):
            calls.append(("popen", argv))

        def poll(self):
            return 0

        def communicate(self):
            return "", ""

    def fake_run(argv, capture_output=True, text=True, timeout=None, **_kw):
        calls.append(("run", argv))
        out = ""
        if argv[:2] == ["gdbus", "introspect"]:
            out = ""
        if argv[-1] == "Version" or "PartitionTable.CreatePartitionAndFormat" in argv:
            out = "(objectpath '/org/freedesktop/UDisks2/block_devices/sdb1',)"
        if argv[-1] == "Drive":
            out = "(<objectpath '/org/freedesktop/UDisks2/drives/SanDisk_Cruzer'>,)"
        if argv[-1] == "Serial":
            out = "(<'SER'>,)"
        return subprocess.CompletedProcess(argv, 0, out, "")
    real_run, real_popen, real_which = subprocess.run, subprocess.Popen, rsc_wipe.shutil.which
    rsc_wipe.recheck = lambda d: dict(d)
    rsc_wipe.ON_WINDOWS = False
    sys_platform = rsc_wipe.sys.platform
    rsc_wipe.sys.platform = "linux"
    subprocess.run, subprocess.Popen = fake_run, FakeProcess
    rsc_wipe.shutil.which = lambda _n: "/usr/bin/gdbus"
    steps: list = []
    try:
        message = rsc_wipe.wipe(found["sdb"], "exfat", "Foto", lambda f, t: steps.append(t))
    finally:
        subprocess.run, subprocess.Popen = real_run, real_popen
        rsc_wipe.shutil.which = real_which
        rsc_wipe.sys.platform = sys_platform
    order = [c[1][c[1].index("--method") + 1] if "--method" in c[1] else c[1][1] for c in calls]
    unmount = [i for i, m in enumerate(order) if m.endswith("Filesystem.Unmount")]
    fmt = [i for i, m in enumerate(order) if m.endswith("Block.Format")]
    create_at = [i for i, m in enumerate(order) if m.endswith("CreatePartitionAndFormat")]
    check(unmount and fmt and create_at and unmount[0] < fmt[0] < create_at[0], f"wipe Linux: odpojiť → Format → CreatePartitionAndFormat ({order})")
    check(calls[[c[0] for c in calls].index("popen")][1] == rsc_wipe.gdbus_format_argv("sdb"), "wipe Linux: Format ide presne ako overený argv")
    check("Foto" in message and "exFAT" in message and steps and steps[-1] == "Hotovo", f"wipe Linux: správa a priebeh ({message})")
    check(all(isinstance(c[1], list) for c in calls), "wipe Linux: každý príkaz je zoznam argumentov")

    # Linux: opätovná kontrola tesne pred vytvorením oddielu (oddiely už nie sú, PTUUID sa zmenil – to nevadí)
    def run_linux(device, fresh_devices, cancel_event=None, job_state=None, popen_cls=FakeProcess, wait=None):
        calls.clear()
        state = job_state if job_state is not None else {"job": False, "cancel_ends": True}
        fresh = list(fresh_devices)

        def fake_run2(argv, capture_output=True, text=True, timeout=None, **_kw):
            calls.append(("run", argv))
            out = ""
            if argv[:2] == ["gdbus", "introspect"] and state.get("introspect_fail"):
                return subprocess.CompletedProcess(argv, 1, "", "Error: no bus")
            if argv[:2] == ["gdbus", "introspect"]:
                out = "node /org/freedesktop/UDisks2/jobs/7 {\n}\n" if state["job"] else ""
            elif argv[-1] == "Drive" and "org.freedesktop.DBus.Properties.Get" in argv:
                out = "(<objectpath '/org/freedesktop/UDisks2/drives/SanDisk_Cruzer'>,)"
            elif argv[-1] == "Serial" and "org.freedesktop.DBus.Properties.Get" in argv:
                out = "(<'%s'>,)" % state.get("drive_serial", "SER")
            elif "org.freedesktop.DBus.Properties.GetAll" in argv and state.get("props_fail"):
                return subprocess.CompletedProcess(argv, 1, "", "Error: connection lost")
            elif "org.freedesktop.DBus.Properties.GetAll" in argv:
                out = "({'Progress': <0.5>, 'ProgressValid': <true>, 'Objects': <[objectpath '/org/freedesktop/UDisks2/block_devices/sdb']>},)"
            elif any(a.endswith("Job.Cancel") for a in argv):
                state["cancel_sent"] = True
                if state["cancel_ends"]:
                    state["job"] = False
            elif argv[-1] == "Version" or "PartitionTable.CreatePartitionAndFormat" in argv:
                out = "(objectpath '/org/freedesktop/UDisks2/block_devices/sdb1',)"
            return subprocess.CompletedProcess(argv, 0, out, "")
        saved_inner = (subprocess.run, subprocess.Popen, rsc_wipe.shutil.which, rsc_wipe.recheck, rsc_wipe.time.sleep, rsc_wipe.CANCEL_WAIT)
        subprocess.run, subprocess.Popen = fake_run2, popen_cls
        rsc_wipe.shutil.which = lambda _n: "/usr/bin/gdbus"
        rsc_wipe.recheck = lambda d: fresh.pop(0) if fresh else None
        rsc_wipe.time.sleep = lambda _s: None
        if wait is not None:
            rsc_wipe.CANCEL_WAIT = wait
        try:
            return rsc_wipe.wipe(device, "exfat", "Foto", None, cancel_event), None
        except (rsc_wipe.WipeError, rsc_wipe.WipeCancelled) as problem:
            return None, problem
        finally:
            subprocess.run, subprocess.Popen, rsc_wipe.shutil.which, rsc_wipe.recheck, rsc_wipe.time.sleep, rsc_wipe.CANCEL_WAIT = saved_inner

    def created(calls_) -> bool:
        return any(a.endswith("PartitionTable.CreatePartitionAndFormat") for c in calls_ for a in c[1])
    sdb = found["sdb"]
    emptied = dict(sdb, partitions=[], ptuuid="NOVY-PODPIS")
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied])
    check(problem is None and created(calls), "wipe Linux: druhé overenie po prepísaní (bez oddielov, iný PTUUID) prejde")
    for what, other in (("iné sériové číslo", dict(emptied, serial="INY")), ("iná veľkosť", dict(emptied, size=sdb["size"] - 1)),
                        ("iný model", dict(emptied, model="Iny")), ("zmizlo", None)):
        done_text, problem = run_linux(sdb, [sdb, sdb, other])
        check(isinstance(problem, rsc_wipe.WipeError) and "nový oddiel sa nevytvoril" in str(problem) and not created(calls),
              f"wipe Linux: pred formátovaním {what} = chyba a žiadny CreatePartitionAndFormat")
    done_text, problem = run_linux(sdb, [sdb, sdb, dict(emptied, platform="windows")])
    check(isinstance(problem, rsc_wipe.WipeError), "wipe Linux: iná platforma pri druhom overení = chyba")

    # Linux: zrušenie pred zápisom, počas zápisu (úloha zmizne / ostane bežať)
    event = threading.Event()
    event.set()
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], event)
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "before"
          and not any(c[0] == "popen" for c in calls) and "Nič sa nezmazalo" in rsc_wipe.cancelled_text(problem)
          and "nepoužiteľný" not in rsc_wipe.cancelled_text(problem), "wipe Linux: zrušenie pred zápisom = nič sa nezmazalo, Format sa nespustil")

    class BusyProcess(FakeProcess):
        ended = False

        def __init__(self, argv, **kw):
            super().__init__(argv, **kw)
            self.ended = False

        def poll(self):
            return 0 if self.ended else None

        def terminate(self):
            self.ended = True

        def communicate(self):
            self.ended = True
            return "", "Cancelled"

        returncode = -15
    event = threading.Event()
    event.set()
    state = {"job": True, "cancel_ends": True}
    # zrušenie sa nastaví až po spustení Formatu: simulujeme to udalosťou nastavenou tesne po Popen
    class LateCancel(BusyProcess):
        def __init__(self, argv, **kw):
            super().__init__(argv, **kw)
            event_late.set()
    event_late = threading.Event()
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], event_late, state, LateCancel, wait=5)
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "after" and state.get("cancel_sent")
          and "nepoužiteľný" in rsc_wipe.cancelled_text(problem) and not created(calls),
          "wipe Linux: zrušenie počas prepisovania, úloha zmizla = zastavené, kľúč nepoužiteľný")
    event_late = threading.Event()
    state = {"job": True, "cancel_ends": False}
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], event_late, state, LateCancel, wait=3)
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "unsure" and "ešte môže bežať" in rsc_wipe.cancelled_text(problem),
          "wipe Linux: úloha po zrušení nezmizla do limitu = hlási, že prepisovanie ešte môže bežať")
    check(rsc_wipe.CANCEL_WAIT == 30, "wipe Linux: čakanie na zrušenie je 30 s")

    # M1: tesne pred Block.Format sa zariadenie aj sériové číslo jednotky v UDisks2 overia znova
    def formatted(calls_) -> bool:
        return any(c[0] == "popen" for c in calls_)
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied])
    check(problem is None and formatted(calls), "wipe Linux M1: nezmenené zariadenie a sériové číslo prejdú")
    for what, other in (("iný model", dict(sdb, model="Iny")), ("iné sériové číslo", dict(sdb, serial="INY")),
                        ("iné oddiely", dict(sdb, partitions=[])), ("zmizlo", None)):
        done_text, problem = run_linux(sdb, [sdb, other, emptied])
        check(isinstance(problem, rsc_wipe.WipeError) and "Nič sa nezmazalo" in str(problem) and not formatted(calls) and not created(calls),
              f"wipe Linux M1: pred Block.Format {what} = chyba, Format sa nespustil")
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], job_state={"job": False, "cancel_ends": True, "drive_serial": "INE"})
    check(isinstance(problem, rsc_wipe.WipeError) and "Nič sa nezmazalo" in str(problem) and not formatted(calls),
          "wipe Linux M1: iné sériové číslo jednotky v UDisks2 = Format sa nespustil")
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], job_state={"job": False, "cancel_ends": True, "drive_serial": ""})
    check(isinstance(problem, rsc_wipe.WipeError) and not formatted(calls), "wipe Linux M1: neprečítané sériové číslo jednotky = Format sa nespustil")
    check(any(c[0] == "run" and c[1][-1] == "Serial" for c in calls), "wipe Linux M1: sériové číslo sa číta z org.freedesktop.UDisks2.Drive")
    order_ = [("popen" if c[0] == "popen" else c[1][-1]) for c in calls]
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied])
    order_ = [("popen" if c[0] == "popen" else c[1][-1]) for c in calls]
    check(order_.index("Serial") < order_.index("popen"), "wipe Linux M1: kontrola sériového čísla je pred spustením Block.Format")
    nos = dict(sdb, serial="")
    done_text, problem = run_linux(nos, [nos, nos, dict(nos, partitions=[])], job_state={"job": False, "cancel_ends": True, "drive_serial": ""})
    check(problem is None and formatted(calls), "wipe Linux M1: zariadenie bez sériového čísla sa podľa sériového čísla neoverí")

    # L3: chyba gdbus nie je „žiadna úloha“
    state = {"job": False, "cancel_ends": True, "introspect_fail": True}
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], job_state=state)
    check(isinstance(problem, rsc_wipe.WipeError) and "Nepodarilo sa zistiť" in str(problem) and not created(calls),
          "wipe Linux L3: neznámy stav úloh po Format = CreatePartitionAndFormat sa nespustí")
    state = {"job": True, "cancel_ends": True, "props_fail": True}
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], job_state=state)
    check(isinstance(problem, rsc_wipe.WipeError) and not created(calls), "wipe Linux L3: chyba čítania vlastností úlohy = CreatePartitionAndFormat sa nespustí")
    event_late = threading.Event()
    state = {"job": True, "cancel_ends": True, "introspect_fail": True}
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], event_late, state, LateCancel, wait=3)
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "unsure" and not created(calls),
          "wipe Linux L3: pri zrušení a neznámom stave úloh sa hlási „nepotvrdené“")
    state = {"job": False}
    rsc_wipe.gdbus_job_props_argv  # noqa: B018
    try:
        saved_run = rsc_wipe._run
        rsc_wipe._run = lambda argv, timeout=120: subprocess.CompletedProcess(argv, 1, "", "Error: GDBus.Error:org.freedesktop.DBus.Error.UnknownObject")
        try:
            rsc_wipe._job_for("/org/freedesktop/UDisks2/block_devices/sdb")
            check(False, "L3: _job_for pri chybe gdbus vyhodí JobUnknown")
        except rsc_wipe.JobUnknown:
            check(True, "L3: _job_for pri chybe gdbus vyhodí JobUnknown")
    finally:
        rsc_wipe._run = saved_run

    # Windows: FAT32 > 32 GB odmietnutý ešte pred povýšením
    rsc_wipe.ON_WINDOWS = True
    rsc_wipe.sys.platform = "win32"
    rsc_wipe.recheck = lambda d: dict(d)
    elevated: list = []
    saved_elevated = rsc_wipe._run_elevated
    made_files: list = []
    saved_mk, saved_open, saved_exists, saved_rm = rsc_wipe.tempfile.mkdtemp, getattr(rsc_wipe, "open", None), rsc_wipe.os.path.exists, rsc_wipe.shutil.rmtree
    removed: list = []
    rsc_wipe.tempfile.mkdtemp = lambda prefix="": "C:\\Users\\Anna\\AppData\\Local\\Temp\\" + prefix + "abc"
    rsc_wipe.open = lambda path, mode="r": made_files.append((path, mode)) or io.StringIO()
    rsc_wipe.os.path.exists = lambda path: path in [m[0] for m in made_files]
    rsc_wipe.shutil.rmtree = lambda path, ignore_errors=False: removed.append(path)
    rsc_wipe._run_elevated = lambda argv, tick: elevated.append(argv) or 0
    try:
        try:
            rsc_wipe.wipe(wfound["3"], "fat32", "x")
            check(False, "wipe Windows: FAT32 nad 32 GB odmietnutý")
        except rsc_wipe.WipeError as problem:
            check("32 GB" in str(problem) and not elevated, "wipe Windows: FAT32 nad 32 GB odmietnutý bez povýšenia")
        message = rsc_wipe.wipe(wfound["1"], "exfat", "Foto")
        check(len(elevated) == 1 and base64.b64decode(elevated[0][-1]).decode("utf-16-le") == rsc_wipe.windows_script(wfound["1"], "exfat", "Foto", stop_file="C:\\Users\\Anna\\AppData\\Local\\Temp\\rscwipeabc\\stop"),
              "wipe Windows: jedno povýšenie s pevným skriptom")
        rsc_wipe._run_elevated = lambda argv, tick: None
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto")
            check(False, "wipe Windows: odmietnuté UAC")
        except rsc_wipe.WipeError as problem:
            check("Nič sa nezmazalo" in str(problem), "wipe Windows: odmietnuté UAC = nič sa nezmazalo")
        rsc_wipe._run_elevated = lambda argv, tick: 10
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto")
            check(False, "wipe Windows: zmena zariadenia v povýšenom skripte")
        except rsc_wipe.WipeError as problem:
            check("medzitým" in str(problem), "wipe Windows: povýšený skript hlási zmenu zariadenia")
        rsc_wipe._run_elevated = lambda argv, tick: 15
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto")
            check(False, "wipe Windows: po diskparte disk nie je RAW")
        except rsc_wipe.WipeError as problem:
            check("nepovažujte" in str(problem) and "Hotovo" not in str(problem), "wipe Windows: neoverené prepísanie sa nikdy nehlási ako hotové")
        event = threading.Event()
        event.set()
        rsc_wipe._run_elevated = lambda argv, tick: elevated.append("zle") or 0
        before = len(elevated)
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, event)
            check(False, "wipe Windows: zrušenie pred UAC")
        except rsc_wipe.WipeCancelled as problem:
            check(len(elevated) == before and problem.stage == "before" and "Nič sa nezmazalo" in rsc_wipe.cancelled_text(problem),
                  "wipe Windows: zrušenie pred UAC nič nespustí a hlási, že sa nič nezmazalo")
        # zrušenie počas behu: tick vytvorí zastavovací súbor (open "x"), kód 21 = po začiatku zápisu, 22 = pred ním
        for exit_code, stage in ((21, "after"), (22, "before")):
            made_files.clear()
            removed.clear()
            event = threading.Event()
            def fake_elevated(argv, tick, exit_code=exit_code, event=event):
                event.set()
                tick()
                tick()
                return exit_code
            rsc_wipe._run_elevated = fake_elevated
            try:
                rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, event)
                check(False, f"wipe Windows: kód {exit_code} = zrušené")
            except rsc_wipe.WipeCancelled as problem:
                check(problem.stage == stage, f"wipe Windows: kód {exit_code} sa mapuje na zrušenie ({stage})")
            check(len(made_files) == 1 and made_files[0][1] == "x" and made_files[0][0].endswith("\\stop"),
                  "wipe Windows: zrušenie vytvorí zastavovací súbor práve raz (režim x)")
            check(len(removed) == 1 and removed[0].endswith("abc"), "wipe Windows: dočasná zložka sa na konci zmaže")
        made_files.clear()
        rsc_wipe._run_elevated = lambda argv, tick: (tick(), 0)[1]
        rsc_wipe.wipe(wfound["1"], "exfat", "Foto")
        check(not made_files, "wipe Windows: bez zrušenia sa zastavovací súbor nevytvorí")
        check(rsc_wipe.can_cancel() is True, "Windows: zrušiť sa dá aj po povolení správcu")
    finally:
        rsc_wipe._run_elevated = saved_elevated
        rsc_wipe.tempfile.mkdtemp, rsc_wipe.os.path.exists, rsc_wipe.shutil.rmtree = saved_mk, saved_exists, saved_rm
        if saved_open is None:
            del rsc_wipe.open
        else:
            rsc_wipe.open = saved_open
finally:
    rsc_wipe.recheck, rsc_wipe.ON_WINDOWS, rsc_wipe.ON_MAC, rsc_wipe.sys.platform = saved

check(any("PhotoRec" in t for t in rsc_wipe.warning_text()) and len(rsc_wipe.warning_text()) == 3, "poctivé upozornenie je v jadre")
# macOS: výstup jadra --wipe-list.
mac = rsc_wipe.parse_mac(json.dumps({"devices": [
    {"id": "disk4", "media": "SanDisk", "bus": "USB", "size": 32000000000, "serial": "AB12", "identity": "a" * 64,
     "partitions": [{"id": "disk4s1", "name": "FOTKY", "mountPoint": "/Volumes/FOTKY", "size": 31000000000}]},
    {"id": "disk5;rm", "media": "x", "bus": "USB", "size": 1, "identity": "a" * 64},
    {"id": "disk6", "media": "x", "bus": "USB", "size": 1000, "identity": "nehex"}],
    "refused": [{"name": "Interný", "reason": "interný disk"}]}), refused := [])
check(len(mac) == 1 and mac[0]["path"] == "/dev/disk4" and mac[0]["serial"] == "AB12" and mac[0]["partitions"][0]["label"] == "FOTKY"
      and refused == [("Interný", "interný disk")], "macOS: výpis jadra, zlé id a odtlačok vypadnú")
check(rsc_wipe.parse_mac("nie json") == [] and rsc_wipe.parse_mac("[]") == [], "macOS: zlý výstup jadra = nič")
# Get-PhysicalDisk nemá parameter -DeviceId: chyba väzby by ukončila celý skript (vo Windowse overené – zoznam bol prázdny).
check("-DeviceId" not in rsc_wipe.WINDOWS_LIST_SCRIPT and "-DeviceId" not in rsc_wipe.WINDOWS_WIPE_BODY, "Windows: Get-PhysicalDisk bez neexistujúceho parametra")

# M2 / M3 / L1: povýšený skript
body = rsc_wipe.WINDOWS_WIPE_BODY
check("System.Diagnostics.ProcessStartInfo" in body and "RedirectStandardInput = $true" in body and "$proc.StandardInput.WriteLine('clean all')" in body
      and "UseShellExecute = $false" in body and "CreateNoWindow = $true" in body, "Windows cancel: diskpart beží ako Process s príkazmi cez štandardný vstup")
check("Set-Content" not in body and "Out-File" not in body and "/s " not in body and ".txt" not in body and "Get-Content" not in body and "ReadAllText" not in body,
      "Windows cancel: žiadny súbor so skriptom pre diskpart a obsah zastavovacieho súboru sa nečíta")
check(body.count("Test-Path -LiteralPath $StopFile") == 2 and "$proc.Kill()" in body and "exit 21" in body and "exit 22" in body
      and body.index("exit 22") < body.index("$stage = 'post'") < body.index("exit 21") and body.index("exit 22") < body.index("[System.Diagnostics.Process]::Start"),
      "Windows cancel: zastavovací súbor sa kontroluje pred aj počas clean all (22 pred zápisom, 21 po ňom)")
check("if (-not $proc.HasExited) { exit 20 }" in body and body.index("WaitForExit(10000)") < body.index("exit 20") < body.index("exit 21"),
      "Windows cancel: ak diskpart po zabití ešte beží, skončí 20 (stav neznámy), nie 21")
stop_path = "C:\\Users\\Ján Novák\\AppData\\Local\\Temp\\rscwipe'ab$(c)\\stop"   # diakritika aj ' a $ – ide v hex
hdr = rsc_wipe.windows_script(dev, "exfat", "x", own_letters=set(), stop_file=stop_path)
check(f"$StopFileHex = '{stop_path.encode().hex()}'\n" in hdr.split("$ErrorActionPreference")[0] and "$StopFile = Decode $StopFileHex" in hdr,
      "Windows cancel: hlavička nesie cestu v hex (aj s diakritikou a ' či $), telo ju dekóduje")
for bad_stop in ("/tmp/stop", "C:\\x\\..\\stop", "stop", "C:\\x\\a\nb", "\\\\server\\share\\stop"):
    try:
        rsc_wipe.windows_script(dev, "exfat", "x", own_letters=set(), stop_file=bad_stop)
        check(False, f"Windows cancel: nebezpečná cesta {bad_stop!r} odmietnutá")
    except rsc_wipe.WipeError:
        check(True, f"Windows cancel: nebezpečná cesta {bad_stop!r} odmietnutá")
check("Vymazanie sa zrušilo" in rsc_wipe.windows_exit_text(21) and "Nič sa nezmazalo" in rsc_wipe.windows_exit_text(22), "Windows cancel: texty kódov 21 a 22")
check("$stage = 'pre'" in body and "$stage = 'post'" in body and body.index("$stage = 'post'") < body.index("clean all")
      and body.index("$stage = 'post'") > body.index("$Fs -eq 'FAT32'"), "Windows M3: fáza „pre“ trvá do tesne pred diskpartom, potom „post“")
check("if ($stage -eq 'pre') { exit 13 } else { exit 17 }" in body, "Windows M3: výnimka = kód 13 pred zápisom, kód 17 po ňom")
check("$dpText = " in body and "$outTask.Result" in body and "$dpCode = $proc.ExitCode" in body, "Windows M2: výstup diskpartu sa zachytí do premennej")
check("PhysicalDrive" in body and "[System.IO.File]::Open" in body and "'Open', 'Read', 'ReadWrite'" in body and "Test-ZeroSamples" in body
      and "exit 16" in body and body.index("exit 16") < body.index("Initialize-Disk") and body.index("clean all") < body.index("Test-ZeroSamples ("),
      "Windows M2: po clean all a pred Initialize-Disk sa vzorky z \\\\.\\PhysicalDrive čítajú a overujú")
check("1048576" in body and "4096" in body and "$k -le 8" in body and "$k / 9" in body.replace("$total * $k / 9", "$k / 9"), "Windows M2: prvý a posledný MiB + 8 rovnomerných blokov, zarovnanie na 4096")
check(all(x not in body and x not in rsc_wipe.WINDOWS_LIST_SCRIPT for x in ("??", "&&", " ? ", "?.")), "Windows: skript bez operátorov PowerShellu 7 (??, &&, ternárny)")
check(body.count("{") == body.count("}") and body.count("(") == body.count(")"), "Windows: vyvážené zátvorky v skripte")
check("[int][char]$p.DriveLetter -ne 0" in body and "[int][char]$p.DriveLetter -ne 0" in rsc_wipe.WINDOWS_LIST_SCRIPT
      and "DriveLetter=[string]$p.DriveLetter" not in rsc_wipe.WINDOWS_LIST_SCRIPT, "Windows L1: písmeno „\\0“ sa v oboch skriptoch nepoužije")
nul = rsc_wipe.parse_windows(json.dumps([wdisk(40, "USB", 8 * GB, partitions=[{"PartitionNumber": 1, "DriveLetter": "\u0000", "Size": 1, "Label": "", "FileSystem": "RAW"}])]), {"C"})
check(len(nul) == 1 and nul[0]["partitions"][0]["mountpoint"] == "" and nul[0]["partitions"][0]["mountpoints"] == [], "Windows L1: písmeno „\\0“ v Pythone = bez písmena")
check(all(rsc_wipe.windows_exit_text(c) and "kód" not in rsc_wipe.windows_exit_text(c) for c in (13, 16, 17, 18)), "Windows: kódy 13, 16, 17, 18 majú vlastný text")
check("Nič sa nezmazalo" in rsc_wipe.windows_exit_text(13) and "Nič sa nezmazalo" in rsc_wipe.windows_exit_text(18)
      and "Nič sa nezmazalo" not in rsc_wipe.windows_exit_text(17) and "naformátujte" in rsc_wipe.windows_exit_text(17)
      and "nepovažujte" in rsc_wipe.windows_exit_text(16), "Windows M3: poctivé texty (13 a 18 nič sa nezmazalo, 17 prepísané, 16 neoverené)")
# zlyhanie ShellExecute: nič sa nezmazalo
class _Shell:
    def ShellExecuteExW(self, ref):  # noqa: N802
        return 0
class _K32:
    def GetLastError(self):  # noqa: N802
        return 5
saved_windll = getattr(ctypes, "windll", None)
saved_gle = getattr(ctypes, "GetLastError", None)
ctypes.windll = type("W", (), {"shell32": _Shell(), "kernel32": _K32()})()
ctypes.GetLastError = lambda: 5
try:
    launch = rsc_wipe._run_elevated(["powershell.exe", "-X"], lambda: None)
except Exception as problem:  # noqa: BLE001
    launch = repr(problem)
finally:
    ctypes.windll = saved_windll
    if saved_gle is None:
        del ctypes.GetLastError
    else:
        ctypes.GetLastError = saved_gle
check(launch == rsc_wipe.LAUNCH_FAILED and "Nič sa nezmazalo" in rsc_wipe.windows_exit_text(launch), f"Windows M3: zlyhanie ShellExecute = nič sa nezmazalo ({launch})")

# skripty na kontrolu syntaxe v skutočnom Windowse
SCRATCH = Path("/private/tmp/claude-501/-Users-phantas-projects-personal-rs-commander/4e5d36b6-9967-427b-9cb2-2d494695fb8e/scratchpad")
if SCRATCH.is_dir():
    (SCRATCH / "list.ps1").write_text(rsc_wipe.WINDOWS_LIST_SCRIPT, encoding="utf-8-sig")
    (SCRATCH / "wipe.ps1").write_text(rsc_wipe.windows_script(
        {"number": 1, "size": 16 * GB, "serial": "WX12", "model_raw": "Cruzer", "friendly": "SanDisk Cruzer", "guid": "", "signature": "12345678",
         "unique_id": "USBSTOR\\\\X", "partitions": [{"number": 1, "size": 16 * GB}]}, "exfat", "Foto", own_letters={"C"}), encoding="utf-8-sig")

print("\nvšetko v poriadku" if not failed else f"\nzlyhalo: {failed}")
sys.exit(1 if failed else 0)
