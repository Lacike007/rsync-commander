"""Test „Zálohy na disk“ (rsc_backup.py) – bez skutočných diskov: vymyslené /proc, /sys a udev v dočasnom priečinku,
predstieraný Windows a register. Nič sa nepripája ani nezapisuje mimo dočasného priečinka. Spúšťa scripts/test.sh."""
from __future__ import annotations

import datetime
import json
import os
import shutil
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_backup as b  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


WIN = os.name == "nt"
base = Path(tempfile.mkdtemp(prefix="rsc-backup-test-")).resolve()
mount = str(base).replace("\\", "/")

# --- rovnaké prípady ako DiskBackup.selfTest ---------------------------------------------------------------
check(b.default_folder("Pracovňa: 2/3") == "Rsync Commander/Pracovňa- 2-3", "meno počítača bez zakázaných znakov")
check(b.safe_name("..") == "computer" and b.safe_name("") == "computer", "prázdne alebo bodkové meno má náhradu")
for bad in ["", "/x", "a/../b", "a//b", "a\\b", "c:x", "a/", ".", "a\nb"]:
    check(not b.is_safe_folder(bad), f"nebezpečný priečinok: {bad!r}")
check(b.is_safe_folder("Rsync Commander/pc"), "bežný priečinok je v poriadku")
check(b.source_problem("/home/a/Documents", ["/home/a/Pictures"], "/media/x") is None, "iný priečinok sa dá pridať")
check(b.source_problem("/srv/pictures/", ["/home/a/Pictures"], None) is not None, "rovnaké meno sa odmietne")
check(b.source_problem("/home/a/Pictures/2026", ["/home/a/Pictures"], None) is not None, "podpriečinok sa odmietne")
check(b.source_problem("/media/x/y", [], "/media/x/") is not None, "zdroj na disku zálohy sa odmietne")
check(b.source_problem("/media", [], "/media/x") is not None, "priečinok obsahujúci disk zálohy sa odmietne")
check(b.source_problem("/", [], None) is not None and b.source_problem("C:\\", [], None) is not None, "celý disk sa odmietne")
check(b.source_problem("/x/_Verzie", [], None) is not None, "názov _verzie je vyhradený")

item = b.Backup("U1", "Test", "Rsync Commander/pc", sources=["/a/b"])
when = datetime.datetime.fromtimestamp(1_790_000_000)
stamp = b.stamp(when)
o = b.options(item, mount + "/", when)
check(o and o["destination"] == mount + "/Rsync Commander/pc" and o["backup_dir"] == "_verzie/" + stamp
      and o["flags"] == ["--no-verify", "--backup-dir", "_verzie/" + stamp], "voľby behu")
item.keep = 0
check(b.options(item, mount, when)["backup_dir"] is None, "bez verzií")
item.folder = "../x"
check(b.options(item, mount) is None, "neplatný priečinok sa nespustí")
check(b.load(b.dump([item])) == [item], "uloženie a načítanie")
item.keep, item.lastSuccess = None, 12.5
saved = json.loads(b.dump([item]))[0]
check("keep" not in saved and saved["lastSuccess"] == 12.5 and set(saved) == {
    "id", "volume", "name", "folder", "sources", "trigger", "ejectAfter", "lastSuccess", "unfinished"}, "názvy polí ako na macOS")
good = {"volume": "U", "name": "n", "folder": "f"}
damaged = [None, 5, "x", {}, {"volume": "U"}, dict(good, sources="x"), dict(good, keep=-1), dict(good, keep=1000),
           dict(good, keep=True), dict(good, trigger="now"), dict(good, lastRun="včera"), dict(good, volume="")]
check(b.load(json.dumps(damaged + [dict(good, id="1")])) == [b.Backup("U", "n", "f", id="1")], "poškodené položky sa preskočia")
for raw in (None, "", "{", "{}", "3", "[" * 100000):
    check(b.load(raw) == [], f"poškodené nastavenie nespadne: {str(raw)[:10]!r}")

check(b.prepare(mount, "Rsync Commander/pc") is None and os.path.isdir(mount + "/Rsync Commander/pc"), "priečinok sa vytvorí")
check(b.prepare(mount, "../x") is not None, "neplatný priečinok sa nepripraví")
(base / "subor").write_text("x")
check(b.prepare(mount, "subor/pc") is not None, "súbor na ceste sa odmietne")
if not WIN:
    os.symlink("/tmp", mount + "/odkaz")
    check(b.prepare(mount, "odkaz/pc") is not None, "odkaz na ceste sa odmietne")
os.makedirs(mount + "/Rsync Commander/pc/_verzie/" + stamp)
item = b.Backup("U1", "Test", "Rsync Commander/pc", sources=["/a/b"])
check(b.options(item, mount, when)["backup_dir"] == "_verzie/" + stamp + "-01", "druhý beh v tej istej minúte")

# --- plán behu --------------------------------------------------------------------------------------------
disk = base / "disk"
disk.mkdir()
source = base / "zdroj"
source.mkdir()
volume = b.Volume("U1", str(disk), "Test", "usb", "1", "8:17")
item = b.Backup("U1", "Test", "Rsync Commander/pc", sources=[str(source), str(base / "nie-je")])
p = b.plan(item, [volume], when)
check(p.get("sources") == [str(source)] and p.get("missing") == [str(base / "nie-je")] and (disk / "Rsync Commander" / "pc").is_dir(),
      "chýbajúci zdroj sa preskočí a pomenuje")
check("error" in b.plan(b.Backup("U1", "T", "f", sources=[str(base / "nie-je")]), [volume]), "bez jediného zdroja beh zlyhá")
check(b.plan(item, []) == {"error": "Disk nie je pripojený."}, "nepripojený disk")
check(b.plan(item, [volume, b.Volume("U1", "/y", "x")]) == {"error": b.DUPLICATE_TEXT}, "dva rovnaké identifikátory sa nespustia")
if not WIN:
    os.symlink(disk, base / "nadisk")
    check("error" in b.plan(b.Backup("U1", "T", "f", sources=[str(base / "nadisk")]), [volume]), "odkaz na disk zálohy sa odmietne")

# --- koniec behu ------------------------------------------------------------------------------------------
check(b.outcome({"ok": True}, None, False)[0], "úspech")
check("odpojený" in b.outcome({"ok": False}, None, True)[1] and not b.outcome({"ok": True}, None, True)[0], "odpojený disk")
check("zrušená" in b.outcome({"ok": False, "state": "cancelled"}, None, False)[1], "zrušenie")
check("miesta" in b.outcome({"ok": False, "text": "x"}, ["rsync: write failed: No space left on device (28)"], False)[1]
      and "miesta" in b.outcome({"ok": False, "rsyncStatus": 11}, None, False)[1], "plný disk")
check(b.outcome({"ok": False, "error": "iná chyba"}, None, False) == (False, "Nedokončená: iná chyba"), "iná chyba")

# --- čo sa stane po pripojení -------------------------------------------------------------------------------
NOW = 1_800_000_000.0


def vol(identity, token="1"):
    return b.Volume(identity, "/media/" + identity, identity, "usb", token)


def kinds(actions):
    return [(k, getattr(v, "volume", None) or getattr(v, "identity", v)) for k, v in actions]


auto = b.Backup("A", "a", "f", trigger="auto", lastSuccess=NOW - 3600)
ask = b.Backup("Q", "q", "f", trigger="ask", unfinished=True)
manual = b.Backup("M", "m", "f", trigger="manual")
items = [auto, ask, manual]
w = b.Watcher()
check(w.observe([vol("A"), vol("Q"), vol("M"), vol("N")], items, True, set(), NOW) == [], "štart: čerstvá záloha sa nespustí, nový disk sa nepýta")
w = b.Watcher()
check(kinds(w.observe([vol("A")], [b.Backup("A", "a", "f", lastSuccess=NOW - 13 * 3600)], True, set(), NOW)) == [("run", "A")], "štart: staršia než 12 h")
w = b.Watcher()
check(kinds(w.observe([vol("A")], [b.Backup("A", "a", "f", lastSuccess=NOW, unfinished=True)], True, set(), NOW)) == [("run", "A")], "štart: nedokončená")
w = b.Watcher()
w.observe([], items, True, set(), NOW)
check(kinds(w.observe([vol("A"), vol("Q"), vol("M"), vol("N")], items, True, set(), NOW))
      == [("run", "A"), ("ask_run", "Q"), ("new", "N")], "pripojenie: spustiť, opýtať sa, nič, nový disk")
check(w.observe([vol("A"), vol("Q"), vol("M"), vol("N")], items, True, set(), NOW) == [], "bez zmeny nič")
check(kinds(w.observe([vol("Q"), vol("M")], items, True, set(), NOW)) == [("gone", "A"), ("gone", "N")], "odpojenie")
check(kinds(w.observe([vol("Q"), vol("M"), vol("N")], items, True, {"N"}, NOW)) == [], "ignorovaný disk sa nepýta")
w.observe([], items, True, set(), NOW)
check(w.observe([vol("N")], items, False, set(), NOW) == [], "vypnutá otázka o novom disku")
w.observe([], items, True, set(), NOW)
check(w.observe([vol("")], items, True, set(), NOW) == [], "disk bez identifikátora sa neponúkne")
check(kinds(w.observe([vol("A", "1"), vol("A", "2")], items, True, set(), NOW)) == [("duplicate", "A")], "dva rovnaké disky")

check(b.when_text(NOW, NOW).startswith("dnes") and b.when_text(NOW - 9 * 86400, NOW) == "pred 9 dňami", "popis času")
check(b.state_text(ask, False, False, NOW) == "nepripojený · nedokončená", "stav v zozname")
(source / "a").write_bytes(b"1234")
(source / "d").mkdir()
(source / "d" / "b").write_bytes(b"12")
check(b.folder_size(str(source)) == 6 and b.folder_size(str(base / "nie")) is None and b.folder_size(str(source), lambda: True) is None,
      "veľkosť priečinka")

# --- Linux: disky z vymyslených /sys, udev a mountinfo ----------------------------------------------------
if not WIN:
    root = base / "linux"
    sysb, udev, byuuid = root / "class", root / "udev", root / "byuuid"
    for d in (sysb, udev, byuuid, root / "dev"):
        d.mkdir(parents=True)

    def device(bus, disk_name, part, number, removable="1", uuid_="", label="", part_type="", kind=None):
        disk_dir = root / "devices" / bus / "block" / disk_name
        (disk_dir / part).mkdir(parents=True, exist_ok=True)
        (disk_dir / "removable").write_text(removable)
        (disk_dir / part / "partition").write_text("1")
        for name, target in ((disk_name, disk_dir), (part, disk_dir / part)):
            if not (sysb / name).is_symlink():
                os.symlink(target, sysb / name)
        if kind:
            (disk_dir / "device").mkdir(exist_ok=True)
            (disk_dir / "device" / "type").write_text(kind)
        lines = [f"E:ID_FS_UUID={uuid_}"] if uuid_ else []
        if label:
            lines.append(f"E:ID_FS_LABEL_ENC={label}")
        if part_type:
            lines.append(f"E:ID_PART_ENTRY_TYPE={part_type}")
        lines.append("E:X=1")
        (udev / ("b" + number)).write_text("\n".join(lines) + "\n")

    device("pci0/usb1/1-1", "sda", "sda1", "8:1", uuid_="AAAA-1111", label=r"Z\x20doma")
    device("pci0/usb2/2-1", "sdb", "sdb1", "8:17", removable="0", uuid_="bbbb", label="Arch\\xc3\\xadv")
    device("pci0/ata1", "sdc", "sdc1", "8:33", removable="0", uuid_="internal")
    device("pci0/ata2", "nvme0n1", "nvme0n1p1", "259:1", removable="0", uuid_="system")
    device("pci0/usb3/3-1", "sdd", "sdd1", "8:49", uuid_="EFI1", part_type="C12A7328-F81F-11D2-BA4B-00A0C93EC93B")
    device("pci0/usb4/4-1", "sde", "sde1", "8:65", uuid_="RO11")
    device("pci0/usb5/5-1", "sdf", "sdf1", "8:81")
    device("pci0/mmc0", "mmcblk0", "mmcblk0p1", "179:1", removable="0", uuid_="CARD", kind="SD")
    device("pci0/mmc1", "mmcblk1", "mmcblk1p1", "179:9", removable="0", uuid_="EMMC", kind="MMC")

    def line(number, dev, place, source_, fstype="exfat", options="rw"):
        return f"{number} 1 {dev} / {place} {options},relatime shared:1 - {fstype} {source_} {options}\n"

    info = root / "mountinfo"
    text = (line(20, "259:1", "/", "/dev/nvme0n1p1", "ext4")
            + line(21, "8:1", "/media/u/Z\\040doma", "/dev/sda1")
            + line(22, "8:17", "/media/u/Archiv", "/dev/sdb1")
            + line(23, "8:33", "/mnt/data", "/dev/sdc1", "ext4")
            + line(24, "8:49", "/mnt/efi", "/dev/sdd1", "vfat")
            + line(25, "8:65", "/media/u/ro", "/dev/sde1", "vfat", "ro")
            + line(26, "8:81", "/media/u/bez", "/dev/sdf1", "vfat")
            + line(27, "179:1", "/media/u/karta", "/dev/mmcblk0p1")
            + line(28, "179:9", "/mnt/emmc", "/dev/mmcblk1p1")
            + line(29, "0:50", "/mnt/nas", "//nas/x", "cifs")
            + line(30, "7:0", "/mnt/iso", "/dev/loop0", "ext4")
            + line(31, "8:1", "/mnt/bind", "/dev/sda1").replace(" / /mnt/bind", " /sub /mnt/bind"))
    info.write_text(text)
    linux = b.LinuxSystem(str(sysb), str(udev), str(byuuid), str(info), "/home/u", lambda _m: True)
    found = {v.mount: v for v in linux.volumes()}
    check(sorted(found) == ["/media/u/Archiv", "/media/u/Z doma", "/media/u/bez", "/media/u/karta"], f"ponúkané disky: {sorted(found)}")
    stick = found["/media/u/Z doma"]
    check((stick.identity, stick.name, stick.kind, stick.token) == ("AAAA-1111", "Z doma", "usb", "21"), f"USB kľúč: {stick}")
    check(found["/media/u/Archiv"].name == "Archív" and found["/media/u/Archiv"].kind == "disk", "externý disk a meno s diakritikou")
    check(found["/media/u/karta"].kind == "card" and found["/media/u/bez"].identity == "", "karta; disk bez identifikátora")
    check(linux.still_there(stick), "disk je stále na mieste")
    info.write_text(text.replace("21 1 8:1 / /media/u/Z\\040doma", "21 1 8:99 / /media/u/Z\\040doma"))
    check(not linux.still_there(stick), "iné zariadenie na tom istom mieste")
    info.write_text("")
    check(not linux.still_there(stick), "odpojený disk")
    info.write_text(line(20, "8:1", "/", "/dev/sda1", "ext4") + line(21, "8:1", "/media/u/x", "/dev/sda1"))
    check(linux.volumes() == [], "disk so systémom sa neponúka ani z USB")
    info.write_text(text)
    import threading
    hold = threading.Event()
    linux.writable = lambda m: hold.wait(20) if "karta" in m else True
    linux.answers = (lambda real: lambda m, limit=0.2: real(m, limit))(linux.answers)
    check(len(linux.volumes()) == 3, "disk, ktorý neodpovedá, sa vynechá")
    hold.set()

    # --- spustenie po prihlásení ---
    env = {"XDG_CONFIG_HOME": str(base / "config"), "HOME": str(base / "home")}
    start = b.LinuxAutostart(["/opt/a b/rsync-commander"], env)
    check(not start.enabled() and start.path == str(base / "config/autostart/rsync-commander.desktop"), "autostart: vypnutý, XDG_CONFIG_HOME")
    start.set(True)
    content = Path(start.path).read_text()
    check(start.enabled() and 'Exec="/opt/a b/rsync-commander" --background\n' in content, "autostart: zapnutý, cesta s medzerou v úvodzovkách")
    Path(start.path).write_text(content + "Hidden=true\n")
    check(not start.enabled(), "autostart: Hidden=true je vypnutý")
    start.set(False)
    start.set(False)
    check(not os.path.exists(start.path), "autostart: súbor zmazaný")
    check(b.autostart_path({"HOME": "/h", "XDG_CONFIG_HOME": "relativne"}) == "/h/.config/autostart/rsync-commander.desktop",
          "autostart: relatívne XDG_CONFIG_HOME neplatí")
    check(b.desktop_argument('/a "b" $c 100%') == '"/a \\\\"b\\\\" \\\\$c 100%%"', "autostart: úniky v Exec")


# --- Windows: predstierané API a register -----------------------------------------------------------------
info_ = {"E:\\": (0x1234ABCD, 0, "exFAT", "Kľúč"), "F:\\": (0, 0, "FAT32", ""), "G:\\": (5, 0x80000, "NTFS", "ro")}
win = b.WindowsSystem(lambda: [{"letter": "C", "removable": False}, {"letter": "E", "removable": True, "disk": 2},
                               {"letter": "F", "removable": True}, {"letter": "G", "removable": True}], info_.get)
found = win.volumes()
check([(v.identity, v.mount, v.disk) for v in found] == [("1234ABCD-EXFAT", "E:\\", 2), ("", "F:\\", None)],
      f"Windows: sériové číslo a súborový systém, len zapisovateľné vymeniteľné: {found}")
check(win.still_there(found[0]) and not win.still_there(found[1]), "Windows: kontrola identity")


class Registry:
    HKEY_CURRENT_USER, KEY_SET_VALUE, REG_SZ = 1, 2, 1

    def __init__(self):
        self.data = {}

    class Handle:
        def __init__(self, key):
            self.key = key

        def __enter__(self):
            return self

        def __exit__(self, *_):
            return False

    def OpenKey(self, _root, key, *_):  # noqa: N802
        return self.Handle(key)

    CreateKeyEx = OpenKey

    def QueryValueEx(self, handle, name):  # noqa: N802
        if (handle.key, name) not in self.data:
            raise FileNotFoundError
        return self.data[(handle.key, name)], 1

    def SetValueEx(self, handle, name, _r, _t, value):  # noqa: N802
        self.data[(handle.key, name)] = value

    def DeleteValue(self, handle, name):  # noqa: N802
        if (handle.key, name) not in self.data:
            raise FileNotFoundError
        del self.data[(handle.key, name)]


reg = Registry()
start = b.WindowsAutostart([r"C:\Program Files\Rsync Commander\Rsync Commander.exe"], reg)
check(not start.enabled(), "Windows autostart: vypnutý")
start.set(True)
check(start.enabled() and reg.data[(b.RUN_KEY, b.RUN_NAME)] == '"C:\\Program Files\\Rsync Commander\\Rsync Commander.exe" --background',
      "Windows autostart: hodnota Run")
reg.data[(b.APPROVED_KEY, b.RUN_NAME)] = b"\x03\0\0\0"
check(not start.enabled(), "Windows autostart: vypnuté v Správcovi úloh")
start.set(True)
check(start.enabled(), "Windows autostart: znova zapnutý")
start.set(False)
start.set(False)
check(not start.enabled() and not reg.data, "Windows autostart: hodnota zmazaná")

shutil.rmtree(base, ignore_errors=True)
print("Všetko prešlo." if failed == 0 else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
