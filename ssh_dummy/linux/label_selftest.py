"""Test „Premenovať USB kľúč, kartu alebo externý disk“ (rsc_label.py) – bez skutočných zariadení: pevné výpisy lsblk a
Get-Disk, predstierané gdbus, PowerShell a jadro appky. Nič sa nikam nezapisuje. Spúšťa scripts/test.sh."""
from __future__ import annotations

import json
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_label  # noqa: E402
import rsc_wipe  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


GB = 10**9
def NAME(raw, fs, platform="linux"):
    return rsc_label.check_name(raw, fs, platform)



def _ok_wipe(fs, text):
    try:
        rsc_wipe.validate_label(fs, text)
        return True
    except rsc_wipe.WipeError:
        return False


# --- pravidlá mena podľa súborového systému --------------------------------------------------------------
check(NAME("fotky", "vfat")[0] == "FOTKY" and NAME("  Dovolenka ", "vfat")[0] == "DOVOLENKA", "FAT: veľké písmená, okraje sa orežú")
check(NAME("DOVOLENKA 2", "vfat")[0] == "DOVOLENKA 2" and NAME("ABCDEFGHIJKL", "vfat")[0] is None, "FAT: 11 znakov ide, 12 nie")
check(NAME("Fotky č", "vfat")[0] is None and NAME("A/B", "vfat")[0] is None and NAME("A:B", "vfat")[0] is None, "FAT: diakritika, lomítko, dvojbodka sa odmietnu")
check("11" in (NAME("ABCDEFGHIJKL", "vfat")[1] or ""), "FAT: text chyby menuje limit 11")
check(NAME("Moje fotky", "exfat")[0] == "Moje fotky" and NAME("Moje fotky1", "exfat")[0] == "Moje fotky1" and NAME("Moje fotky12", "exfat")[0] is None,
      "exFAT (Linux/Windows): 11 znakov ide, 12 nie (rovnako ako pri formátovaní)")
check(rsc_wipe.label_limit("exfat") == 11 and all((NAME("a" * n, "exfat")[0] is not None) == (_ok_wipe("exfat", "a" * n)) for n in (1, 10, 11, 12, 15, 16)),
      "exFAT: premenovanie a formátovanie prijmú rovnakú dĺžku")
check(NAME("😀" * 5, "exfat")[0] is not None and NAME("😀" * 6, "exfat")[0] is None, "exFAT: limit sa počíta v jednotkách UTF-16 (emoji = 2)")
check(NAME("Moje fotky 1", "exfat", "mac")[0] is None and NAME("Moje fotky", "exfat", "mac")[0] == "Moje fotky"
      and NAME("Čižmy ľa", "exfat", "mac")[0] is not None and NAME("Čižmy ľad", "exfat", "mac")[0] is None, "exFAT na macOS: 11 bajtov UTF-8 (ako diskutil)")
for bad in ['a/b', 'a:b', 'a*b', 'a?b', 'a<b', 'a>b', 'a|b', 'a"b', 'a\\b', 'a\nb', 'a\tb', 'a\x00b', 'a\x7fb', 'a\u2028b']:
    for fs in ("exfat", "ntfs", "ext4", "btrfs", "xfs", "vfat"):
        if fs in ("ext4", "btrfs", "xfs") and bad in ('a:b', 'a*b', 'a?b', 'a<b', 'a>b', 'a|b', 'a"b', 'a\\b'):
            continue
        if NAME(bad, fs)[0] is not None:
            check(False, f"zakázaný znak {bad!r} prešiel pre {fs}")
check(True, "zakázané znaky, riadiace znaky a zalomenia riadka sa odmietnu vo všetkých systémoch")
# N4: ovládacie znaky smeru písma a U+001C–U+001F (Python strip() by ich orezal) – rovnako ako DeviceLabel.check v Swifte
for bad in ["a\u202Eb", "a\u202Ab", "a\u202Db", "a\u2066b", "a\u2069b", "\u202Ea", "a\u202E", "a\x1cb", "a\x1fb", "\x1ca", "a\x1f", "\x1fa\x1c"]:
    for fs in ("exfat", "ntfs", "ext4", "btrfs", "xfs", "vfat", "apfs"):
        for platform in ("linux", "mac", "windows"):
            if NAME(bad, fs, platform)[0] is not None:
                check(False, f"N4: {bad!r} prešlo pre {fs}/{platform}")
check(True, "N4: bidi znaky U+202A–202E, U+2066–2069 a U+001C–001F (aj na okrajoch) sa odmietnu pre všetky systémy")
check(NAME(" \t\n Fotky \u00a0\u2003\r\n", "ext4")[0] == "Fotky" and NAME("\x85Fotky\u2028", "ext4")[0] == "Fotky"
      and NAME("\u2028", "ext4")[0] is None, "N4: orezanie ako `whitespacesAndNewlines` (U+0085, U+2028 a medzery Unicode na okrajoch sa orežú)")
check(NAME("N" * 32, "ntfs")[0] is not None and NAME("N" * 33, "ntfs")[0] is None, "NTFS: 32 znakov ide, 33 nie")
check(NAME("a" * 16, "ext4")[0] is not None and NAME("a" * 17, "ext4")[0] is None and NAME("č" * 8, "ext2")[0] is not None
      and NAME("č" * 9, "ext3")[0] is None, "ext2/3/4: 16 bajtov UTF-8")
check(NAME("a" * 255, "btrfs")[0] is not None and NAME("a" * 256, "btrfs")[0] is None and NAME("č" * 128, "btrfs")[0] is None, "btrfs: 255 bajtov")
check(NAME("a" * 12, "xfs")[0] is not None and NAME("a" * 13, "xfs")[0] is None and NAME("a b", "xfs")[0] is None, "XFS: 12 bajtov a bez medzier")
check(NAME("Fotky: leto", "apfs", "mac")[0] is None and NAME(".skryte", "hfs", "mac")[0] is None and NAME("Fotky ✓", "apfs", "mac")[0] is not None, "macOS APFS/HFS+: pravidlá z Swiftu")
for fs in ("vfat", "exfat", "ntfs", "ext4", "btrfs", "xfs"):
    check(NAME("-fotky", fs)[0] is None and NAME(" -rf", fs)[0] is None and NAME("", fs)[0] is None and NAME("   ", fs)[0] is None,
          f"{fs}: prázdne meno a meno s „-“ na začiatku sa odmietne")
check(NAME("-x", "ext4")[1] == "Meno nesmie začínať pomlčkou." and NAME("", "ext4")[1] == "Meno nesmie byť prázdne.", "texty chýb sú doslovne zo Swiftu")
check(NAME("X", "f2fs")[0] is None and NAME("X", "iso9660")[0] is None and NAME("X", "")[0] is None, "neznámy systém: nič neprejde")
check(NAME("a\ud800b", "ext4")[0] is None, "osamotený náhradný znak sa odmietne")
check(rsc_label.kind_of("ntfs3") is None and rsc_label.kind_of("EXT4") == "ext", "druhy systémov")

# --- výpis zväzkov (Linux) -------------------------------------------------------------------------------


def disk(name, size, tran="usb", serial="SER", model="Cruzer", children=None, fstype=None, label=None, mounts=None):
    return {"name": name, "path": "/dev/" + name, "type": "disk", "rm": True, "hotplug": True, "tran": tran, "size": size, "model": model,
            "vendor": "SanDisk", "serial": serial, "mountpoints": mounts or [None], "label": label, "fstype": fstype, "uuid": None,
            "ptuuid": "PT-" + name, "partuuid": None, "rota": False, "maj:min": "8:0", "children": children or []}


def part(name, size, mounts=None, label=None, fstype="vfat", uuid=None):
    return {"name": name, "path": "/dev/" + name, "type": "part", "size": size, "mountpoints": mounts or [None], "label": label,
            "fstype": fstype, "uuid": uuid or "UU-" + name, "partuuid": "PU-" + name, "maj:min": "8:1"}


def lsblk(children_exfat_mount="/media/u/FOTKY", label="FOTKY", fstype="exfat", extra=None):
    return json.dumps({"blockdevices": [
        disk("sda", 500 * GB, tran="sata", children=[part("sda1", 500 * GB, ["/"], fstype="ext4")]),
        disk("sdb", 31 * GB, children=[part("sdb1", 31 * GB, [children_exfat_mount] if children_exfat_mount else None, label, fstype)]
             + (extra or [])),
        disk("sdc", 8 * GB, serial=None, fstype="vfat", label="STARY", mounts=["/media/u/STARY"]),   # bez tabuľky oddielov
        disk("sdd", 16 * GB, children=[part("sdd1", 16 * GB, [], "ZAM", "crypto_LUKS"), part("sdd2", GB, [], None, "swap"),
                                       part("sdd3", GB, [], "ISO", "iso9660"), part("sdd4", GB, [], None, None)]),
        disk("sde", 16 * GB, children=[part("sde1", 16 * GB, ["/home"], fstype="ext4")]),
    ]})


def build(text):
    gone: list = []
    devices = rsc_wipe.parse_lsblk(text, sd_types={}, refused=gone)
    ok, refused = rsc_label.linux_volumes(devices, text)
    return ok, refused, gone


ok, refused, gone = build(lsblk())
by_id = {v["id"]: v for v in ok}
check(set(by_id) == {"sdb1", "sdc"}, f"Linux: ponúknuté len zväzky USB zariadení ({sorted(by_id)})")
check(by_id["sdb1"]["name"] == "FOTKY" and by_id["sdb1"]["fs"] == "exfat" and by_id["sdb1"]["mountPoint"] == "/media/u/FOTKY"
      and by_id["sdb1"]["path"] == "/dev/sdb1" and by_id["sdb1"]["fsTitle"] == "exFAT", "Linux: meno, systém, prípojný bod, cesta")
check(by_id["sdb1"]["title"] == "FOTKY · exFAT · 31.0 GB · Cruzer · /dev/sdb1", f"Linux: názov v zozname ({by_id['sdb1']['title']})")
check(by_id["sdc"]["name"] == "STARY" and by_id["sdc"]["fs"] == "vfat", "Linux: súborový systém na celom disku bez tabuľky oddielov")
check(any(r["id"] == "sdd1" and "zamknutý" in r["reason"] for r in refused), "Linux: zamknutý LUKS sa odmietne s dôvodom")
check(any(r["id"] == "sdd3" and "iso9660" in r["reason"] for r in refused), "Linux: neznámy súborový systém sa odmietne s dôvodom")
check(not any(r["id"] in ("sdd2", "sdd4") for r in refused) and "sdd2" not in by_id, "Linux: swap a oddiel bez súborového systému sa nenavrhujú")
check("sda1" not in by_id and "sde1" not in by_id and any("/dev/sde" == r["name"] for r in rsc_label.device_refusals(gone))
      and not any(r["name"] == "/dev/sda" for r in rsc_label.device_refusals(gone)),
      "Linux: interný disk a disk s /home sa neponúkajú; dôvod je len pri tom, čo vyzerá ako kľúč")
a, b = by_id["sdb1"]["identity"], build(lsblk())[0][0]["identity"]
check(a == b and len(a) == 64, "odtlačok je stály pre ten istý stav")
for what, text in (("meno", lsblk(label="INE")), ("systém", lsblk(fstype="vfat")),
                   ("rozloženie", lsblk(extra=[part("sdb2", GB, [], "X", "ext4")]))):
    check(build(text)[0][0]["identity"] != a, f"odtlačok sa mení so zmenou: {what}")
check(build(lsblk(children_exfat_mount=None))[0][0]["identity"] == a, "odtlačok nezávisí od pripojenia")

# --- predstieraný UDisks2 ---------------------------------------------------------------------------------


class Fake:
    """Predstiera gdbus a výpis; zaznamenáva príkazy. Stav sa mení ako v skutočnosti (odpojenie, meno, pripojenie)."""

    def __init__(self, fstype="exfat", mount="/media/u/FOTKY", label="FOTKY", udisks=True):
        self.fstype, self.mount, self.label = fstype, mount, label
        self.calls: list = []
        self.udisks = udisks
        self.fail = {}                # kľúč metódy → (návratový kód, stderr)
        self.tools = {"fatlabel", "exfatlabel", "ntfslabel", "e2label", "btrfs", "xfs_admin"}
        self.remount_to = None

    def text(self):
        return lsblk(self.mount or None, self.label, self.fstype)

    def listing(self):
        ok, refused, gone = build(self.text())
        return ok, rsc_label.device_refusals(gone) + refused

    def run(self, argv, timeout=60):
        self.calls.append(list(argv))
        method = argv[argv.index("--method") + 1].rsplit(".", 1)[-1]
        if method in self.fail:
            code, err = self.fail[method]
            if code:
                return subprocess.CompletedProcess(argv, code, "", err)
        if method == "Unmount":
            self.mount = ""
            return subprocess.CompletedProcess(argv, 0, "()\n", "")
        if method == "SetLabel":
            self.label = _unquote(argv[-2])
            return subprocess.CompletedProcess(argv, 0, "()\n", "")
        if method == "Mount":
            self.mount = self.remount_to or "/media/u/" + (self.label or "disk")
            return subprocess.CompletedProcess(argv, 0, f"('{self.mount}',)\n", "")
        return subprocess.CompletedProcess(argv, 1, "", "unexpected")

    def hooks(self):
        hooks = rsc_label.Hooks()
        hooks.list = self.listing
        hooks.run = self.run
        hooks.udisks = lambda: self.udisks
        hooks.which = lambda tool: "/usr/sbin/" + tool if tool in self.tools else None
        return hooks


def _unquote(text):
    assert text[0] == "'" and text[-1] == "'"
    out, i, inner = [], 0, text[1:-1]
    while i < len(inner):
        if inner[i] == "\\":
            i += 1
        out.append(inner[i])
        i += 1
    return "".join(out)


def volume_of(fake, ident="sdb1"):
    return next(v for v in fake.listing()[0] if v["id"] == ident)


def methods(fake):
    return [c[c.index("--method") + 1].rsplit(".", 1)[-1] for c in fake.calls]


# mounted exFAT: Unmount, SetLabel, Mount in this order, exact argv
f = Fake()
v = volume_of(f)
r = rsc_label.rename(v, "Dovolenka", f.hooks())
check(methods(f) == ["Unmount", "SetLabel", "Mount"], f"Linux exFAT pripojený: poradie Unmount, SetLabel, Mount ({methods(f)})")
check(f.calls[0] == ["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path", "/org/freedesktop/UDisks2/block_devices/sdb1",
                     "--method", "org.freedesktop.UDisks2.Filesystem.Unmount", "--timeout", "120", "{}"], "Linux: presný argv Unmount (s --timeout 120 pred parametrami)")
check(f.calls[1] == ["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path", "/org/freedesktop/UDisks2/block_devices/sdb1",
                     "--method", "org.freedesktop.UDisks2.Filesystem.SetLabel", "--timeout", "120", "'Dovolenka'", "{}"], f"Linux: presný argv SetLabel ({f.calls[1]})")
check(f.calls[2] == f.calls[0][:-4] + ["org.freedesktop.UDisks2.Filesystem.Mount", "--timeout", "120", "{}"], "Linux: presný argv Mount")
check(r["ok"] and r["name"] == "Dovolenka" and r["oldMount"] == "/media/u/FOTKY" and r["newMount"] == "/media/u/Dovolenka" and not r["note"],
      f"Linux: výsledok s novým prípojným bodom ({r})")
check(rsc_label.done_text(r) == "Premenované na „Dovolenka“.", "Linux: text výsledku")
# ext4 sa premenúva pripojený: žiadne odpojenie, prípojný bod ostáva
f = Fake("ext4")
r = rsc_label.rename(volume_of(f), "Dovolenka", f.hooks())
check(methods(f) == ["SetLabel"] and r["newMount"] == "/media/u/FOTKY", f"Linux ext4: len SetLabel, prípojný bod ostáva ({methods(f)}, {r['newMount']})")
f = Fake("btrfs")
rsc_label.rename(volume_of(f), "Dovolenka", f.hooks())
check(methods(f) == ["SetLabel"], "Linux btrfs: len SetLabel")
for fs in ("vfat", "ntfs", "xfs"):
    f = Fake(fs)
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(methods(f) == ["Unmount", "SetLabel", "Mount"], f"Linux {fs}: odpojí, premenuje, pripojí")
# nepripojený zväzok sa premenuje bez odpájania aj pripájania
f = Fake(mount="")
r = rsc_label.rename(volume_of(f), "Nove", f.hooks())
check(methods(f) == ["SetLabel"] and r["ok"] and r["newMount"] == "", f"Linux: nepripojený zväzok sa premenuje (nepripája sa) ({methods(f)})")
# rovnaké meno: nič sa nespustí
f = Fake()
r = rsc_label.rename(volume_of(f), "FOTKY", f.hooks())
check(r["ok"] and f.calls == [], "Linux: rovnaké meno – nič sa nespustí")
# FAT: veľké písmená
f = Fake("vfat", label="KLUC")
rsc_label.rename(volume_of(f), "dovolenka", f.hooks())
check(f.calls[1][-2] == "'DOVOLENKA'", "Linux FAT: do SetLabel ide veľkými písmenami")
# zaneprázdnené odpojenie: nič sa nezmenilo, SetLabel sa nevolá
f = Fake()
f.fail["Unmount"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.DeviceBusy: Error unmounting /dev/sdb1: target is busy")
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(False, "zaneprázdnené odpojenie: malo zlyhať")
except rsc_label.LabelError as problem:
    check(methods(f) == ["Unmount"] and "zatvorte súbory" in str(problem) and "target is busy" in str(problem) and "Nič sa nezmenilo" in str(problem),
          f"zaneprázdnené odpojenie: SetLabel sa nevolá, text radí zatvoriť súbory ({problem})")
# SetLabel zlyhal po odpojení: pokus o pripojenie a pravdivý text
f = Fake()
f.fail["SetLabel"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.Failed: Error setting label: boom")
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(False, "SetLabel zlyhal: malo zlyhať")
except rsc_label.LabelError as problem:
    check(methods(f) == ["Unmount", "SetLabel", "Mount"] and "boom" in str(problem) and "znova pripojený" in str(problem) and f.mount,
          f"SetLabel zlyhal: pripojí sa znova a text to hovorí ({problem})")
f = Fake()
f.fail["SetLabel"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.Failed: boom")
f.fail["Mount"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.Failed: cannot mount")
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(False, "SetLabel aj Mount zlyhali: malo zlyhať")
except rsc_label.LabelError as problem:
    check("boom" in str(problem) and "cannot mount" in str(problem) and "ručne" in str(problem) and "znova pripojený." not in str(problem),
          f"SetLabel aj pripojenie zlyhali: pravdivý text o oboch ({problem})")
# SetLabel prešiel, pripojenie nie: úspech s poznámkou
f = Fake()
f.fail["Mount"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.Failed: cannot mount")
r = rsc_label.rename(volume_of(f), "Nove", f.hooks())
check(r["ok"] and r["name"] == "Nove" and "cannot mount" in r["note"] and "Pripojte ho ručne" in r["note"] and r["newMount"] == "", f"SetLabel ok, pripojenie nie ({r})")
check("Pripojte ho ručne" in rsc_label.done_text(r), "poznámka je aj v texte výsledku")
# chýbajúci nástroj
for fs, package in (("vfat", "dosfstools"), ("exfat", "exfatprogs"), ("ntfs", "ntfs-3g")):
    f = Fake(fs)
    f.tools = set()
    f.fail["SetLabel"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.NotSupported: Don't know how to change label on device of type filesystem:" + fs)
    try:
        rsc_label.rename(volume_of(f), "Nove", f.hooks())
        check(False, f"chýbajúci nástroj {fs}: malo zlyhať")
    except rsc_label.LabelError as problem:
        check(package in str(problem) and "Nainštalujte" in str(problem) and "znova pripojený" in str(problem), f"chýbajúci nástroj {fs}: text menuje balík {package} ({problem})")
f = Fake("vfat")
f.fail["SetLabel"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.NotSupported: nieco")   # nástroj je, takže to nie je „chýba“
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
except rsc_label.LabelError as problem:
    check("dosfstools" not in str(problem), "nástroj existuje: text neradí inštalovať balík")
# polkit
f = Fake("ext4")
f.fail["SetLabel"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.NotAuthorizedCanObtain: Not authorized to perform operation")
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
except rsc_label.LabelError as problem:
    check("oprávnenie" in str(problem), f"polkit: text o chýbajúcom oprávnení ({problem})")
# ext4 pripojený, UDisks ho za chodu nechce: odpojí sa a skúsi znova
f = Fake("ext4")
first = {"n": 0}
real_run = f.run


def stubborn(argv, timeout=60):
    if argv[argv.index("--method") + 1].endswith("SetLabel") and first["n"] == 0:
        first["n"] = 1
        f.calls.append(list(argv))
        return subprocess.CompletedProcess(argv, 1, "", "Error: GDBus.Error:org.freedesktop.UDisks2.Error.DeviceBusy: filesystem is mounted")
    return real_run(argv, timeout)
hk = f.hooks()
hk.run = stubborn
rsc_label.rename(volume_of(f), "Nove", hk)
check(methods(f) == ["SetLabel", "Unmount", "SetLabel", "Mount"], f"ext4, ktorý sa za chodu nedá: odpojí sa a skúsi znova ({methods(f)})")
# bez UDisks2
f = Fake(udisks=False)
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(False, "bez UDisks2: malo zlyhať")
except rsc_label.LabelError as problem:
    check(f.calls == [] and "udisks2" in str(problem), "bez UDisks2: nič sa nespustí, text radí balík udisks2")

# --- zmenená identita: nič sa nespustí ---------------------------------------------------------------------
for what, change in (("meno", lambda f: setattr(f, "label", "INE")), ("systém", lambda f: setattr(f, "fstype", "vfat"))):
    f = Fake()
    v = volume_of(f)
    change(f)
    try:
        rsc_label.rename(v, "Nove", f.hooks())
        check(False, f"zmenená identita ({what}): malo zlyhať")
    except rsc_label.LabelError as problem:
        check(f.calls == [] and "nič sa nezmenilo" in str(problem), f"zmenená identita ({what}): žiadne volanie, text „nič sa nezmenilo“")
f = Fake()
v = volume_of(f)
f.hooks_list = None
hk = f.hooks()
hk.list = lambda: ([], [])
try:
    rsc_label.rename(v, "Nove", hk)
except rsc_label.LabelError as problem:
    check(f.calls == [] and "nič sa nezmenilo" in str(problem), "zväzok zmizol: žiadne volanie")
hk.list = lambda: ([], [{"id": "sdb1", "name": "x", "reason": "dôvod odmietnutia"}])
try:
    rsc_label.rename(v, "Nove", hk)
except rsc_label.LabelError as problem:
    check(str(problem) == "dôvod odmietnutia" and f.calls == [], "zväzok je medzitým odmietnutý: povie sa dôvod")
for bad_id in ("sdb1 -x", "../sdb", "", "sdb1;rm", "-sdb1"):
    f = Fake()
    try:
        rsc_label.rename(dict(volume_of(f), id=bad_id), "Nove", f.hooks())
    except rsc_label.LabelError:
        pass
    check(f.calls == [], f"neplatné id {bad_id!r} sa odmietne bez volania")
f = Fake()
try:
    rsc_label.rename({k: x for k, x in volume_of(f).items() if k != "identity"}, "Nove", f.hooks())
except rsc_label.LabelError:
    pass
check(f.calls == [], "bez odtlačku sa nič nespustí")

# --- N2: výpis po odpojení zlyhá alebo je prázdny: zväzok sa pripojí znova a text je pravdivý -------------------------
for what, broken in (("výpis vyhodí chybu", lambda: (_ for _ in ()).throw(OSError("lsblk zlyhal"))), ("výpis je prázdny", lambda: ([], []))):
    for remount_fails in (False, True):
        f = Fake()
        v = volume_of(f)
        hk = f.hooks()
        good = hk.list
        hk.list = lambda: broken() if f.mount == "" else good()
        if remount_fails:
            f.fail["Mount"] = (1, "Error: GDBus.Error:org.freedesktop.UDisks2.Error.Failed: boom")
        try:
            rsc_label.rename(v, "Nove", hk)
            check(False, f"N2 ({what}): malo zlyhať")
        except rsc_label.LabelError as problem:
            text = str(problem)
            check(methods(f) == ["Unmount", "Mount"] and "nepodarilo overiť" in text and "nič sa nezmenilo" not in text.replace("meno sa nezmenilo", "")
                  and (("nepodarilo znova pripojiť" in text and "boom" in text) if remount_fails else ("znova pripojený" in text and f.mount)),
                  f"N2 ({what}, Mount {'zlyhá' if remount_fails else 'ide'}): bez zápisu, pokus o opätovné pripojenie, pravdivý text ({text})")
# skutočná zmena identity po odpojení: nič sa nepíše ani nepripája
f = Fake()
v = volume_of(f)
hk = f.hooks()
good = hk.list
hk.list = lambda: (lambda r: (r[0] and [dict(r[0][0], identity="ina")] + r[0][1:], r[1]))(good()) if f.mount == "" else good()
try:
    rsc_label.rename(v, "Nove", hk)
    check(False, "N2: iná identita po odpojení: malo zlyhať")
except rsc_label.LabelError as problem:
    check(methods(f) == ["Unmount"] and "nič sa nezmenilo" in str(problem), f"N2: iná identita po odpojení: nič sa nepíše ani nepripája ({methods(f)})")

# --- N8: nejasná chyba a výpis zlyhal: meno sa neuvádza ako „ostalo“ --------------------------------------------------
f = Fake(fstype="ext4")
v = volume_of(f)
hk = f.hooks()
good = hk.list
f.fail["SetLabel"] = (1, "Error: Timeout was reached")
hk.list = lambda: (_ for _ in ()).throw(OSError("x")) if "SetLabel" in methods(f) else good()
try:
    rsc_label.rename(v, "Nove", hk)
    check(False, "N8: malo zlyhať")
except rsc_label.LabelError as problem:
    check("nepodarilo overiť" in str(problem) and "ostalo" not in str(problem), f"N8: výpis zlyhal – povie sa, že meno sa nedalo overiť ({problem})")
f = Fake(fstype="ext4")
v = volume_of(f)
f.fail["SetLabel"] = (1, "Error: Timeout was reached")
try:
    rsc_label.rename(v, "Nove", f.hooks())
except rsc_label.LabelError as problem:
    check("Meno zväzku ostalo „FOTKY“" in str(problem), f"N8: výpis ide – meno ostalo „FOTKY“ ({problem})")

# --- N3: podprocesy gdbus idú vlastnou reláciou (Ctrl+C v termináli zasiahne len rscc) ----------------------------------
seen_kwargs = []
real_subprocess_run = subprocess.run
subprocess.run = lambda argv, **kw: (seen_kwargs.append(kw), subprocess.CompletedProcess(argv, 0, "", ""))[1]
try:
    rsc_wipe._run(["gdbus", "call"], 5)
finally:
    subprocess.run = real_subprocess_run
check(seen_kwargs and seen_kwargs[0].get("start_new_session") is True and os.name == "posix" or os.name != "posix", "N3: rsc_wipe._run (gdbus) štartuje s start_new_session=True na POSIX")
check(rsc_label.Hooks().run is rsc_wipe._run, "N3: premenovanie na Linuxe volá gdbus cez rsc_wipe._run")

# --- meno ako jeden prvok: úvodzovky, $(…), medzery, bodkočiarka; „-“ pred akýmkoľvek volaním ---------------------
for tricky in ["a b", "x;y", "$(id)", "a'b", 'a"b', "a`b`", "a\\b", "x y;$z", "Čižmy ľa", "a&b|c", "o'\\'", "~", "*"]:
    f = Fake("ext4")
    rsc_label.rename(volume_of(f), tricky[:16], f.hooks())
    sent = f.calls[0]
    expected = tricky[:16]
    check(sent[-2] == rsc_label.gvariant_string(expected) and _unquote(sent[-2]) == expected and len(sent) == 13 and f.label == expected,
          f"meno {tricky!r} ide ako jeden prvok s únikmi ({sent[-2]})")
for dash in ("-fs", " -rf", "--help", "-"):
    f = Fake("ext4")
    try:
        rsc_label.rename(volume_of(f), dash, f.hooks())
    except rsc_label.LabelError:
        pass
    check(f.calls == [], f"meno {dash!r} sa odmietne pred akýmkoľvek volaním")
try:
    rsc_label.gdbus_set_label_argv("sdb1", "-x")
    check(False, "gdbus_set_label_argv: -x malo zlyhať")
except rsc_label.LabelError:
    check(True, "gdbus_set_label_argv: meno s „-“ sa neposkladá")
try:
    rsc_label.gdbus_set_label_argv("sdb1/../x", "a")
    check(False, "gdbus_set_label_argv: zlý názov oddielu")
except rsc_wipe.WipeError:
    check(True, "gdbus_set_label_argv: názov oddielu sa overuje")
check(rsc_label.parse_mount_path("('/media/u/A B',)\n") == "/media/u/A B" and rsc_label.parse_mount_path("(,)") == "", "parse_mount_path")

# --- Windows ---------------------------------------------------------------------------------------------------
VOL1, VOL2 = "\\\\?\\Volume{11111111-1111-1111-1111-111111111111}\\", "\\\\?\\Volume{22222222-2222-2222-2222-222222222222}\\"


def wdisk(number=2, parts=None, bus="USB", system=False):
    return {"Number": number, "FriendlyName": "Kluc", "Model": "Cruzer", "Manufacturer": "SanDisk", "SerialNumber": "SN", "Size": 31 * GB,
            "BusType": bus, "IsBoot": system, "IsSystem": system, "IsReadOnly": False, "IsOffline": False, "PartitionStyle": "MBR",
            "Guid": "", "Signature": "123", "UniqueId": "U", "MediaType": "Unspecified", "DiskMediaType": "Removable Media",
            "PartitionsOk": True, "Partitions": parts or []}


def wpart(number, letter, label, fs, volume=VOL1, size=30 * GB):
    return {"PartitionNumber": number, "DriveLetter": letter, "Size": size, "Label": label, "FileSystem": fs, "Guid": "G%d" % number,
            "Type": "IFS", "GptType": "", "MbrType": "7", "VolumePath": volume, "VolumeSize": str(size - 1000)}


def wlist(label="FOTKY", fs="exFAT", letter="E", extra=None):
    return json.dumps([wdisk(2, [wpart(1, letter, label, fs)] + (extra or [])),
                       wdisk(0, [wpart(1, "C", "Windows", "NTFS", VOL2)], bus="SATA", system=True)])


def wbuild(text):
    gone: list = []
    devices = rsc_wipe.parse_windows(text, set(), gone)
    ok, refused = rsc_label.windows_volumes(devices, rsc_label._windows_extras(text))
    return ok, rsc_label.device_refusals(gone) + refused


wok, wref = wbuild(wlist())
check(len(wok) == 1 and wok[0]["id"] == "E:" and wok[0]["name"] == "FOTKY" and wok[0]["fs"] == "exfat" and wok[0]["volumePath"] == VOL1
      and wok[0]["title"].startswith("FOTKY · exFAT · 30.0 GB · Cruzer · E:"), f"Windows: zväzok E: ({wok and wok[0]['title']})")
check(rsc_label.WINDOWS_LABEL_LIST_SCRIPT != "" and "VolumePath=[string]$v.UniqueId" in rsc_label.WINDOWS_LABEL_LIST_SCRIPT
      and rsc_label.WINDOWS_LABEL_LIST_SCRIPT.startswith(rsc_wipe.WINDOWS_LIST_SCRIPT[:200]), "Windows: výpis je výpis vymazania + cesta zväzku")
nol, _ = wbuild(wlist(letter=""))
check(len(nol) == 1 and nol[0]["id"] == "2:1" and rsc_label.windows_root(nol[0]) == VOL1, "Windows: zväzok bez písmena sa adresuje cestou zväzku")
raw, _ = wbuild(wlist(fs="RAW"))
check(raw == [], "Windows: oddiel bez súborového systému (RAW) sa nenavrhuje")
refs, rrefs = wbuild(wlist(fs="ReFS"))
check(refs == [] and any("ReFS" in r["reason"] for r in rrefs), "Windows: ReFS sa odmietne s dôvodom")
check(not any(v["id"] == "C:" for v in wok) and rsc_label.find_volume(wok, "e")["id"] == "E:" and rsc_label.find_volume(wok, "E:\\")["id"] == "E:"
      and rsc_label.find_volume(wok, "FOTKY")["id"] == "E:" and rsc_label.find_volume(wok, "X:") is None, "Windows: systémový disk sa nenavrhuje; hľadanie podľa písmena a mena")
check(rsc_label.windows_root(wok[0]) == VOL1, "Windows: koreň zväzku je cesta zväzku (nie písmeno)")


class WinFake:
    def __init__(self, api=0, ps=(0, "", ""), label="FOTKY", fs="exFAT", letter="E"):
        self.label, self.fs, self.letter = label, fs, letter
        self.api_code, self.ps_result = api, ps
        self.api_calls: list = []
        self.ps_calls: list = []

    def listing(self):
        return wbuild(wlist(self.label, self.fs, self.letter))

    def hooks(self):
        hooks = rsc_label.Hooks()
        hooks.list = self.listing

        def api(root, name):
            self.api_calls.append((root, name))
            if self.api_code == 0:
                self.label = name
            return self.api_code

        def powershell(env):
            self.ps_calls.append(dict(env))
            code, out, err = self.ps_result
            if code == 0:
                self.label = env["RSC_LABEL_NAME"]
            return subprocess.CompletedProcess([], code, out, err)
        hooks.windows_api = api
        hooks.windows_powershell = powershell
        return hooks


w = WinFake()
wv = w.listing()[0][0]
r = rsc_label.rename(wv, "Dovolenka", w.hooks())
check(w.api_calls == [(VOL1, "Dovolenka")] and w.ps_calls == [] and r["ok"] and r["name"] == "Dovolenka" and r["newMount"] == "E:\\",
      f"Windows: SetVolumeLabelW na ceste zväzku, písmeno ostáva ({w.api_calls}, {r})")
for tricky in ["a b", "x;y", "$(id)", "a'b", "a`b`", "é", "';rm -rf;'"]:
    w = WinFake(api=1)   # API zlyhá → ide záložná cesta PowerShell
    rsc_label.rename(w.listing()[0][0], tricky, w.hooks())
    env = w.ps_calls[0]
    check(env["RSC_LABEL_NAME"] == tricky and env["RSC_LABEL_ID"] == VOL1 and env["RSC_LABEL_OLD"] == "FOTKY",
          f"Windows PowerShell: meno {tricky!r} ide len ako premenná prostredia")
script = rsc_label.WINDOWS_SET_SCRIPT
check(all(x not in script for x in ("FOTKY", "$(id)", "Dovolenka")) and "$env:RSC_LABEL_NAME" in script and "Set-Volume -NewFileSystemLabel $env:RSC_LABEL_NAME" in script
      and "Get-Volume -UniqueId $env:RSC_LABEL_ID" in script, "Windows: skript je pevný, meno aj id sú premenné prostredia")
check("%" not in script and "{0}" not in script and "format(" not in script, "Windows: skript nemá zástupné znaky na dosadenie")
try:
    w = WinFake()
    stale = w.listing()[0][0]
    w.label = "INE"
    rsc_label.rename(stale, "Nove", w.hooks())
    check(False, "Windows: zmenená identita malo zlyhať")
except rsc_label.LabelError as problem:
    check(w.api_calls == [] and w.ps_calls == [] and "nič sa nezmenilo" in str(problem), "Windows: zmenená identita – nič sa nezapíše")
w = WinFake(api=5, ps=(23, "", ""))
try:
    rsc_label.rename(w.listing()[0][0], "Nove", w.hooks())
    check(False, "Windows: odmietnutý prístup malo zlyhať")
except rsc_label.LabelError as problem:
    check("správca" in str(problem) and "nepovolil" in str(problem) and len(w.api_calls) == 1 and len(w.ps_calls) == 1, f"Windows: odmietnutý prístup – text o správcovi ({problem})")
w = WinFake(api=5, ps=(0, "", ""))
r = rsc_label.rename(w.listing()[0][0], "Nove", w.hooks())
check(r["ok"] and len(w.ps_calls) == 1, "Windows: API odmietlo, Set-Volume prešlo – úspech")
w = WinFake(api=87, ps=(1, "", "chyba disku\ndruhý riadok zlyhal"))
try:
    rsc_label.rename(w.listing()[0][0], "Nove", w.hooks())
    check(False, "Windows: iná chyba malo zlyhať")
except rsc_label.LabelError as problem:
    check("druhý riadok zlyhal" in str(problem) and "správca" not in str(problem), f"Windows: iná chyba sa povie pravdivo ({problem})")
w = WinFake(api=87, ps=(21, "", ""))
try:
    rsc_label.rename(w.listing()[0][0], "Nove", w.hooks())
    check(False, "Windows: zmena v skripte malo zlyhať")
except rsc_label.LabelError as problem:
    check("nič sa nezmenilo" in str(problem), "Windows: skript zistil zmenu zväzku – nič sa nezmenilo")
w = WinFake()
rsc_label.rename(dict(w.listing()[0][0]), "FOTKY", w.hooks())
check(w.api_calls == [], "Windows: rovnaké meno – nič sa nespustí")
w = WinFake(fs="FAT32", label="KLUC")
rsc_label.rename(w.listing()[0][0], "dovolenka", w.hooks())
check(w.api_calls == [(VOL1, "DOVOLENKA")], "Windows FAT32: veľkými písmenami")
w = WinFake()
try:
    rsc_label.rename(w.listing()[0][0], "-x", w.hooks())
except rsc_label.LabelError:
    pass
check(w.api_calls == [] and w.ps_calls == [], "Windows: meno s „-“ sa odmietne pred volaním")
env = rsc_label.windows_set_env(wok[0], "Nove")
check(set(env) == {"RSC_LABEL_ID", "RSC_LABEL_OLD", "RSC_LABEL_FS", "RSC_LABEL_SIZE", "RSC_LABEL_NAME"} and env["RSC_LABEL_FS"] == "exFAT", "Windows: premenné prostredia záložného skriptu")

# --- macOS: jadro appky ---------------------------------------------------------------------------------------------
TOKEN = "a" * 64
MAC_LIST = json.dumps({"volumes": [{"id": "disk4s1", "device": "disk4", "media": "DataTraveler", "name": "FOTKY", "fs": "exfat", "fsTitle": "exFAT",
                                    "size": 31 * GB, "mountPoint": "/Volumes/FOTKY", "title": "FOTKY · exFAT · 31 GB · DataTraveler · disk4s1", "identity": TOKEN},
                                   {"id": "bad id", "identity": TOKEN}, {"id": "disk5s1", "identity": "zly"}],
                       "refused": [{"id": "disk4s2", "name": "N", "reason": "NTFS macOS vie len čítať – zväzok sa tu premenovať nedá."}]})
mok, mref = rsc_label.parse_mac(MAC_LIST)
check(len(mok) == 1 and mok[0]["platform"] == "mac" and mok[0]["id"] == "disk4s1" and mok[0]["identity"] == TOKEN and mok[0]["mountPoint"] == "/Volumes/FOTKY"
      and mref == [{"id": "disk4s2", "name": "N", "reason": "NTFS macOS vie len čítať – zväzok sa tu premenovať nedá.", "unformatted": False}], "macOS: --label-list sa prečíta (neplatné záznamy sa zahodia)")
check(rsc_label.parse_mac("nie json") == ([], []) and rsc_label.parse_mac("[]") == ([], []), "macOS: zlý výstup jadra = prázdny zoznam")
engine_calls: list = []


def fake_engine(stdout, code=0):
    def run(argv):
        engine_calls.append(list(argv))
        return subprocess.CompletedProcess(argv, code, stdout, "")
    return run


rsc_label.ENGINE = __file__   # súbor existuje; nikdy sa nespustí (hook ho nahrádza)
hk = rsc_label.Hooks()
hk.engine_run = fake_engine(json.dumps({"ok": True, "name": "Novemeno", "mountPoint": "/Volumes/Novemeno"}))
r = rsc_label.rename(mok[0], " Novemeno ", hk)
check(engine_calls == [[__file__, "--label-device", "disk4s1", "Novemeno", TOKEN]] and r["name"] == "Novemeno" and r["newMount"] == "/Volumes/Novemeno"
      and r["oldMount"] == "/Volumes/FOTKY", f"macOS: presný argv --label-device a výsledok ({engine_calls})")
engine_calls.clear()
hk.engine_run = fake_engine(json.dumps({"ok": False, "error": "Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nezmenilo. Vyberte ho znova.", "needsAdmin": False}), 1)
try:
    rsc_label.rename(mok[0], "Nove", hk)
    check(False, "macOS: chyba jadra malo zlyhať")
except rsc_label.LabelError as problem:
    check("nič sa nezmenilo" in str(problem), "macOS: chyba jadra sa odovzdá používateľovi")
engine_calls.clear()
hk.engine_run = fake_engine("")
try:
    rsc_label.rename(mok[0], "Nove", hk)
except rsc_label.LabelError as problem:
    check(str(problem) == "Premenovanie sa nepodarilo.", "macOS: prázdny výstup jadra = „Premenovanie sa nepodarilo.“")
engine_calls.clear()
hk.engine_run = fake_engine("{}")
for bad in ("-fs", "", "a/b", "x" * 40):
    try:
        rsc_label.rename(dict(mok[0], fs="msdos"), bad, hk)
    except rsc_label.LabelError:
        pass
check(engine_calls == [], "macOS: zlé meno sa odmietne pred volaním jadra")
check(rsc_label.parse_mac(json.dumps({"volumes": [dict(json.loads(MAC_LIST)["volumes"][0], id="disk4s1 -x")]}))[0] == [], "macOS: neplatné id sa zahodí")
rsc_label.ENGINE = None
check(rsc_label.valid_id("mac", "disk4s1") and not rsc_label.valid_id("mac", "disk4s1 -x") and rsc_label.valid_id("windows", "E:")
      and rsc_label.valid_id("windows", "2:1") and not rsc_label.valid_id("windows", "E:\\x") and rsc_label.valid_id("linux", "mmcblk0p1")
      and not rsc_label.valid_id("linux", "sdb1/x"), "platnosť id podľa systému")

# --- L1/L2/L3: prerušenie, časový limit, iné zariadenie po odpojení ---------------------------------------------------------
class Scripted(Fake):
    """Fake, ktorému sa dá predpísať, čo urobí ktorá metóda: ("timeout", skutočne vykonať?), ("raise", výnimka), ("after", funkcia)."""

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.script: dict = {}
        self.timeouts: list = []

    def run(self, argv, timeout=60):
        method = argv[argv.index("--method") + 1].rsplit(".", 1)[-1]
        self.timeouts.append((method, timeout, argv[argv.index("--timeout") + 1] if "--timeout" in argv else None))
        step = self.script.get(method)
        if step is None:
            return super().run(argv, timeout)
        kind, arg = step
        if kind == "timeout":
            if arg:
                super().run(argv, timeout)   # UDisks to napokon dokončí
            else:
                self.calls.append(list(argv))
            raise subprocess.TimeoutExpired(argv, timeout)
        if kind == "raise":
            self.calls.append(list(argv))
            del self.script[method]   # len raz (druhý pokus o pripojenie už prejde)
            raise arg
        if kind == "gdbus-timeout":   # gdbus sám skončí s „Timeout was reached“
            if arg:
                super().run(argv, timeout)
            else:
                self.calls.append(list(argv))
            return subprocess.CompletedProcess(argv, 1, "", "Error: Timeout was reached")
        if kind == "after":
            result = super().run(argv, timeout)
            arg(self)
            return result
        raise AssertionError(kind)


f = Scripted()
rsc_label.rename(volume_of(f), "Nove", f.hooks())
check(all(t == "120" and w == 150 for _m, w, t in f.timeouts), f"gdbus Unmount/SetLabel/Mount majú --timeout 120 a limit podprocesu 150 s ({f.timeouts})")
check(rsc_label.RUN_TIMEOUT > rsc_label.GDBUS_TIMEOUT, "limit podprocesu je dlhší než --timeout gdbus")
# L1: Ctrl+C (KeyboardInterrupt) po odpojení: zväzok sa pripojí znova a výnimka ide ďalej
for step in ("SetLabel", "Mount"):
    f = Scripted()
    f.script[step] = ("raise", KeyboardInterrupt())
    interrupted = False
    try:
        rsc_label.rename(volume_of(f), "Nove", f.hooks())
    except KeyboardInterrupt:
        interrupted = True
    check(interrupted and f.mount and methods(f)[-1] == "Mount", f"L1: prerušenie počas {step}: zväzok je znova pripojený a výnimka ide ďalej ({methods(f)}, {f.mount!r})")
f = Scripted()
f.script["Unmount"] = ("raise", KeyboardInterrupt())
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
except KeyboardInterrupt:
    pass
check(methods(f) == ["Unmount", "Mount"], f"L1: prerušenie počas odpájania sa tiež skúsi vrátiť do pripojeného stavu ({methods(f)})")
f = Scripted()
f.script["SetLabel"] = ("raise", SystemExit(2))
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
except SystemExit:
    pass
check(f.mount and methods(f)[-1] == "Mount", "L1: aj SystemExit (BaseException) zväzok znova pripojí")
# L2: odpojenie vyprší, no UDisks ho dokončí: pokračuje sa a na konci je zväzok pripojený
f = Scripted()
f.script["Unmount"] = ("timeout", True)
r = rsc_label.rename(volume_of(f), "Nove", f.hooks())
check(methods(f) == ["Unmount", "SetLabel", "Mount"] and r["name"] == "Nove" and f.mount, f"L2: vypršané odpojenie, ktoré UDisks dokončil, nezastaví premenovanie ({methods(f)})")
f = Scripted()
f.script["Unmount"] = ("gdbus-timeout", True)
r = rsc_label.rename(volume_of(f), "Nove", f.hooks())
check(methods(f) == ["Unmount", "SetLabel", "Mount"] and r["name"] == "Nove", "L2: „Timeout was reached“ pri odpojení, ktoré prebehlo, nezastaví premenovanie")
# odpojenie vyprší a zväzok ostal pripojený: nič sa nezmenilo, SetLabel sa nevolá
f = Scripted()
f.script["Unmount"] = ("timeout", False)
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(False, "L2: vypršané odpojenie bez odpojenia malo zlyhať")
except rsc_label.LabelError as problem:
    check(methods(f) == ["Unmount"] and "Nič sa nezmenilo" in str(problem) and "časový limit" in str(problem) and f.mount, f"L2: zväzok ostal pripojený, nič sa nezmenilo ({problem})")
# SetLabel vyprší, no meno sa zmenilo: úspech (a pripojí sa)
for kind in ("timeout", "gdbus-timeout"):
    f = Scripted()
    f.script["SetLabel"] = (kind, True)
    r = rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(r["ok"] and r["name"] == "Nove" and methods(f) == ["Unmount", "SetLabel", "Mount"] and f.mount, f"L2: SetLabel vypršal ({kind}), meno je už nové: úspech a zväzok pripojený")
# SetLabel vyprší a meno sa nezmenilo: pravdivý stav (meno ostalo, zväzok znova pripojený)
f = Scripted()
f.script["SetLabel"] = ("timeout", False)
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(False, "L2: vypršaný SetLabel bez zmeny malo zlyhať")
except rsc_label.LabelError as problem:
    check("ostalo „FOTKY“" in str(problem) and "znova pripojený" in str(problem) and methods(f) == ["Unmount", "SetLabel", "Mount"] and f.mount,
          f"L2: meno ostalo FOTKY, zväzok je znova pripojený a text to hovorí ({problem})")
# pripojenie vyprší, no pripojilo sa: žiadna poznámka „pripojte ručne“
f = Scripted()
f.script["Mount"] = ("timeout", True)
r = rsc_label.rename(volume_of(f), "Nove", f.hooks())
check(r["ok"] and not r["note"] and r["newMount"] == f.mount, f"L2: vypršané pripojenie, ktoré prebehlo: bez poznámky ({r})")
f = Scripted()
f.script["Mount"] = ("timeout", False)
r = rsc_label.rename(volume_of(f), "Nove", f.hooks())
check(r["ok"] and "Pripojte ho ručne" in r["note"] and r["newMount"] == "", "L2: vypršané pripojenie, ktoré neprebehlo: poznámka „pripojte ručne“")
# L3: po odpojení sa zariadenie zmenilo (iný odtlačok): žiadny SetLabel, žiadne pripájanie
f = Scripted()
f.script["Unmount"] = ("after", lambda fk: setattr(fk, "label", "INY"))
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
    check(False, "L3: zmenené zariadenie po odpojení malo zlyhať")
except rsc_label.LabelError as problem:
    check(methods(f) == ["Unmount"] and "medzičasom zmenilo alebo odpojilo" in str(problem) and "Vyberte ho znova" in str(problem),
          f"L3: iné zariadenie po odpojení: bez SetLabel a bez Mount ({methods(f)}, {problem})")
f = Scripted()
f.script["Unmount"] = ("after", lambda fk: setattr(fk, "fstype", "vfat"))
try:
    rsc_label.rename(volume_of(f), "Nove", f.hooks())
except rsc_label.LabelError:
    pass
check(methods(f) == ["Unmount"], "L3: zmena systému súborov po odpojení: nič sa nepíše")
f = Scripted()
hk = f.hooks()
state_list = {"n": 0}
real_listing = f.listing


def vanishing():
    state_list["n"] += 1
    return real_listing() if state_list["n"] <= 1 else ([], [])
hk.list = vanishing
try:
    rsc_label.rename(volume_of(f), "Nove", hk)
except rsc_label.LabelError as problem:
    check(methods(f) == ["Unmount", "Mount"] and "nepodarilo overiť" in str(problem), "L3: výpis po odpojení prázdny: bez SetLabel, zväzok sa skúsi pripojiť znova (N2)")
# L3: odtlačok nezávisí od prípojných bodov (odpojený = ten istý zväzok)
f = Fake()
before_unmount = volume_of(f)["identity"]
f.mount = ""
check(volume_of(f)["identity"] == before_unmount, "L3: odtlačok po odpojení sa nemení")

# --- L5: systémové oddiely sa neponúkajú ------------------------------------------------------------------------------------
ESP, MSR, REC, BIOS = ("c12a7328-f81f-11d2-ba4b-00a0c93ec93b", "e3c9e316-0b5c-4db8-817d-f92df00215ae",
                       "de94bba4-06d1-4d40-a16a-bfd50179d6ac", "21686148-6449-6e6f-744e-656564454649")
text = lsblk(extra=[part("sdb2", GB, [], "EFI", "vfat"), part("sdb3", GB, [], "RECOVERY", "ntfs"), part("sdb4", GB, [], "MSR", "ntfs"),
                    part("sdb5", GB, [], "BIOS", "ext4"), part("sdb6", GB, [], "OBYC", "ext4")])
gone = []
devs = rsc_wipe.parse_lsblk(text, sd_types={}, refused=gone)
ok5, ref5 = rsc_label.linux_volumes(devs, text, {"sdb2": ESP, "sdb3": REC.upper(), "sdb4": "{%s}" % MSR, "sdb5": BIOS, "sdb6": "0fc63daf-8483-4772-8e79-3d69d8477de4"})
check({v["id"] for v in ok5} == {"sdb1", "sdc", "sdb6"}, f"L5: ESP, obnova, rezerva Microsoftu a BIOS boot sa neponúkajú ({sorted(v['id'] for v in ok5)})")
check(all(any(r["id"] == i and "Systémový oddiel (EFI/obnova)" in r["reason"] for r in ref5) for i in ("sdb2", "sdb3", "sdb4", "sdb5")),
      "L5: v zozname „nedá sa premenovať“ je dôvod „Systémový oddiel (EFI/obnova) – nepremenúva sa.“")
ok5, ref5 = rsc_label.linux_volumes(devs, text, {"sdb2": "0xef", "sdb6": "0x83"})
check("sdb2" not in {v["id"] for v in ok5} and "sdb6" in {v["id"] for v in ok5}, "L5: MBR typ 0xEF je systémový, 0x83 nie")
ok5, _r = rsc_label.linux_volumes(devs, text)
check("sdb2" in {v["id"] for v in ok5}, "L5: bez údaja o type sa oddiel neodmieta (nehádame)")
check(rsc_label.parse_parttypes(json.dumps({"blockdevices": [{"name": "sdb", "parttype": None, "children": [{"name": "sdb1", "parttype": ESP.upper()},
      {"name": "sdb2", "parttype": "0xef"}, {"name": "sdb3", "parttype": None}]}]})) == {"sdb1": ESP, "sdb2": "0xef"}
      and rsc_label.parse_parttypes("nie json") == {} and rsc_label.parse_parttypes("[]") == {}, "L5: parse_parttypes (vnorené oddiely, malé písmená, chyba = prázdne)")
orig_run = subprocess.run
asked = []


def fake_lsblk_run(argv, **kwargs):
    asked.append(list(argv))
    return subprocess.CompletedProcess(argv, 0, json.dumps({"blockdevices": [{"name": "sdb", "children": [{"name": "sdb2", "parttype": ESP}]}]}), "")
subprocess.run = fake_lsblk_run
try:
    got = rsc_label._lsblk_parttypes()
finally:
    subprocess.run = orig_run
check(got == {"sdb2": ESP} and asked and "PARTTYPE" in asked[0][-1] and asked[0][0] == "lsblk", "L5: typy oddielov sa zisťujú samostatným volaním lsblk (NAME,PARTTYPE)")
# Windows: GptType / MbrType
V3, V4, V5 = ("\\\\?\\Volume{%s}\\" % (str(n) * 8 + "-" + (str(n) * 4 + "-") * 3 + str(n) * 12) for n in (3, 4, 5))
wesp = dict(wpart(2, "", "EFI", "FAT32", V3, GB), GptType="{%s}" % ESP, MbrType="")
wrec = dict(wpart(3, "", "Recovery", "NTFS", V4, GB), GptType="{%s}" % REC, MbrType="")
wmbr = dict(wpart(4, "", "EFIMBR", "FAT32", V5, GB), GptType="", MbrType="239")
wok5, wref5 = wbuild(wlist(extra=[wesp, wrec, wmbr]))
check({v["id"] for v in wok5} == {"E:"} and all(any("Systémový oddiel" in r["reason"] for r in wref5 if r["name"] == n) for n in ("EFI", "Recovery", "EFIMBR")),
      f"L5 Windows: EFI, obnova a MBR 0xEF sa odmietnu s dôvodom ({[v['id'] for v in wok5]}, {wref5})")

# --- pomocné ---------------------------------------------------------------------------------------------------------
check(rsc_label.follow_path("/media/u/FOTKY/a/b", "/media/u/FOTKY", "/media/u/NOVE") == "/media/u/NOVE/a/b"
      and rsc_label.follow_path("/media/u/FOTKY", "/media/u/FOTKY", "/media/u/NOVE") == "/media/u/NOVE"
      and rsc_label.follow_path("/media/u/FOTKY2/a", "/media/u/FOTKY", "/media/u/NOVE") is None
      and rsc_label.follow_path("/home/u", "/media/u/FOTKY", "/media/u/NOVE") is None and rsc_label.follow_path("/a", "", "/b") is None
      and rsc_label.follow_path("/media/u/FOTKY/a", "/media/u/FOTKY", "") is None, "follow_path: panely idú pod nový prípojný bod")
check(rsc_label.find_volume(ok, "sdb1")["id"] == "sdb1" and rsc_label.find_volume(ok, "/dev/sdb1")["id"] == "sdb1" and rsc_label.find_volume(ok, "FOTKY")["id"] == "sdb1"
      and rsc_label.find_volume(ok, "/media/u/STARY")["id"] == "sdc" and rsc_label.find_volume(ok, "nic") is None and rsc_label.find_volume(ok, "") is None, "find_volume: id, cesta, meno, prípojný bod")

# Zariadenie bez zväzku: „nie je naformátované“ len keď žiadny oddiel nemá súborový systém.
_t = json.dumps({"blockdevices": [disk("sdf", 8 * GB, model="Prazdny", children=[]),
                                  disk("sdg", 8 * GB, model="BezFS", children=[part("sdg1", 8 * GB, [], None, None)]),
                                  disk("sdh", 8 * GB, model="Swap", children=[part("sdh1", 8 * GB, [], None, "swap")])]})
_ok, _ref, _gone = build(_t)
_un = sorted(r["name"] for r in _ref if r.get("unformatted"))
check(not _ok and _un == ["BezFS", "Prazdny"], "Linux: prázdne zariadenie a oddiel bez súborového systému = nenaformátované, swap nie (%s)" % _un)
_wok, _wref = wbuild(json.dumps([wdisk(2, [wpart(1, "", "", "")]), wdisk(3, [])]))
check(not _wok and sum(1 for r in _wref if r.get("unformatted")) == 2, "Windows: zariadenie bez zväzku a so surovým oddielom = nenaformátované")
_mok, _mref = rsc_label.parse_mac(json.dumps({"volumes": [], "refused": [{"id": "", "name": "X", "reason": "r", "unformatted": True},
                                                                          {"id": "", "name": "Y", "reason": "r", "unformatted": "yes"}]}))
check([r["unformatted"] for r in _mref] == [True, False], "macOS: príznak unformatted len pri true")

print("Zlyhalo: %d" % failed if failed else "Všetko prešlo.")
sys.exit(1 if failed else 0)
