"""Test „Vymazať celý USB kľúč alebo kartu“ (rsc_wipe.py) – bez skutočných zariadení: pevné výpisy lsblk a Get-Disk,
overenie názvu, rovnaké zariadenie, príkazy (gdbus, PowerShell) skladané správne. Nič sa nikam nezapisuje.
Spúšťa scripts/test.sh."""
from __future__ import annotations

import base64
import json
import re
import subprocess
import sys
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_wipe  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


GB = 10**9


def disk(name, size, tran="usb", rm=True, hotplug=True, serial="SER" , model="Cruzer", vendor="SanDisk", children=None, typ="disk"):
    return {"name": name, "path": "/dev/" + name, "type": typ, "rm": rm, "hotplug": hotplug, "tran": tran, "size": size,
            "model": model, "vendor": vendor, "serial": serial, "mountpoints": [None], "label": None, "fstype": None,
            "children": children or []}


def part(name, size, mounts=None, label=None, fstype="vfat", typ="part"):
    return {"name": name, "path": "/dev/" + name, "type": typ, "size": size, "mountpoints": mounts or [None],
            "label": label, "fstype": fstype}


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
check(found["sdh"]["big"] and any("500.0 GB" in w for w in found["sdh"]["warnings"]) and not found["sdb"]["big"], "Linux: nad 256 GB výrazné upozornenie")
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

# Windows
def wdisk(number, bus, size, boot=False, system=False, serial="WX12", partitions=None, ro=False):
    return {"Number": number, "FriendlyName": "Kingston DataTraveler", "Model": "DataTraveler 3.0", "Manufacturer": "Kingston",
            "SerialNumber": serial, "Size": size, "BusType": bus, "IsBoot": boot, "IsSystem": system, "IsReadOnly": ro,
            "PartitionStyle": "MBR", "Partitions": partitions}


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

# Názov oddielu
ok_label = rsc_wipe.validate_label
check(ok_label("exfat", " Foto ") == "Foto" and ok_label("fat32", "foto") == "FOTO" and ok_label("exfat", "") == "", "názov: orezanie, FAT32 veľkými, prázdny môže byť")
check(ok_label("exfat", "a" * 15) and ok_label("fat32", "A" * 11), "názov: hranice dĺžky")
for fs, text, what in (("exfat", "a" * 16, "16 znakov exFAT"), ("fat32", "A" * 12, "12 znakov FAT32"), ("exfat", 'a"b', "úvodzovka"),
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

# gdbus príkazy
check(rsc_wipe.gdbus_format_argv("sdb") == ["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path",
      "/org/freedesktop/UDisks2/block_devices/sdb", "--method", "org.freedesktop.UDisks2.Block.Format", "--timeout", "86400",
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
script = rsc_wipe.windows_script(dev, "exfat", "Foto")
header = script.split("$ErrorActionPreference")[0]
check(re.fullmatch(r"\$Number = 1\n\$Size = 16000000000\n\$SerialHex = '[0-9a-f]*'\n\$LabelHex = '[0-9a-f]*'\n\$Fs = '(exFAT|FAT32)'\n\$Fat32Limit = \d+\n\n?", header)
      is not None, f"Windows: hlavička skriptu má len číslo, veľkosť, hex a pevné slovo ({header!r})")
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

    # Windows: FAT32 > 32 GB odmietnutý ešte pred povýšením
    rsc_wipe.ON_WINDOWS = True
    rsc_wipe.sys.platform = "win32"
    rsc_wipe.recheck = lambda d: dict(d)
    elevated: list = []
    saved_elevated = rsc_wipe._run_elevated
    rsc_wipe._run_elevated = lambda argv, tick: elevated.append(argv) or 0
    try:
        try:
            rsc_wipe.wipe(wfound["3"], "fat32", "x")
            check(False, "wipe Windows: FAT32 nad 32 GB odmietnutý")
        except rsc_wipe.WipeError as problem:
            check("32 GB" in str(problem) and not elevated, "wipe Windows: FAT32 nad 32 GB odmietnutý bez povýšenia")
        message = rsc_wipe.wipe(wfound["1"], "exfat", "Foto")
        check(len(elevated) == 1 and base64.b64decode(elevated[0][-1]).decode("utf-16-le") == rsc_wipe.windows_script(wfound["1"], "exfat", "Foto"),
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
        event = threading.Event()
        event.set()
        rsc_wipe._run_elevated = lambda argv, tick: elevated.append("zle") or 0
        before = len(elevated)
        try:
            rsc_wipe.wipe(wfound["1"], "exfat", "Foto", None, event)
            check(False, "wipe Windows: zrušenie pred UAC")
        except rsc_wipe.WipeCancelled:
            check(len(elevated) == before, "wipe Windows: zrušenie pred UAC nič nespustí")
    finally:
        rsc_wipe._run_elevated = saved_elevated
finally:
    rsc_wipe.recheck, rsc_wipe.ON_WINDOWS, rsc_wipe.ON_MAC, rsc_wipe.sys.platform = saved

check(any("PhotoRec" in t for t in rsc_wipe.warning_text()) and len(rsc_wipe.warning_text()) == 3, "poctivé upozornenie je v jadre")

print("\nvšetko v poriadku" if not failed else f"\nzlyhalo: {failed}")
sys.exit(1 if failed else 0)
