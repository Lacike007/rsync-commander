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
REAL_PAGEFILE_LETTERS = rsc_wipe._windows_pagefile_letters
rsc_wipe._windows_pagefile_letters = lambda: set()   # register Windowsu tu nie je; skutočná funkcia sa skúša nižšie s predstieraným winreg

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
def crypt(mounts=None):
    return {"name": "luks", "path": "/dev/mapper/luks", "type": "crypt", "size": 15 * GB, "mountpoints": mounts or [None], "label": None, "fstype": "ext4"}


_zr: list = []
zgot = {d["id"]: d for d in rsc_wipe.parse_lsblk(json.dumps({"blockdevices": [
    disk("sdza", 16 * GB, children=[part("sdza1", 16 * GB, [], fstype="zfs_member", uuid="Z1")]),
    dict(disk("sdzb", 16 * GB), fstype="zfs_member", uuid="Z2"),
    disk("sdzc", 16 * GB, children=[dict(part("sdzc1", 16 * GB, [], fstype="crypto_LUKS"), children=[crypt()])]),
    disk("sdzd", 16 * GB, children=[part("sdzd1", 16 * GB, [], fstype="crypto_LUKS")]),
    disk("sdze", 16 * GB, children=[part("sdze1", 16 * GB, [], fstype="linux_raid_member", uuid="R1")]),
    disk("sdzf", 16 * GB, children=[dict(part("sdzf1", 16 * GB, [], fstype="linux_raid_member", uuid="R2"), children=[dict(part("md0", 16 * GB, [], typ="raid1"))])]),
    disk("sdzg", 16 * GB, children=[part("sdzg1", 16 * GB, [], fstype="btrfs", uuid="B1")])]}), refused=_zr)}
zwhy = dict(_zr)
check("/dev/sdza" in zwhy and "ZFS" in zwhy["/dev/sdza"] and "/dev/sdzb" in zwhy, "Linux: disk so zfs_member (aj jediný disk, aj bez oddielov) sa neponúkne")
check("/dev/sdzc" in zwhy and "LUKS" in zwhy["/dev/sdzc"], "Linux: otvorené mapovanie LUKS (nepripojené) sa neponúkne")
check({"sdzd", "sdze", "sdzg"} <= set(zgot) and "/dev/sdzf" in zwhy,
      f"Linux: zamknutý LUKS bez potomka, nezložený člen md a jediný btrfs ostanú; zložené md sa odmietne ({sorted(zgot)})")
check("/dev/sdk" in why, "Linux: disk s touto aplikáciou (dodaný prípojný bod) odmietnutý")
check("/dev/sdb1" not in found and all(d["path"] != "/dev/sdb1" for d in found.values()) and why.get("/dev/sdb1"), "Linux: oddiel (nie disk) odmietnutý")
check("/dev/loop0" in why and "/dev/zram0" in why, "Linux: loop a virtuálne zariadenia odmietnuté")
check("/dev/sdg" in why and "2 TiB" in why["/dev/sdg"], "Linux: nad 2 TiB (limit MBR) odmietnuté")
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
check(not why2 and set(got) == {"sdaa", "sdab", "sdac", "sdad"} and got["sdab"]["big"],
      "Linux: točivý externý USB disk (ROTA=1, aj 1 TB) je povolený (s upozornením na veľkosť)")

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
def wdisk(number, bus, size, boot=False, system=False, serial="WX12", partitions=None, ro=False, ok=True, media="Unspecified", removable="Removable Media", offline=False):
    return {"Number": number, "FriendlyName": "Kingston DataTraveler", "Model": "DataTraveler 3.0", "Manufacturer": "Kingston",
            "SerialNumber": serial, "Size": size, "BusType": bus, "IsBoot": boot, "IsSystem": system, "IsReadOnly": ro, "IsOffline": offline,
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
                   ):
    got_, why_ = wparsed(node)
    check("21" not in got_ and why_, f"Windows: {what} = odmietnuté")
w_ok, _ = wparsed(wdisk(22, "USB", 8 * GB, media="SSD"), wdisk(23, "USB", 8 * GB, media="Unspecified"),
                  wdisk(26, "USB", 2000398934016, media="HDD"), wdisk(27, "USB", 8 * GB, media="3"))
check(set(w_ok) == {"22", "23", "26", "27"}, "Windows: SSD, neurčený typ média aj externý točivý USB disk (HDD) prejdú")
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
check(ok_label("exfat", "😀" * 5) == "😀" * 5 and ok_label("exfat", "é" * 11), "názov: exFAT sa počíta v jednotkách UTF-16 (5 emoji = 10 ešte prejde)")
for emoji_text in ("😀" * 6, "😀" * 5 + "ab"):
    try:
        ok_label("exfat", emoji_text)
        check(False, "názov: emoji nad 11 jednotiek UTF-16 sa odmietne")
    except rsc_wipe.WipeError:
        check(True, "názov: emoji nad 11 jednotiek UTF-16 sa odmietne")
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
check("Nič sa nezmazalo" in rsc_wipe.windows_exit_text(19) and "čiastočne" in rsc_wipe.windows_exit_text(12) and "Len naformátovať (rýchle)" in rsc_wipe.windows_exit_text(12),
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
    METHOD_OVERWRITE, METHOD_FORMAT, METHODS = rsc_wipe.METHOD_OVERWRITE, rsc_wipe.METHOD_FORMAT, rsc_wipe.METHODS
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
              "$d.IsBoot -ne $false", "exit 15", "'RAW'", "Get-Partition -DiskNumber $Number"):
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
    popen_kwargs: list = []
    run_kwargs: list = []

    class FakeProcess:
        returncode = 0

        def __init__(self, argv, **_kw):
            calls.append(("popen", argv))
            popen_kwargs.append(dict(_kw))

        def poll(self):
            return 0

        def communicate(self):
            return "", ""

    def fake_run(argv, capture_output=True, text=True, timeout=None, **_kw):
        calls.append(("run", argv))
        run_kwargs.append(dict(_kw))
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
    # N3: na POSIX idú všetky podprocesy gdbus vlastnou reláciou (Ctrl+C v termináli zasiahne len rscc)
    posix = os.name == "posix"
    check(popen_kwargs and all(k.get("start_new_session") is True for k in popen_kwargs) == posix
          and run_kwargs and all(k.get("start_new_session") is True for k in run_kwargs) == posix,
          f"wipe Linux: gdbus Format aj ostatné volania gdbus idú s start_new_session ({popen_kwargs[:1]}, {run_kwargs[:1]})")

    # Linux: opätovná kontrola tesne pred vytvorením oddielu (oddiely už nie sú, PTUUID sa zmenil – to nevadí)
    def run_linux(device, fresh_devices, cancel_event=None, job_state=None, popen_cls=FakeProcess, wait=None, method=None):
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
            elif any(a.endswith("Filesystem.Unmount") for a in argv) and state.get("unmount_fail_at") == sum(
                    1 for c in calls if any(a.endswith("Filesystem.Unmount") for a in c[1])):
                return subprocess.CompletedProcess(argv, 1, "", "Error: target is busy")   # N-te odpojenie (počítané aj toto) zlyhá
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
            return rsc_wipe.wipe(device, "exfat", "Foto", None, cancel_event, **({"method": method} if method else {})), None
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
    # Oddiely sa odpájajú pred druhou kontrolou: keď tá zlyhá alebo sa zruší, správa musí povedať, že zariadenie je odpojené.
    note = "Oddiely zariadenia sú odpojené"
    mounted_sdb = dict(sdb, partitions=[dict(p, mountpoints=["/media/x"]) for p in sdb.get("partitions", [])] or [{"name": "sdb1", "path": "/dev/sdb1", "mountpoints": ["/media/x"]}])
    changed_dev = dict(mounted_sdb, serial="INY")
    done_text, problem = run_linux(mounted_sdb, [mounted_sdb, changed_dev])
    check(isinstance(problem, rsc_wipe.WipeError) and "Nič sa nezmazalo" in str(problem) and note in str(problem) and not created(calls),
          f"wipe Linux: zmenené zariadenie po odpojení – správa hovorí, že je odpojené ({problem})")
    unmounted_only = dict(sdb, partitions=[dict(p, mountpoints=[]) for p in sdb.get("partitions", [])])
    done_text, problem = run_linux(unmounted_only, [unmounted_only, dict(unmounted_only, serial="INY")])
    check(isinstance(problem, rsc_wipe.WipeError) and "Nič sa nezmazalo" in str(problem) and note not in str(problem),
          "wipe Linux: nič sa neodpájalo – správa o odpojení sa nepridá")
    class StopAfterUnmount(threading.Event):
        """Zrušenie príde, až keď sa oddiely odpojili (predtým `calls` neobsahuje Unmount)."""
        def is_set(self) -> bool:
            return any(a.endswith("Filesystem.Unmount") for c in calls for a in c[1])
    stop_after_unmount = StopAfterUnmount()
    done_text, problem = run_linux(mounted_sdb, [mounted_sdb, mounted_sdb], cancel_event=stop_after_unmount)
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "before"
          and note in rsc_wipe.cancelled_text(problem) and "Nič sa nezmazalo" in rsc_wipe.cancelled_text(problem) and not created(calls),
          f"wipe Linux: zrušenie po odpojení – správa hovorí, že je odpojené ({problem})")
    # Dva pripojené oddiely: prvý sa odpojí, druhý zlyhá / príde zrušenie po prvom – správa musí povedať čiastočný stav.
    two_mounted = dict(sdb, partitions=[{"name": "sdb1", "path": "/dev/sdb1", "mountpoints": ["/media/x"]},
                                        {"name": "sdb2", "path": "/dev/sdb2", "mountpoints": ["/media/y"]}])
    done_text, problem = run_linux(two_mounted, [two_mounted, two_mounted], job_state={"job": False, "cancel_ends": True, "unmount_fail_at": 2})
    check(isinstance(problem, rsc_wipe.WipeError) and "Nepodarilo sa odpojiť sdb2" in str(problem) and note in str(problem) and not created(calls),
          f"wipe Linux: odpojenie druhého oddielu zlyhá po úspešnom prvom – správa hovorí o odpojených oddieloch ({problem})")
    done_text, problem = run_linux(two_mounted, [two_mounted, two_mounted], job_state={"job": False, "cancel_ends": True, "unmount_fail_at": 1})
    check(isinstance(problem, rsc_wipe.WipeError) and "Nepodarilo sa odpojiť sdb1" in str(problem) and note not in str(problem) and not created(calls),
          f"wipe Linux: zlyhá už prvé odpojenie – nič sa neodpojilo, správa o odpojení sa nepridá ({problem})")

    class StopAfterFirst(threading.Event):
        def is_set(self) -> bool:
            return sum(1 for c in calls if any(a.endswith("Filesystem.Unmount") for a in c[1])) >= 1
    done_text, problem = run_linux(two_mounted, [two_mounted, two_mounted], cancel_event=StopAfterFirst())
    unmounts = [c for c in calls if any(a.endswith("Filesystem.Unmount") for a in c[1])]
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "before" and note in rsc_wipe.cancelled_text(problem)
          and len(unmounts) == 1 and not created(calls), f"wipe Linux: zrušenie uprostred odpájania – správa hovorí o odpojených oddieloch ({problem})")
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
          and "nepoužiteľné" in rsc_wipe.cancelled_text(problem) and not created(calls),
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
check(body.count("(Norm $d2.UniqueId) -ne $uniqueId") == 1 and body.index("$d2 = Get-Disk") < body.index("$stage = 'post'")
      and body.index("Test-Path -LiteralPath $StopFile") < body.index("$d2 = Get-Disk"), "Windows: identita disku sa znova overí tesne pred mazacím diskpartom")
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
      and "Nič sa nezmazalo" not in rsc_wipe.windows_exit_text(17) and "Len naformátovať (rýchle)" in rsc_wipe.windows_exit_text(17)
      and "nepovažujte" in rsc_wipe.windows_exit_text(16), "Windows M3: poctivé texty (13 a 18 nič sa nezmazalo, 17 prepísané, 16 neoverené)")
# zlyhanie ShellExecute: nič sa nezmazalo
class _Shell:
    def ShellExecuteExW(self, ref):  # noqa: N802
        return 0
class _K32:
    def GetLastError(self):  # noqa: N802
        return 5
    def GetSystemWindowsDirectoryW(self, buffer, size):  # noqa: N802
        buffer.value = "C:\\Windows"
        return 10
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


# ======================================================================================================
# Spôsob vymazania: "overwrite" (predvolený, príkazy ako doteraz) a "format" (bez prepisovania celého zariadenia)
# ======================================================================================================
import hashlib  # noqa: E402

check(rsc_wipe.METHODS == ("overwrite", "format") and rsc_wipe.validate_method("format") == "format"
      and rsc_wipe.validate_method("overwrite") == "overwrite", "method: platné hodnoty")
for bad_method in ("", "Format", "FORMAT", " format", "format ", "quick", "overwrite;", None, 1, True, b"format", ["format"], "format\n"):
    try:
        rsc_wipe.validate_method(bad_method)
        check(False, f"method: {bad_method!r} sa odmietne")
    except rsc_wipe.WipeError:
        check(True, f"method: {bad_method!r} sa odmietne")
check(rsc_wipe.method_choices() == [("format", "Len naformátovať (rýchle)"), ("overwrite", "Prepísať celé zariadenie a naformátovať (pomalé)")]
      and rsc_wipe.formatted_text() == "Zariadenie je naformátované."
      and rsc_wipe.done_text("exfat", "Foto", "format") == "Zariadenie je naformátované."
      and rsc_wipe.done_text("exfat", "Foto") == rsc_wipe.done_text("exfat", "Foto", "overwrite") and "Hotovo" in rsc_wipe.done_text("exfat", "Foto"),
      "method: texty (dve voľby, výsledok formátu; výsledok overwrite sa nezmenil)")

# --- snapshot: príkazy pre "overwrite" sú také, aké boli (kópia dnešných hodnôt) ----------------------------
check(rsc_wipe.gdbus_format_argv("sdb") == rsc_wipe.gdbus_format_argv("sdb", "overwrite") == [
    "gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path", "/org/freedesktop/UDisks2/block_devices/sdb",
    "--method", "org.freedesktop.UDisks2.Block.Format", "--timeout", "604800", "dos", "{'erase': <'zero'>}"], "snapshot: gdbus Format pre overwrite nezmenený")
check(rsc_wipe.gdbus_format_argv("sdb", "format") == [
    "gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path", "/org/freedesktop/UDisks2/block_devices/sdb",
    "--method", "org.freedesktop.UDisks2.Block.Format", "--timeout", "600", "dos", "{}"] and "erase" not in " ".join(rsc_wipe.gdbus_format_argv("sdb", "format")),
      "gdbus Format pre format: nová tabuľka dos, žiadne erase")
try:
    rsc_wipe.gdbus_format_argv("sdb", "zero")
    check(False, "gdbus Format: zlý method odmietnutý")
except rsc_wipe.WipeError:
    check(True, "gdbus Format: zlý method odmietnutý")
BODY_SHA = "41929d26e4c0a54d31b4ebee88f4c1c05132feaa4dba1dc8a10141fd747adc82"   # telo skriptu overwrite (po jedinej zmene: zrušené odmietanie HDD)
check(hashlib.sha256(rsc_wipe.WINDOWS_WIPE_BODY.encode()).hexdigest() == BODY_SHA, "snapshot: telo povýšeného skriptu pre overwrite je bajt po bajte to, čo sa overilo")
for key_line in ("    $proc.StandardInput.WriteLine('clean all')\n", "    $proc.StandardInput.WriteLine(\"select disk $Number\")\n",
                 "    try { $verified = Test-ZeroSamples ('\\\\.\\PhysicalDrive' + $Number) ([long]$Size) } catch { $verified = $false }\n",
                 "    if ($dpDetail -notmatch", "    $d2 = Get-Disk -Number $Number\n", "    if (-not $verified) { exit 16 }\n"):
    check(key_line in rsc_wipe.WINDOWS_WIPE_BODY, f"snapshot: overwrite skript má {key_line.strip()[:50]}")
check(rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C"}) == rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C"}, method="overwrite")
      and rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C"}).endswith(rsc_wipe.WINDOWS_WIPE_BODY), "snapshot: windows_script bez method = overwrite")
fscript = rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C"}, method="format")
oscript = rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C"})
check(fscript.split("$ErrorActionPreference")[0] == oscript.split("$ErrorActionPreference")[0] and fscript.endswith(rsc_wipe.WINDOWS_WIPE_BODY_FORMAT),
      "Windows format: rovnaká hlavička, iné je len pevné telo")
fbody = rsc_wipe.WINDOWS_WIPE_BODY_FORMAT
check("WriteLine('clean')" in fbody and "clean all" not in fbody and "WriteLine('clean all')" in rsc_wipe.WINDOWS_WIPE_BODY,
      "Windows format: diskpart robí clean (nie clean all), overwrite clean all")
check("exit 16" not in fbody and "Test-ZeroSamples (" not in fbody and "exit 16" in rsc_wipe.WINDOWS_WIPE_BODY,
      "Windows format: nuly sa neoverujú (po clean ich nie je), overwrite ich overuje")
only_diff = [(a, b) for a, b in zip(rsc_wipe.WINDOWS_WIPE_BODY.splitlines(), fbody.splitlines()) if a != b]
check(len(rsc_wipe.WINDOWS_WIPE_BODY.splitlines()) - len(fbody.splitlines()) == 2 and len(only_diff) >= 1, "Windows format: telo sa líši len v dvoch miestach")
for token in ("Norm $d.SerialNumber", "Norm $d2.UniqueId", "$d2 = Get-Disk", "Test-Path -LiteralPath $StopFile", "detail disk", "exit 19", "exit 10", "exit 11",
              "$OwnLetters.Contains", "IsBoot -ne $false", "$stage = 'post'", "exit 21", "exit 22", "exit 20", "'RAW'", "exit 15", "Initialize-Disk", "New-Partition", "Format-Volume",
              "$PartsExpected", "BusType", "exit 14", "exit 12"):
    check(fbody.count(token) == rsc_wipe.WINDOWS_WIPE_BODY.count(token), f"Windows format: kontrola {token} je rovnaká ako pri overwrite")
check(fbody.count("{") == fbody.count("}") and fbody.count("(") == fbody.count(")"), "Windows format: vyvážené zátvorky (pwsh tu nie je, skript sa nespúšťal)")
check(fbody.index("exit 19") < fbody.index("$d2 = Get-Disk") < fbody.index("$stage = 'post'") < fbody.index("WriteLine('clean')") < fbody.index("'RAW'") < fbody.index("Initialize-Disk"),
      "Windows format: poradie (diskpart ID, opätovná kontrola, post, clean, RAW, nový oddiel) ako pri overwrite")
check(rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C"}, method="format").count("clean all") == 0, "Windows format: v skripte nie je clean all")
for bad_m in ("Format", "", None, "clean"):
    try:
        rsc_wipe.windows_script(dev, "exfat", "Foto", own_letters={"C"}, method=bad_m)
        check(False, f"Windows: windows_script odmietne method {bad_m!r}")
    except rsc_wipe.WipeError:
        check(True, f"Windows: windows_script odmietne method {bad_m!r}")
check(rsc_wipe.mac_wipe_argv("/e", {"id": "disk4"}, "exfat", "Foto", "a" * 64)
      == ["/e", "--wipe-device", "disk4", "exfat", "Foto", "a" * 64]
      == rsc_wipe.mac_wipe_argv("/e", {"id": "disk4"}, "exfat", "Foto", "a" * 64, "overwrite")
      and rsc_wipe.mac_wipe_argv("/e", {"id": "disk4"}, "exfat", "Foto", "a" * 64, "format")
      == ["/e", "--wipe-device", "disk4", "exfat", "Foto", "a" * 64, "--method", "format"], "snapshot: macOS argv pre overwrite nezmenený, format pridá --method format")

# --- macOS: udalosť „waiting“ z jadra (čakanie, kým macOS dokončí zápis po zrušení) sa ukáže ako text bez percent ---
import stat as _stat
import tempfile as _tempfile
# Skripty-jadrá sú shell skripty: na Windowse sa nespustia, tam ostáva len čistá časť (sledovanie zrušenia nižšie).
if sys.platform != "win32":
    with _tempfile.TemporaryDirectory() as _d:
        _engine = os.path.join(_d, "engine")
        with open(_engine, "w") as _f:
            _f.write("#!/bin/sh\nread x\n"
                     "echo '{\"progress\":0.25}'\n"
                     "echo '{\"waiting\":true,\"text\":\"Cakam\"}'\n"
                     "echo '{\"waiting\":false}'\n"
                     "echo '{\"unknown_event\":1}'\n"
                     "echo '{\"done\":true,\"ok\":false,\"cancelled\":true,\"text\":\"Zrusene\"}'\n"
                     "exit 130\n")
        os.chmod(_engine, os.stat(_engine).st_mode | _stat.S_IXUSR)
        _saved_engine = rsc_wipe.ENGINE
        rsc_wipe.ENGINE = _engine
        _events = []
        _cancel = threading.Event()
        _cancel.set()
        try:
            rsc_wipe._wipe_mac({"id": "disk4", "engine_identity": "a" * 64}, "exfat", "Foto", lambda f, t: _events.append((f, t)), _cancel)
            _outcome = None
        except rsc_wipe.WipeCancelled as e:
            _outcome = str(getattr(e, "text", "") or e)
        except Exception as e:  # noqa: BLE001
            _outcome = "other: %r" % (e,)
        finally:
            rsc_wipe.ENGINE = _saved_engine
        check(("Cakam" in [t for f, t in _events] and (None, "Cakam") in _events) and _outcome and "Zrusene" in _outcome
          and _events.index((None, "Cakam")) < len(_events) - 1 and _events[_events.index((None, "Cakam")) + 1][1] != "Cakam",
              f"macOS: udalosť waiting z jadra sa ukáže ako text (neurčitý priebeh) a zrušenie dobehne s pravdivým textom ({_events}, {_outcome})")

    # --- L12: wait_cb – čakanie po zrušení sa oznamuje výslovne (nie podľa textu priebehu) ---
    def _engine_waits(cancelled_first: bool):
        with _tempfile.TemporaryDirectory() as folder:
            engine = os.path.join(folder, "engine")
            with open(engine, "w") as handle:
                handle.write("#!/bin/sh\n"
                             "echo '{\"waiting\":true,\"text\":\"Opakujem, zariadenie je zaneprazdnene\"}'\n"
                             "read x\n"
                             "echo '{\"waiting\":true,\"text\":\"Cakam na macOS\"}'\n"
                             "echo '{\"waiting\":false}'\n"
                             "echo '{\"done\":true,\"ok\":false,\"cancelled\":true,\"text\":\"Zrusene\"}'\n"
                             "exit 130\n")
            os.chmod(engine, os.stat(engine).st_mode | _stat.S_IXUSR)
            saved = rsc_wipe.ENGINE
            rsc_wipe.ENGINE = engine
            cancel, waits, texts = threading.Event(), [], []
            if cancelled_first:
                cancel.set()
            else:   # zrušenie až po prvom texte (pošle sa po ňom): vlákno ho nastaví, keď uvidí prvý text
                def cancel_after_first_text(fraction, text):
                    texts.append(text)
                    if "Opakujem" in text:
                        threading.Timer(0.3, cancel.set).start()   # používateľ zruší až chvíľu po oznámení z opakovania
            try:
                rsc_wipe._wipe_mac({"id": "disk4", "engine_identity": "a" * 64}, "exfat", "Foto",
                                   (lambda f, t: texts.append(t)) if cancelled_first else cancel_after_first_text, cancel,
                                   wait_cb=lambda waiting: waits.append(waiting))
            except rsc_wipe.WipeCancelled:
                pass
            finally:
                rsc_wipe.ENGINE = saved
            return waits, texts


    _waits, _texts = _engine_waits(True)
    check(_waits == [True, True, False] and "Cakam na macOS" in _texts, f"L12: waiting z jadra po zrušení volá wait_cb(True), koniec čakania wait_cb(False) ({_waits})")
    _waits, _texts = _engine_waits(False)
    check("Opakujem, zariadenie je zaneprazdnene" in _texts and "Cakam na macOS" in _texts and _waits == [True, False],
          f"L12: čakanie oznámené PRED zrušením wait_cb(True) nevolá, to po zrušení ho zavolá ({_waits})")
    check(rsc_wipe.wipe.__defaults__ is not None and "wait_cb" in rsc_wipe.wipe.__code__.co_varnames and "hint_mode" in rsc_wipe.wipe.__code__.co_varnames,
          "L12 / L11: wipe() má voliteľné wait_cb a hint_mode (spätne kompatibilné)")

    # --- L11: režim textov o znovunaformátovaní sa posiela výslovne, nezávisí od globálu ani od poradia ---
    check(rsc_wipe.FORMAT_HINT_MODE == "menu", "L11: FORMAT_HINT_MODE ostáva predvolený „menu“")
    for _mode, _needle in (("cli", "rscc wipe-device"), ("tui", "Ponuka (F9)"), ("menu", "Nástroje →")):
        check(_needle in rsc_wipe.how_to_format_again(_mode) and _needle in rsc_wipe.cancelled_text(rsc_wipe.WipeCancelled("after"), "overwrite", _mode)
              and _needle in rsc_wipe.still_running_text(False, False, _mode) and _needle in rsc_wipe.windows_exit_text(17, "overwrite", _mode)
              and _needle in rsc_wipe.warning_text("overwrite", _mode)[-1] and _needle in rsc_wipe.warning_text("format", _mode)[-1],
              f"L11: režim {_mode!r} ide výslovne do všetkých textov")
    rsc_wipe.FORMAT_HINT_MODE = "tui"
    check("rscc wipe-device" in rsc_wipe.cancelled_text(None, "overwrite", "cli") and "Ponuka (F9)" in rsc_wipe.cancelled_text(None),
          "L11: výslovný režim má prednosť pred globálom (ktorý je len predvolený)")
    rsc_wipe.FORMAT_HINT_MODE = "menu"
    _seen = {}
    _real_inner = rsc_wipe._wipe


    def _probe(*args):
        _seen["inside"] = rsc_wipe.how_to_format_again()
        raise rsc_wipe.WipeError(rsc_wipe.still_running_text(False, False))
    rsc_wipe._wipe = _probe
    try:
        try:
            rsc_wipe.wipe({"id": "x"}, "exfat", "A", hint_mode="cli")
        except rsc_wipe.WipeError as problem:
            _seen["error"] = str(problem)
        _other = []
        _t = threading.Thread(target=lambda: _other.append(rsc_wipe.how_to_format_again()))
        _t.start()
        _t.join()
    finally:
        rsc_wipe._wipe = _real_inner
    check("rscc wipe-device" in _seen.get("inside", "") and _seen.get("error", "").endswith(_seen.get("inside", "?")),
          "L11: texty vzniknuté počas wipe(hint_mode='cli') (aj chyby) menujú príkaz")
    check("Nástroje →" in rsc_wipe.how_to_format_again() and "Nástroje →" in _other[0], "L11: po wipe() sa režim vráti a iné vlákno ho nikdy nevidelo")
    rsc_wipe._HINT.mode = "tui"
    try:
        rsc_wipe._probe_ = None
        _seen2 = []
        rsc_wipe._wipe = lambda *a: (_seen2.append(rsc_wipe.how_to_format_again()), "ok")[1]
        rsc_wipe.wipe({"id": "x"}, "exfat", "A", hint_mode="cli")
        rsc_wipe.wipe({"id": "x"}, "exfat", "A")
    finally:
        rsc_wipe._wipe = _real_inner
        rsc_wipe._HINT.mode = None
    check("rscc wipe-device" in _seen2[0] and "Ponuka (F9)" in _seen2[1], "L11: vnorený / bez hint_mode wipe() zdedí režim, výslovný ho prebije a vráti naspäť")
else:
    print("preskočené: skripty jadier sú shell skripty (len POSIX)")


# --- macOS: sledovanie zrušenia – bez aktívneho čakania, druhé „cancel“ (prestať čakať) sa pošle raz a nie skôr ako po 2 s ---
class _FakeStdin:
    def __init__(self):
        self.lines = []
    def write(self, data):
        self.lines.append(data)
    def flush(self):
        pass
class _FakeEngine:
    def __init__(self, ticks_to_live):
        self.stdin = _FakeStdin()
        self.left = ticks_to_live
    def poll(self):
        self.left -= 1
        return None if self.left > 0 else 0
_clock = [0.0]
def _fake_sleep(seconds):
    _clock[0] += seconds
_c, _s = threading.Event(), threading.Event()
_c.set()
_eng = _FakeEngine(400)
_stats = {}
rsc_wipe._watch_engine(_eng, _c, _s, tick=0.2, sleep=_fake_sleep, now=lambda: _clock[0], stats=_stats)
check(_eng.stdin.lines == [b"cancel\n"] and _stats["ticks"] == 399 and abs(_clock[0] - 398 * 0.2) < 1e-6,
      f"macOS watch: po zrušení sa spí medzi kontrolami (každá iterácia spí), prvé cancel raz ({_eng.stdin.lines}, {_stats}, {_clock[0]})")
_clock[0] = 0.0
_s.set()
_eng = _FakeEngine(100)   # 100 iterácií x 0,2 s = 20 s
rsc_wipe._watch_engine(_eng, _c, _s, tick=0.2, sleep=_fake_sleep, now=lambda: _clock[0])
check(_eng.stdin.lines == [b"cancel\n", b"cancel\n"], f"macOS watch: druhé cancel (prestať čakať) sa pošle práve raz ({_eng.stdin.lines})")
_clock[0] = 0.0
_eng = _FakeEngine(8)   # 8 x 0,2 s = 1,6 s < 2,1 s: druhé cancel je ešte priskoro
rsc_wipe._watch_engine(_eng, _c, _s, tick=0.2, sleep=_fake_sleep, now=lambda: _clock[0])
check(_eng.stdin.lines == [b"cancel\n"], f"macOS watch: druhé cancel skôr než o 2 s sa neposiela ({_eng.stdin.lines})")
_eng = _FakeEngine(100)
rsc_wipe._watch_engine(_eng, threading.Event(), _s, tick=0.01, sleep=_fake_sleep, now=lambda: _clock[0])
check(_eng.stdin.lines == [], "macOS watch: bez zrušenia sa nič nepošle (ani druhé cancel)")
_clock[0] = 0.0
_eng = _FakeEngine(100)
rsc_wipe._watch_engine(_eng, _c, None, tick=0.2, sleep=_fake_sleep, now=lambda: _clock[0])
check(_eng.stdin.lines == [b"cancel\n"], "macOS watch: bez stop_wait_event zostáva pôvodné správanie (jedno cancel)")

# --- AKO znova naformátovať: jedna spoločná veta za každým textom „nepoužiteľné“, nikde inde -------------------
_menu_hint = rsc_wipe.how_to_format_again()
_cli_hint = rsc_wipe.how_to_format_again("cli")
_tui_hint = rsc_wipe.how_to_format_again("tui")
check(_menu_hint == "Zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete: Nástroje → Vymazať USB kľúč, kartu alebo externý disk… → Len naformátovať (rýchle)."
      and _cli_hint == "Zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete: rscc wipe-device ZARIADENIE --method format."
      and "Ponuka (F9) → Vymazať USB kľúč, kartu alebo externý disk… → Len naformátovať (rýchle)" in _tui_hint, f"AKO naformátovať: tri znenia vety ({_menu_hint} | {_cli_hint} | {_tui_hint})")
_affected = {
    "cancel after": rsc_wipe.cancelled_text(rsc_wipe.WipeCancelled("after")),
    "cancel unsure overwrite": rsc_wipe.cancelled_text(rsc_wipe.WipeCancelled("unsure")),
    "cancel unsure format": rsc_wipe.cancelled_text(rsc_wipe.WipeCancelled("unsure"), rsc_wipe.METHOD_FORMAT),
    "warning format": rsc_wipe.warning_text(rsc_wipe.METHOD_FORMAT)[-1],
    "warning overwrite": rsc_wipe.warning_text(rsc_wipe.METHOD_OVERWRITE)[-1],
    **{f"win {c}{'q' if q else ''}": rsc_wipe.windows_exit_text(c, rsc_wipe.METHOD_FORMAT if q else rsc_wipe.METHOD_OVERWRITE)
       for c in (12, 15, 16, 17, rsc_wipe.STATE_UNKNOWN) for q in (False, True)},
    **{f"linux {u}{q}": rsc_wipe.still_running_text(q, u) for u in (False, True) for q in (False, True)},
}
check(all(text.endswith(_menu_hint) and text != _menu_hint for text in _affected.values()),
      "AKO naformátovať: každý text „nepoužiteľné / nenaformátované“ končí tou istou vetou: " + ", ".join(k for k, v in _affected.items() if not v.endswith(_menu_hint)))
check(all(text.count("nenaformátujete") == 1 and "naformátujte " not in text and "Naformátujte" not in text for text in _affected.values()),
      "AKO naformátovať: žiadny starý dvojitý koniec („…naformátujte ho znova“)")
check(all(rsc_wipe.windows_exit_text(c).count("Nástroje") == 0 for c in (10, 11, 13, 14, 19, rsc_wipe.LAUNCH_FAILED))
      and "Nástroje" not in rsc_wipe.cancelled_text(rsc_wipe.WipeCancelled("before")) and "Nástroje" not in rsc_wipe.windows_exit_text(22),
      "AKO naformátovať: tam, kde sa zariadenia nič nestalo, veta nie je")
rsc_wipe.FORMAT_HINT_MODE = "cli"
check(rsc_wipe.windows_exit_text(17).endswith(_cli_hint) and rsc_wipe.cancelled_text(None).endswith(_cli_hint) and "Nástroje" not in rsc_wipe.warning_text()[-1],
      "AKO naformátovať: v režime rscc sa namiesto menu menuje príkaz")
rsc_wipe.FORMAT_HINT_MODE = "menu"
_text_mac = rsc_wipe.WipeCancelled("after", "text z jadra macOS")
check(rsc_wipe.cancelled_text(_text_mac) == "text z jadra macOS", "AKO naformátovať: text z jadra macOS sa nemení (už obsahuje vetu)")
# is_wait_text: len na macOS a len iné než bežné texty priebehu
_saved_mac = rsc_wipe.ON_MAC
try:
    rsc_wipe.ON_MAC = False
    check(not rsc_wipe.is_wait_text("Čakám na macOS…"), "Prestať čakať: mimo macOS sa nikdy neponúka")
    rsc_wipe.ON_MAC = True
    check(rsc_wipe.is_wait_text("Čakám na macOS…") and not any(rsc_wipe.is_wait_text(t) for t in
          ("", "Hotovo", "Rušenie…", "Prepisujem celé zariadenie nulami…", "Vytváram oddiel a formátujem…")),
          "Prestať čakať: na macOS len oznámenie čakania, nie bežné texty priebehu")
finally:
    rsc_wipe.ON_MAC = _saved_mac

# --- wipe() s predstieraným prostredím: validácia a priebeh Linux / Windows / macOS ---------------------------
saved_m = (rsc_wipe.recheck, rsc_wipe.ON_WINDOWS, rsc_wipe.ON_MAC, rsc_wipe.sys.platform)
try:
    rsc_wipe.ON_MAC = False
    rsc_wipe.ON_WINDOWS = False
    rsc_wipe.sys.platform = "linux"
    sdb = found["sdb"]
    emptied = dict(sdb, partitions=[], ptuuid="NOVY-PODPIS")
    # neplatný method = odmietnutie pred akoukoľvek činnosťou
    for bad_m in ("Format", "", None, "fast", 0):
        calls.clear()
        done_text, problem = run_linux(sdb, [sdb, sdb, emptied], method=bad_m) if bad_m else (None, None)
        if bad_m:
            check(isinstance(problem, rsc_wipe.WipeError) and not calls and "spôsob" in str(problem), f"wipe: method {bad_m!r} = odmietnuté bez činnosti")
    # Linux format: žiadne erase, žiadny dlhý priebeh, rovnaké kontroly
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], method="format")
    pop = [c[1] for c in calls if c[0] == "popen"]
    check(problem is None and done_text == "Zariadenie je naformátované." and created(calls), f"wipe Linux format: hotovo a oddiel vytvorený ({problem})")
    check(pop == [rsc_wipe.gdbus_format_argv("sdb", "format")] and "zero" not in " ".join(pop[0]) and "erase" not in " ".join(pop[0]),
          "wipe Linux format: Block.Format bez erase")
    order_f = [("popen" if c[0] == "popen" else c[1][-1]) for c in calls]
    check(order_f.index("Serial") < order_f.index("popen"), "wipe Linux format: kontrola sériového čísla jednotky pred zápisom")
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied])
    pop = [c[1] for c in calls if c[0] == "popen"]
    check(problem is None and pop == [rsc_wipe.gdbus_format_argv("sdb")] and "{'erase': <'zero'>}" in pop[0] and "Hotovo" in done_text,
          "wipe Linux overwrite (predvolené): Block.Format s erase zero a pôvodná správa")
    seen_steps: list = []
    state = {"job": True, "cancel_ends": True}
    class SlowProcess(FakeProcess):
        polls = 0
        def poll(self):
            SlowProcess.polls += 1
            return None if SlowProcess.polls < 3 else 0
    calls.clear()
    saved_pr = rsc_wipe.wipe
    SlowProcess.polls = 0
    steps_f: list = []
    def run_with_steps(method):
        calls.clear()
        fresh = [sdb, sdb, emptied]
        def fake_run3(argv, capture_output=True, text=True, timeout=None, **_kw):
            out = ""
            if argv[:2] == ["gdbus", "introspect"]:
                out = "node /org/freedesktop/UDisks2/jobs/7 {\n}\n" if SlowProcess.polls < 3 else ""
            elif argv[-1] == "Drive":
                out = "(<objectpath '/org/freedesktop/UDisks2/drives/D'>,)"
            elif argv[-1] == "Serial":
                out = "(<'SER'>,)"
            elif "org.freedesktop.DBus.Properties.GetAll" in argv:
                out = "({'Progress': <0.5>, 'ProgressValid': <true>, 'Objects': <[objectpath '/org/freedesktop/UDisks2/block_devices/sdb']>},)"
            elif argv[-1] == "Version" or "CreatePartitionAndFormat" in " ".join(argv):
                out = "(objectpath '/org/freedesktop/UDisks2/block_devices/sdb1',)"
            return subprocess.CompletedProcess(argv, 0, out, "")
        saved_inner = (subprocess.run, subprocess.Popen, rsc_wipe.shutil.which, rsc_wipe.recheck, rsc_wipe.time.sleep)
        subprocess.run, subprocess.Popen = fake_run3, SlowProcess
        rsc_wipe.shutil.which = lambda _n: "/usr/bin/gdbus"
        rsc_wipe.recheck = lambda d: fresh.pop(0) if fresh else None
        rsc_wipe.time.sleep = lambda _s: None
        SlowProcess.polls = 0
        got_steps: list = []
        try:
            rsc_wipe.wipe(sdb, "exfat", "Foto", lambda f, t: got_steps.append((f, t)), None, method)
        finally:
            subprocess.run, subprocess.Popen, rsc_wipe.shutil.which, rsc_wipe.recheck, rsc_wipe.time.sleep = saved_inner
        return got_steps
    st_f = run_with_steps("format")
    st_o = run_with_steps("overwrite")
    check(all(t != "Prepisujem celé zariadenie nulami…" for _f, t in st_f) and all(f in (None, 1.0) for f, _t in st_f),
          f"wipe Linux format: priebeh bez fázy prepisovania a bez zlomkov ({st_f})")
    check(any(t == "Prepisujem celé zariadenie nulami…" and f == 0.5 for f, t in st_o) and st_o[0] == (None, "Odpájam oddiely…"),
          "wipe Linux overwrite: priebeh prepisovania sa hlási ako doteraz")
    # rovnaké kontroly identity: zmena pred Block.Format, po ňom, zrušenie, chyby
    for what, other in (("iné sériové číslo", dict(sdb, serial="INY")), ("iný model", dict(sdb, model="Iny")), ("iné oddiely", dict(sdb, partitions=[])), ("zmizlo", None)):
        done_text, problem = run_linux(sdb, [sdb, other, emptied], method="format")
        check(isinstance(problem, rsc_wipe.WipeError) and "Nič sa nezmazalo" in str(problem) and not any(c[0] == "popen" for c in calls) and not created(calls),
              f"wipe Linux format: pred zápisom {what} = chyba, nič sa nespustilo")
    done_text, problem = run_linux(sdb, [dict(sdb, serial="INY")], method="format")
    check(isinstance(problem, rsc_wipe.WipeError) and "medzitým" in str(problem) and not calls, "wipe Linux format: zmena hneď na začiatku = chyba bez príkazov")
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], job_state={"job": False, "cancel_ends": True, "drive_serial": "INE"}, method="format")
    check(isinstance(problem, rsc_wipe.WipeError) and not any(c[0] == "popen" for c in calls), "wipe Linux format: iné sériové číslo jednotky v UDisks2 = nič sa nespustilo")
    for what, other in (("iné sériové číslo", dict(emptied, serial="INY")), ("zmizlo", None)):
        done_text, problem = run_linux(sdb, [sdb, sdb, other], method="format")
        check(isinstance(problem, rsc_wipe.WipeError) and "nový oddiel sa nevytvoril" in str(problem) and not created(calls),
              f"wipe Linux format: po Block.Format {what} = chyba, CreatePartitionAndFormat sa nespustil")
    event = threading.Event()
    event.set()
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], event, method="format")
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "before" and not any(c[0] == "popen" for c in calls),
          "wipe Linux format: zrušenie pred zápisom = nič sa nezmazalo")
    event_late = threading.Event()
    state = {"job": True, "cancel_ends": True}
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], event_late, state, LateCancel, wait=5, method="format")
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "after" and state.get("cancel_sent") and not created(calls),
          "wipe Linux format: zrušenie počas Block.Format = zastavené, oddiel sa nevytvoril")
    event_late = threading.Event()
    state = {"job": True, "cancel_ends": False}
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], event_late, state, LateCancel, wait=3, method="format")
    check(isinstance(problem, rsc_wipe.WipeCancelled) and problem.stage == "unsure", "wipe Linux format: úloha po zrušení nezmizla = nepotvrdené")
    state = {"job": False, "cancel_ends": True, "introspect_fail": True}
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], job_state=state, method="format")
    check(isinstance(problem, rsc_wipe.WipeError) and not created(calls), "wipe Linux format: neznámy stav úloh = CreatePartitionAndFormat sa nespustí")
    class FailProcess(FakeProcess):
        returncode = 1
        def communicate(self):
            return "", "Error: busy"
    done_text, problem = run_linux(sdb, [sdb, sdb, emptied], popen_cls=FailProcess, method="format")
    check(isinstance(problem, rsc_wipe.WipeError) and not created(calls) and "busy" in str(problem), "wipe Linux format: chyba Block.Format = chyba, oddiel sa nevytvoril")

    # Windows
    rsc_wipe.ON_WINDOWS = True
    rsc_wipe.sys.platform = "win32"
    rsc_wipe.recheck = lambda d: dict(d)
    elevated2: list = []
    ticks: list = []
    made2: list = []
    saved_w = (rsc_wipe._run_elevated, rsc_wipe.tempfile.mkdtemp, getattr(rsc_wipe, "open", None), rsc_wipe.os.path.exists, rsc_wipe.shutil.rmtree)
    rsc_wipe.tempfile.mkdtemp = lambda prefix="": "C:\\Users\\Anna\\AppData\\Local\\Temp\\" + prefix + "abc"
    rsc_wipe.open = lambda path, mode="r": made2.append((path, mode)) or io.StringIO()
    rsc_wipe.os.path.exists = lambda path: path in [m[0] for m in made2]
    rsc_wipe.shutil.rmtree = lambda path, ignore_errors=False: None
    stop_path2 = "C:\\Users\\Anna\\AppData\\Local\\Temp\\rscwipeabc\\stop"
    try:
        def elevated_ok(argv, tick):
            elevated2.append(argv)
            tick()
            return 0
        rsc_wipe._run_elevated = elevated_ok
        wsteps_f: list = []
        message = rsc_wipe.wipe(wfound["1"], "exfat", "Foto", lambda f, t: wsteps_f.append((f, t)), None, "format")
        check(message == "Zariadenie je naformátované." and len(elevated2) == 1
              and base64.b64decode(elevated2[0][-1]).decode("utf-16-le") == rsc_wipe.windows_script(wfound["1"], "exfat", "Foto", stop_file=stop_path2, method="format"),
              "wipe Windows format: jedno povýšenie so skriptom pre format")
        check(all(f is None or f == 1.0 for f, _t in wsteps_f) and not any("Prepisujem" in t for _f, t in wsteps_f),
              f"wipe Windows format: žiadny časový odhad ani text o prepisovaní ({wsteps_f})")
        elevated2.clear()
        wsteps_o: list = []
        message = rsc_wipe.wipe(wfound["1"], "exfat", "Foto", lambda f, t: wsteps_o.append((f, t)))
        check("Hotovo" in message and base64.b64decode(elevated2[0][-1]).decode("utf-16-le") == rsc_wipe.windows_script(wfound["1"], "exfat", "Foto", stop_file=stop_path2)
              and "clean all" in base64.b64decode(elevated2[0][-1]).decode("utf-16-le") and any(isinstance(f, float) and f < 1.0 for f, _t in wsteps_o),
              "wipe Windows overwrite (predvolené): clean all a časový odhad ako doteraz")
        for bad_m in ("Format", "", "x"):
            before_n = len(elevated2)
            try:
                rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, None, bad_m)
                check(False, f"wipe Windows: method {bad_m!r} odmietnutý")
            except rsc_wipe.WipeError:
                check(len(elevated2) == before_n, f"wipe Windows: method {bad_m!r} odmietnutý bez povýšenia")
        # rovnaké kódy ako pri overwrite
        for code, expect in ((10, "medzitým"), (11, "už nie je vhodné"), (19, "diskparte"), (13, "Nič sa nezmazalo"), (18, "Nič sa nezmazalo"), (14, "32 GB"), (12, "diskpart")):
            rsc_wipe._run_elevated = lambda argv, tick, code=code: code
            try:
                rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, None, "format")
                check(False, f"wipe Windows format: kód {code} je chyba")
            except rsc_wipe.WipeError as problem:
                check(expect in str(problem) and "Hotovo" not in str(problem) and "naformátované" not in str(problem), f"wipe Windows format: kód {code} = chyba ({str(problem)[:50]})")
        rsc_wipe._run_elevated = lambda argv, tick: None
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, None, "format")
            check(False, "wipe Windows format: UAC odmietnuté")
        except rsc_wipe.WipeError as problem:
            check("Nič sa nezmazalo" in str(problem), "wipe Windows format: odmietnuté UAC = nič sa nezmazalo")
        ev = threading.Event()
        ev.set()
        n0 = len(elevated2)
        rsc_wipe._run_elevated = lambda argv, tick: elevated2.append("zle") or 0
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, ev, "format")
            check(False, "wipe Windows format: zrušenie pred UAC")
        except rsc_wipe.WipeCancelled as problem:
            check(problem.stage == "before" and len(elevated2) == n0, "wipe Windows format: zrušenie pred UAC nič nespustí")
        for exit_code, stage in ((21, "after"), (22, "before")):
            made2.clear()
            ev = threading.Event()
            def fake_el(argv, tick, exit_code=exit_code, ev=ev):
                ev.set()
                tick()
                tick()
                return exit_code
            rsc_wipe._run_elevated = fake_el
            try:
                rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, ev, "format")
                check(False, f"wipe Windows format: kód {exit_code} = zrušené")
            except rsc_wipe.WipeCancelled as problem:
                check(problem.stage == stage and len(made2) == 1 and made2[0][1] == "x", f"wipe Windows format: kód {exit_code} = zrušené ({stage}), zastavovací súbor sa vytvoril raz")
        ev = threading.Event()
        rsc_wipe._run_elevated = lambda argv, tick: (ev.set(), tick(), rsc_wipe.STATE_UNKNOWN)[2]
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, ev, "format")
            check(False, "wipe Windows format: zrušenie a neznámy stav")
        except rsc_wipe.WipeCancelled as problem:
            check(problem.stage == "unsure", "wipe Windows format: zrušenie a kód 20 = nepotvrdené")
    finally:
        rsc_wipe._run_elevated, rsc_wipe.tempfile.mkdtemp, saved_open2, rsc_wipe.os.path.exists, rsc_wipe.shutil.rmtree = saved_w
        if saved_open2 is None:
            del rsc_wipe.open
        else:
            rsc_wipe.open = saved_open2

    # macOS: jadro appky dostane slovo format len pri spôsobe format
    rsc_wipe.ON_WINDOWS = False
    rsc_wipe.ON_MAC = True
    rsc_wipe.sys.platform = "darwin"
    mdev = rsc_wipe.parse_mac(json.dumps({"devices": [{"id": "disk4", "media": "SanDisk", "bus": "USB", "size": 32000000000, "serial": "AB12",
                                                       "identity": "a" * 64, "partitions": []}]}))[0]
    argvs: list = []

    class FakeMacProc:
        def __init__(self, argv, **_kw):
            argvs.append(argv)
            self.stdout = iter([b'{"progress": 0.4}\n', b'{"done": true, "ok": true}\n'])
            self.stdin = None
            self.returncode = 0

        def poll(self):
            return 0

        def wait(self):
            return 0
    saved_mac = (subprocess.Popen, rsc_wipe._mac_engine)
    subprocess.Popen, rsc_wipe._mac_engine = FakeMacProc, lambda: "/E"
    try:
        msteps: list = []
        mac_msg = rsc_wipe.wipe(mdev, "exfat", "Foto", lambda f, t: msteps.append((f, t)), None, "format")
        check(argvs[-1] == ["/E", "--wipe-device", "disk4", "exfat", "Foto", "a" * 64, "--method", "format"] and mac_msg == "Zariadenie je naformátované."
              and all(f is None or f == 1.0 for f, _t in msteps) and not any("Prepisujem" in t for _f, t in msteps), f"wipe macOS format: argv a priebeh ({argvs[-1]})")
        mac_msg = rsc_wipe.wipe(mdev, "exfat", "Foto", lambda f, t: msteps.append((f, t)))
        check(argvs[-1] == ["/E", "--wipe-device", "disk4", "exfat", "Foto", "a" * 64] and "Hotovo" in mac_msg, "wipe macOS overwrite (predvolené): argv ako doteraz")
        n_mac = len(argvs)
        try:
            rsc_wipe.wipe(mdev, "exfat", "Foto", None, None, "Format")
            check(False, "wipe macOS: zlý method odmietnutý")
        except rsc_wipe.WipeError:
            check(len(argvs) == n_mac, "wipe macOS: zlý method odmietnutý bez spustenia jadra")
    finally:
        subprocess.Popen, rsc_wipe._mac_engine = saved_mac
finally:
    rsc_wipe.recheck, rsc_wipe.ON_WINDOWS, rsc_wipe.ON_MAC, rsc_wipe.sys.platform = saved_m

# --- oprávnenosť: tabuľka (rovnaká pre oba spôsoby – výber zariadení nezávisí od spôsobu) ------------------
TB2 = 2000398934016   # skutočný „2 TB“ disk
elig = parsed(
    disk("sdua", 16 * GB, serial="STICK"),
    disk("sdub", 64 * GB, tran=None, rm=False, hotplug=False, serial="SDC", children=[]),   # mmcblk nižšie samostatne
    disk("sduc", TB2, rm=False, hotplug=False, rota=True, serial="HDD2T", children=[part("sduc1", TB2, ["/media/u/Backup"], "Backup", "ntfs")]),
    disk("sdud", 1000 * GB, rm=False, hotplug=False, rota=False, serial="SSDX"),
    disk("nvme0n1", 1000 * GB, tran="nvme", rm=False, hotplug=False, rota=False),
    disk("sdue", 1000 * GB, tran="sata", rm=False, hotplug=False, rota=True),
    disk("sduf", 32 * GB, serial="LIVE", children=[part("sduf1", 32 * GB, ["/run/live/medium"], fstype="iso9660")]),
    disk("sdug", TB2, rota=True, serial="EXTSYS", children=[part("sdug1", TB2, ["/"], fstype="ext4")]),
    disk("sduh", 4 * 10**12, rota=True, serial="HDD4T"),
    disk("sdui", TB2, rota=True, serial="MDM", children=[part("sdui1", TB2, [None], fstype="linux_raid_member", majmin="8:129")]),
    disk("sduj", TB2, rota=True, serial="LVMM", children=[part("sduj1", TB2, [None], fstype="LVM2_member")]),
    sd_types={"mmcblk9": "SD"}, context={"mountinfo": [], "swaps": [], "refs": [], "loops": [], "md": [], "unreadable": []})
got_e, why_e = elig
check({"sdua", "sduc", "sdud"} <= set(got_e) and got_e["sduc"]["bus"] == "USB" and got_e["sduc"]["big"],
      f"eligibilita Linux: USB kľúč, USB HDD 2 TB (ROTA=1, rm=0) a USB SSD sú prijaté ({sorted(got_e)})")
check("/dev/nvme0n1" in why_e and "/dev/sdue" in why_e and "/dev/sdub" in why_e, "eligibilita Linux: interný NVMe a SATA (aj bez USB) odmietnuté")
check("/dev/sduf" in why_e and "live" in why_e["/dev/sduf"] and "/dev/sdug" in why_e and "system" in why_e["/dev/sdug"],
      "eligibilita Linux: živé médium a systémový disk na USB odmietnuté")
check("/dev/sduh" in why_e and "2 TiB" in why_e["/dev/sduh"], "eligibilita Linux: 4 TB nad limitom MBR odmietnutý")
got_sd, why_sd = parsed(disk("mmcblk9", 64 * GB, tran=None, rm=False, hotplug=False, serial="0x1"), sd_types={"mmcblk9": "SD"})
check("mmcblk9" in got_sd, "eligibilita Linux: SD karta prijatá")
# md / LVM / btrfs, ktoré sa používajú
raid_child = {"name": "md0", "path": "/dev/md0", "type": "raid1", "size": TB2, "mountpoints": [None], "label": None, "fstype": None, "uuid": None, "partuuid": None}
lvm_child = {"name": "vg-data", "path": "/dev/mapper/vg-data", "type": "lvm", "size": TB2, "mountpoints": ["/mnt/data"], "label": None, "fstype": "ext4", "uuid": "L1", "partuuid": None}
lvm_idle = dict(lvm_child, mountpoints=[None], name="vg-idle")
for what, kids in (("člen aktívneho md poľa (lsblk ho ukáže ako raid)", [dict(part("sdva1", TB2, [None], fstype="linux_raid_member"), children=[raid_child])]),
                   ("člen aktívneho LVM so zapojeným zväzkom", [dict(part("sdva1", TB2, [None], fstype="LVM2_member"), children=[lvm_child])]),
                   ("člen aktívneho LVM aj bez pripojenia", [dict(part("sdva1", TB2, [None], fstype="LVM2_member"), children=[lvm_idle])])):
    got_x, why_x = parsed(disk("sdva", TB2, rota=True, serial="X", children=kids))
    check("sdva" not in got_x and "/dev/sdva" in why_x, f"eligibilita Linux: {what} odmietnutý ({why_x.get('/dev/sdva', '')[:60]})")
got_x, why_x = parsed(disk("sdva", TB2, rota=True, serial="X", children=[dict(part("sdva1", TB2, [None], fstype="LVM2_member"))]))
check("sdva" in got_x, "eligibilita Linux: LVM člen bez aktívneho zväzku (nič sa nepoužíva) prejde")
got_x, why_x = parsed(disk("sdvb", TB2, rota=True, serial="B1", children=[part("sdvb1", TB2, [None], fstype="btrfs", uuid="BTRFS-1")]),
                      disk("sdvc", TB2, rota=True, serial="B2", children=[part("sdvc1", TB2, [None], fstype="btrfs", uuid="BTRFS-1")]),
                      disk("sdvd", TB2, rota=True, serial="B3", children=[part("sdvd1", TB2, [None], fstype="btrfs", uuid="BTRFS-3")]))
check(set(got_x) == {"sdvd"} and "multi-device" in why_x["/dev/sdvb"] and "multi-device" in why_x["/dev/sdvc"], "eligibilita Linux: člen viaczariadeniového btrfs (rovnaké UUID na dvoch diskoch) odmietnutý, samostatný btrfs prejde")
md_ctx2 = {"md": [{"name": "md5", "slaves": ["sdve1"], "majmin": "9:5"}], "mountinfo": [("9:5", "/data")], "swaps": [], "loops": [], "refs": [], "unreadable": []}
got_x, why_x = parsed(disk("sdve", TB2, rota=True, serial="MD", children=[part("sdve1", TB2, [None], fstype="linux_raid_member", majmin="8:65")]), context=md_ctx2)
check("sdve" not in got_x and "md RAID" in why_x["/dev/sdve"], "eligibilita Linux: člen pripojeného md poľa (podľa /sys) odmietnutý aj bez podstromu v lsblk")
got_x, why_x = parsed(disk("sdvf", TB2, rota=True, serial="S", children=[part("sdvf1", TB2, ["[SWAP]"], fstype="swap")]))
check("sdvf" not in got_x, "eligibilita Linux: USB disk so swapom odmietnutý")
check(rsc_wipe.parse_lsblk(lsblk_of(disk("sdvg", TB2, rota=True)), context={"unreadable": ["/proc/swaps"]}) == [], "eligibilita Linux: nečitateľný /proc = nič sa nenaponúka (aj pre veľký disk)")

# Windows
def wnode(number, bus, size, **kw):
    return wdisk(number, bus, size, **kw)
wsys_part = [{"PartitionNumber": 1, "DriveLetter": "C", "Size": 100 * GB, "Label": "", "FileSystem": "NTFS"}]
wget, wwhy = wparsed(
    wnode(60, "USB", 16 * GB, serial="STICK"),
    wnode(61, "SD", 64 * GB, serial="SDC"),
    wnode(62, "USB", TB2, serial="HDD2T", media="HDD", removable="Fixed hard disk media",
          partitions=[{"PartitionNumber": 1, "DriveLetter": "F", "Size": TB2 - GB, "Label": "Zaloha", "FileSystem": "NTFS"}]),
    wnode(63, "USB", 1000 * GB, serial="SSDX", media="SSD", removable="Fixed hard disk media"),
    wnode(64, "NVMe", 1000 * GB, serial="NV", media="SSD", removable="Fixed hard disk media"),
    wnode(65, "SATA", 1000 * GB, serial="SA", media="HDD", removable="Fixed hard disk media"),
    wnode(66, "USB", 64 * GB, serial="WINUSB", boot=True, system=True, partitions=wsys_part),
    wnode(67, "USB", 64 * GB, serial="SYSONLY", system=True),
    wnode(68, "USB", 64 * GB, serial="BOOTONLY", boot=True),
    wnode(69, "USB", 4 * 10**12, serial="HDD4T", media="HDD", removable="Fixed hard disk media"),
    wnode(70, "USB", 64 * GB, serial="PAGE", partitions=[{"PartitionNumber": 1, "DriveLetter": "P", "Size": 60 * GB, "Label": "", "FileSystem": "NTFS"}]),
    wnode(71, "USB", 64 * GB, serial="RO", ro=True),
    wnode(72, "iSCSI", TB2, serial="ISC", media="HDD"),
    own_letters={"P:"})
check({"60", "61", "62", "63"} == set(wget) and wget["62"]["bus"] == "USB" and wget["62"]["big"],
      f"eligibilita Windows: USB kľúč, SD, USB HDD 2 TB (MediaType HDD) a USB SSD sú prijaté ({sorted(wget)})")
check(all(x in wwhy for x in ("\\\\.\\PhysicalDrive64", "\\\\.\\PhysicalDrive65", "\\\\.\\PhysicalDrive72")), "eligibilita Windows: interný NVMe, SATA a iSCSI odmietnuté")
check(all(x in wwhy for x in ("\\\\.\\PhysicalDrive66", "\\\\.\\PhysicalDrive67", "\\\\.\\PhysicalDrive68")) and "boot or system" in wwhy["\\\\.\\PhysicalDrive66"],
      "eligibilita Windows: USB disk, z ktorého beží systém (IsBoot/IsSystem), odmietnutý")
check("page file" in wwhy["\\\\.\\PhysicalDrive70"] and "2 TiB" in wwhy["\\\\.\\PhysicalDrive69"] and "read-only" in wwhy["\\\\.\\PhysicalDrive71"],
      "eligibilita Windows: disk so stránkovacím súborom (písmeno vlastných jednotiek), nad 2 TiB a len na čítanie odmietnuté")
# stránkovací súbor z registra
check(rsc_wipe.parse_pagefile_letters(["D:\\pagefile.sys 0 0", "?:\\pagefile.sys", "e:/swap.sys 1 1", ""]) == {"D", "E"}, "Windows: písmená stránkovacieho súboru z PagingFiles")
for odd in ("bad", "\\\\?\\Volume{1234}\\pagefile.sys 0 0", "pagefile.sys", "\\??\\C:\\pagefile.sys"):
    try:
        rsc_wipe.parse_pagefile_letters(["D:\\pagefile.sys 0 0", odd])
        check(False, f"Windows: neznáma podoba stránkovacieho súboru ({odd!r}) = fail closed")
    except rsc_wipe.WipeError:
        check(True, f"Windows: neznáma podoba stránkovacieho súboru ({odd!r}) = fail closed")
# offline disk, dynamický disk a Storage Spaces
LDM = {"PartitionNumber": 1, "DriveLetter": "", "Size": 15 * GB, "Label": "", "FileSystem": "", "GptType": "{af9b60a0-1431-4f62-bc68-3311714a69ad}", "Type": "LDM Data", "MbrType": ""}
wgot2: list = []
wgot = {d["number"] for d in rsc_wipe.parse_windows(json.dumps([
    wdisk(80, 7, 16 * GB, partitions=[]),
    wdisk(81, 7, 16 * GB, partitions=[], offline=True),
    dict(wdisk(82, 7, 16 * GB, partitions=[]), IsOffline=None),
    {k: v for k, v in wdisk(83, 7, 16 * GB, partitions=[]).items() if k != "IsOffline"},
    wdisk(84, 7, 16 * GB, partitions=[LDM]),
    wdisk(85, 7, 16 * GB, partitions=[dict(LDM, GptType="{E75CAF8F-F680-4CEE-AFA3-B001E56EFC2D}", Type="Unknown")]),
    wdisk(86, 7, 16 * GB, partitions=[dict(LDM, GptType="", MbrType="66", Type="")]),
    wdisk(87, 7, 16 * GB, partitions=[dict(LDM, GptType="{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}", Type="Basic", MbrType="")]),
]), refused=wgot2)}
wwhy2 = dict(wgot2)
check(wgot == {80, 87} and all("PhysicalDrive" + str(n) in "".join(wwhy2) for n in (81, 82, 83, 84, 85, 86)),
      f"Windows: offline (aj neznámy stav), dynamický disk a Storage Spaces sa neponúknu ({sorted(wgot)})")
check("IsOffline=$d.IsOffline" in rsc_wipe.WINDOWS_LIST_SCRIPT and "GptType=[string]$p.GptType" in rsc_wipe.WINDOWS_LIST_SCRIPT, "Windows: výpis pýta IsOffline a typy oddielov")


class _Key:
    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False


class FakeWinreg:
    HKEY_LOCAL_MACHINE = 1

    def __init__(self, value=None, open_error=None, query_error=None):
        self.value, self.open_error, self.query_error = value, open_error, query_error

    def OpenKey(self, *a):  # noqa: N802
        if self.open_error:
            raise self.open_error
        return _Key()

    def QueryValueEx(self, key, name):  # noqa: N802
        if self.query_error:
            raise self.query_error
        return self.value, 7


src_ns = {"_windows_pagefile_letters": REAL_PAGEFILE_LETTERS}
saved_winreg = sys.modules.get("winreg")
try:
    for what, fake, expected in (("strana ukazuje D:", FakeWinreg(["D:\\pagefile.sys 0 0"]), {"D"}), ("hodnota chýba", FakeWinreg(query_error=FileNotFoundError()), set()),
                                 ("kľúč chýba", FakeWinreg(open_error=FileNotFoundError()), set()), ("systémom spravovaný ?:", FakeWinreg(["?:\\pagefile.sys"]), set()),
                                 ("textová hodnota", FakeWinreg("E:\\pagefile.sys 1 2"), {"E"})):
        sys.modules["winreg"] = fake
        check(src_ns["_windows_pagefile_letters"]() == expected, f"Windows: stránkovací súbor z registra – {what}")
    for what, fake in (("prístup odmietnutý", FakeWinreg(open_error=PermissionError())), ("iná chyba čítania", FakeWinreg(query_error=OSError("x")))):
        sys.modules["winreg"] = fake
        try:
            src_ns["_windows_pagefile_letters"]()
            check(False, f"Windows: {what} pri čítaní stránkovacieho súboru = fail closed")
        except rsc_wipe.WipeError:
            check(True, f"Windows: {what} pri čítaní stránkovacieho súboru = fail closed")
finally:
    if saved_winreg is None:
        sys.modules.pop("winreg", None)
    else:
        sys.modules["winreg"] = saved_winreg
# výpis na Windowse: nečitateľný stránkovací súbor = nič sa neponúka
saved_ld = (rsc_wipe.ON_WINDOWS, rsc_wipe.subprocess.run, rsc_wipe._windows_powershell, rsc_wipe._windows_own_letters)
try:
    rsc_wipe.ON_WINDOWS = True
    rsc_wipe._windows_powershell = lambda: "powershell.exe"
    rsc_wipe.subprocess.run = lambda argv, **kw: subprocess.CompletedProcess(argv, 0, json.dumps([wnode(80, "USB", 8 * GB)]).encode(), b"")
    rsc_wipe._windows_own_letters = lambda: {"C"}
    check(len(rsc_wipe.list_devices()) == 1, "Windows: list_devices s čitateľným stránkovacím súborom ponúka USB disk")

    def unreadable_letters():
        raise rsc_wipe.WipeError("x")
    rsc_wipe._windows_own_letters = unreadable_letters
    check(rsc_wipe.list_devices() == [], "Windows: list_devices bez zistenia stránkovacieho súboru nič neponúka")
finally:
    rsc_wipe.ON_WINDOWS, rsc_wipe.subprocess.run, rsc_wipe._windows_powershell, rsc_wipe._windows_own_letters = saved_ld

# --- texty podľa spôsobu: format nikdy nehovorí o prepísaní -----------------------------------------------------
fmt_all = rsc_wipe.warning_text("format") + [rsc_wipe.windows_exit_text(c, "format") for c in (12, 15, 17)] + [
    rsc_wipe.cancelled_text(rsc_wipe.WipeCancelled("unsure"), "format"), rsc_wipe.formatted_text(), rsc_wipe.done_text("exfat", "Foto", "format")]
check(not any(w in t.lower() for t in fmt_all for w in ("prepís", "prepis", "vynulov", "radič")), "texty spôsobu format nehovoria o prepisovaní")
check("získať späť" in " ".join(rsc_wipe.warning_text("format")) and "radič" in " ".join(rsc_wipe.warning_text("overwrite"))
      and rsc_wipe.warning_text() == rsc_wipe.warning_text("overwrite") and len(rsc_wipe.warning_text("format")) == 3, "warning_text: format hovorí o obnoviteľných dátach, overwrite ostáva")
check(rsc_wipe.windows_exit_text(12) != rsc_wipe.windows_exit_text(12, "format") and rsc_wipe.windows_exit_text(16) == rsc_wipe.windows_exit_text(16, "format")
      and "točivý" not in rsc_wipe.windows_exit_text(11), "windows_exit_text: kódy 12/15/17 majú variant pre format, kód 11 nehovorí o točivom disku")
try:
    rsc_wipe.warning_text("bogus")
    check(False, "warning_text odmietne neznámy spôsob")
except rsc_wipe.WipeError:
    check(True, "warning_text odmietne neznámy spôsob")
check(all("USB kľúč alebo kartu" not in t for t in rsc_wipe.warning_text()), "žiadny starý názov „USB kľúč alebo kartu“ v texte jadra")

# skripty na kontrolu syntaxe v skutočnom Windowse
SCRATCH = Path("/private/tmp/claude-501/-Users-phantas-projects-personal-rs-commander/4e5d36b6-9967-427b-9cb2-2d494695fb8e/scratchpad")
if SCRATCH.is_dir():
    (SCRATCH / "list.ps1").write_text(rsc_wipe.WINDOWS_LIST_SCRIPT, encoding="utf-8-sig")
    (SCRATCH / "wipe.ps1").write_text(rsc_wipe.windows_script(
        {"number": 1, "size": 16 * GB, "serial": "WX12", "model_raw": "Cruzer", "friendly": "SanDisk Cruzer", "guid": "", "signature": "12345678",
         "unique_id": "USBSTOR\\\\X", "partitions": [{"number": 1, "size": 16 * GB}]}, "exfat", "Foto", own_letters={"C"}), encoding="utf-8-sig")

print("\nvšetko v poriadku" if not failed else f"\nzlyhalo: {failed}")
sys.exit(1 if failed else 0)
