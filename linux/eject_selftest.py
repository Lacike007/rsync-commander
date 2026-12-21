"""Test vysunutia disku so všetkými zväzkami toho istého disku (rsc_devices.EjectGroup) – len pevné výpisy lsblk a
predstierané udisksctl; nič sa nikam nevysúva ani nepripája. Spúšťa scripts/test.sh."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from rsc_devices import EjectGroup  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


def part(name, mount=None, **extra):
    return {"name": name, "type": "part", "mountpoints": [mount], **extra}


LSBLK = json.dumps({"blockdevices": [
    {"name": "sda", "type": "disk", "rm": False, "hotplug": False, "mountpoints": [None], "children": [
        part("sda1", "/boot/efi"), part("sda2", "/")]},
    {"name": "sdb", "type": "disk", "rm": False, "hotplug": True, "mountpoints": [None], "children": [
        part("sdb1", "/media/u/TimeMachine"), part("sdb2", "/media/u/Lab"),
        part("sdb3", "/media/u/Prenos")]},
    {"name": "sdc", "type": "disk", "rm": "1", "hotplug": "1", "mountpoints": [None], "children": [part("sdc1", "/media/u/Kluc")]},
]})

disk, others = EjectGroup.linux_siblings(LSBLK, "/media/u/Lab")
check(disk == "sdb" and [o["title"] for o in others] == ["Prenos", "TimeMachine"], "Lab: súrodenci")
check(EjectGroup._device_path({"name": "luks-x", "type": "crypt"}) == "/dev/mapper/luks-x", "zariadenie šifrovaného zväzku: /dev/mapper/NAME")
for kind in ("crypt", "lvm"):
    mapped = json.loads(LSBLK)
    mapped["blockdevices"][1]["children"][2] = {"name": "sdb3", "type": "part", "mountpoints": [None], "children": [
        {"name": "m-x", "type": kind, "mountpoints": ["/media/u/Prenos"]}]}
    check(EjectGroup.linux_group(json.dumps(mapped), "/media/u/Lab") == ("", []), f"pripojený {kind} potomok: bez skupiny")
check(EjectGroup.linux_siblings(LSBLK, "/media/u/Kluc") == ("sdc", []), "kľúč s jedným zväzkom: bez ponuky (starý lsblk s reťazcami)")
check(EjectGroup.linux_siblings(LSBLK, "/")[1] == [] and EjectGroup.linux_siblings(LSBLK, "/boot/efi")[1] == [], "systémový disk: bez ponuky")
check(EjectGroup.linux_siblings(LSBLK, "/media/u/Neexistuje") == ("", []), "neznámy zväzok: bez ponuky")
check(EjectGroup.linux_siblings("nie je json", "/media/u/Lab") == ("", []), "poškodený výpis: bez ponuky")
# 2: čo i len jeden pripojený zväzok disku mimo vymeniteľných koreňov (vnorený, swap, /home…) = bez skupiny
for bad in ("/home/data", "/", "/boot", "[SWAP]", "/var/lib/x"):
    mixed = json.loads(LSBLK)
    mixed["blockdevices"][1]["children"].append(part("sdb4", bad))
    check(EjectGroup.linux_siblings(json.dumps(mixed), "/media/u/Lab") == ("", []), f"zväzok {bad} na disku: bez skupiny")
nested = json.loads(LSBLK)
nested["blockdevices"][1]["children"].append({"name": "vg-root", "type": "lvm", "mountpoints": ["/"]})
check(EjectGroup.linux_siblings(json.dumps(nested), "/media/u/Lab") == ("", []), "vnorený LVM zväzok v systéme: bez skupiny")
check(len(EjectGroup.linux_siblings(LSBLK, "/media/u/Lab")[1]) == 2, "všetko pod /media: skupina je")
# 4: cesty zariadení z lsblk PATH, inak /dev/mapper/NAME pre crypt/lvm
withpath = json.loads(LSBLK)
withpath["blockdevices"][1]["children"][0]["path"] = "/dev/disk/x/sdb1"
check(any(o["device"] == "/dev/disk/x/sdb1" for o in EjectGroup.linux_siblings(json.dumps(withpath), "/media/u/Lab")[1]), "stĺpec PATH má prednosť")
check(any(o["device"] == "/dev/sdb1" for o in EjectGroup.linux_siblings(LSBLK, "/media/u/Lab")[1]), "bez PATH: /dev/NAME pre oddiel")
# 3: po potvrdení sa skupina porovná znova
disk0, group0 = EjectGroup.linux_group(LSBLK, "/media/u/Lab")
check(len(group0) == 3 and EjectGroup.same_group(disk0, group0, *EjectGroup.linux_group(LSBLK, "/media/u/Lab")), "znova zistená skupina je tá istá")
gone = json.loads(LSBLK); gone["blockdevices"][1]["children"].pop(0)
check(not EjectGroup.same_group(disk0, group0, *EjectGroup.linux_group(json.dumps(gone), "/media/u/Lab")), "zväzok zmizol: nič sa nevysunie")
renamed = json.loads(LSBLK); renamed["blockdevices"][1]["children"][0]["name"] = "sdb7"
check(not EjectGroup.same_group(disk0, group0, *EjectGroup.linux_group(json.dumps(renamed), "/media/u/Lab")), "iné zariadenie: nič sa nevysunie")
check(not EjectGroup.same_group(disk0, group0, "sdc", group0), "iný disk: nič sa nevysunie")
check(not EjectGroup.same_group(disk0, group0, *EjectGroup.linux_group("zle", "/media/u/Lab")), "výpis zlyhal: nič sa nevysunie")

calls: list[list[str]] = []
good = EjectGroup.linux_eject_all([{"device": "sdb2", "title": "Lab"}, {"device": "sdb1", "title": "TimeMachine"}], "sdb",
                                  lambda argv: (calls.append(argv) or (0, "")))
check(good == ([], "", []) and calls[-1] == ["udisksctl", "power-off", "-b", "/dev/sdb"] and len(calls) == 3, "odpojí všetky, potom vypne disk raz")
calls.clear()
busy = EjectGroup.linux_eject_all([{"device": "sdb2", "title": "Lab"}, {"device": "sdb1", "title": "TimeMachine"}], "sdb",
                                  lambda argv: (calls.append(argv) or (1 if argv[-1] == "/dev/sdb2" else 0, "busy")))
check(busy == (["Lab"], "", []) and not any(c[1] == "power-off" for c in calls), "používaný zväzok: pomenuje sa, disk sa nevypne")
check([c[1:] for c in calls] == [["unmount", "-b", "/dev/sdb2"], ["unmount", "-b", "/dev/sdb1"], ["mount", "-b", "/dev/sdb1"]],
      "späť sa pripoja len zväzky odpojené nami; používaný nie")
calls.clear()
nb2 = EjectGroup.linux_eject_all([{"device": "sdb1", "title": "A"}, {"device": "sdb2", "title": "B"}, {"device": "sdb3", "title": "C"}], "sdb",
                                 lambda argv: (calls.append(argv) or (1 if argv[-1] == "/dev/sdb3" or (argv[1] == "mount" and argv[-1] == "/dev/sdb2") else 0, "x")))
check(nb2 == (["C"], "", ["B"]) and [c[-1] for c in calls if c[1] == "mount"] == ["/dev/sdb1", "/dev/sdb2"], "zlyhanie pripojenia späť sa vráti")
calls.clear()
pf = EjectGroup.linux_eject_all([{"device": "sdb1", "title": "A"}, {"device": "sdb2", "title": "B"}], "sdb",
                                lambda argv: (calls.append(argv) or (1 if argv[1] == "power-off" or (argv[1] == "mount" and argv[-1] == "/dev/sdb2") else 0, "zle")))
check(pf == ([], "zle", ["B"]) and [c[-1] for c in calls if c[1] == "mount"] == ["/dev/sdb1", "/dev/sdb2"],
      "vypnutie zlyhalo: zväzky sa pripoja späť, neúspešné sa vrátia")
check(not any("force" in " ".join(c) or "-f" in c for c in calls), "nikdy násilne")
check(EjectGroup.linux_eject_all([], "sdb", lambda argv: (1, "chyba")) == ([], "chyba", []), "chyba vypnutia sa vráti")

# Windows: WindowsEject.group je čistá funkcia nad výpisom zväzkov; veto_reason dáva preložené vety
from rsc_devices import WindowsEject  # noqa: E402
vol = lambda letter, disk, removable=True, virtual=False, label="": {"letter": letter, "label": label, "disk": disk, "removable": removable, "virtual": virtual}  # noqa: E731
WV = [vol("C", 0, False, label="Windows"), vol("D", 0, False), vol("E", 2, label="Lab"), vol("G", 2, label="Dáta"), vol("F", 2, label="Prenos"),
      vol("H", 3, label="Kluc"), vol("I", None, label="Neznamy"), vol("J", 5, virtual=True, label="VHD1"), vol("K", 5, virtual=True, label="VHD2")]
check(WindowsEject.group(WV, "E") == (2, [WV[2], WV[4], WV[3]]), "Windows: USB disk s tromi písmenami, zoradené podľa písmena")
check(WindowsEject.group(WV, "f:\\")[0] == 2 and len(WindowsEject.group(WV, "f:\\")[1]) == 3, "Windows: písmeno aj ako koreň, malé písmeno")
check(WindowsEject.group(WV, "H") == (3, [WV[5]]), "Windows: kľúč s jedným písmenom")
check(WindowsEject.group(WV, "I") == (None, [WV[6]]), "Windows: neznámy disk – len kliknutý, bez disku")
check(WindowsEject.group(WV, "C") == (None, [WV[0]]) and WindowsEject.group(WV, "D") == (None, [WV[1]]), "Windows: systémový disk sa nezoskupuje")
check(WindowsEject.group(WV, "J") == (5, [WV[7], WV[8]]) and WindowsEject.group(WV, "J")[1][0]["virtual"], "Windows: virtuálny disk, obe písmená")
check(WindowsEject.group(WV, "Z") == (None, []) and WindowsEject.group([], "E") == (None, []), "Windows: neznáme písmeno")
check(WindowsEject.VETO_OUTSTANDING_OPEN == 5 and WindowsEject.VETO_WINDOWS_SERVICE == 4 and WindowsEject.VETO_INSUFFICIENT_RIGHTS == 12, "Windows: čísla PNP_VETO_TYPE")
check("otvorený súbor" in WindowsEject.veto_reason(5) and "otvorený súbor" in WindowsEject.veto_reason(2), "veto: otvorený súbor")
check(WindowsEject.veto_reason(3, "Prehrávač") == "Používa ho: Prehrávač" and WindowsEject.veto_reason(4, "Indexer").endswith("Indexer"), "veto: aplikácia/služba sa pomenuje")
check("otvorený súbor" in WindowsEject.veto_reason(3, ""), "veto: aplikácia bez mena")
check(all(WindowsEject.veto_reason(v) == "Windows tento disk teraz nedovolí vysunúť." for v in (0, 1, 6, 7, 8, 9, 10, 11, 12)), "veto: ostatné = všeobecná veta")
try:
    WindowsEject.volumes()
    check(sys.platform == "win32", "volumes() mimo Windowsu zlyhá")
except OSError:
    check(sys.platform != "win32", "volumes() mimo Windowsu hlási OSError a modul sa dá importovať")

# 10: _translations nesmie pri chybe l10n.json vrátiť anglické reťazce; anglické texty patria do slovníka EN
src = (Path(__file__).resolve().parent / "rsync_commander.py").read_text(encoding="utf-8")
check('_TRANSLATIONS["_"] = {}\n' in src, "_translations: výnimka vráti prázdny slovník")
l10n = json.loads((Path(__file__).resolve().parent / "l10n.json").read_text(encoding="utf-8"))
for key in ("Na tom istom disku sú ďalšie zväzky", "Vysunúť všetky", "Len „%s“", "Disky sa medzitým zmenili, preto sa nič nevysunulo. Skúste to znova.",
            "Na zväzku „%s“ práve beží úloha, preto sa disk nevysunie so všetkými zväzkami.",
            "Windows vysunie celé zariadenie naraz, spolu s týmito zväzkami:\n\n", "Niektorý program má na disku otvorený súbor alebo priečinok.",
            "Windows tento disk teraz nedovolí vysunúť.", "Používa ho: %s", "Disk sa nedá vysunúť, lebo sa s ním práve pracuje.",
            "Zatvorte, čo z disku máte otvorené, alebo ukončite tú aplikáciu, a skúste to znova."):
    check(f'    "{key}":'.replace("\n", "\\n") in src.split("\nEN = {", 1)[1].split("\n}\n", 1)[0], f"slovník EN má: {key[:30]}")
    check(all(key.replace("%s", "%@") in l10n[lang] for lang in ("fr", "es", "cs", "pl")), f"l10n.json má: {key[:30]}")
# 1: zväzok so súrodencom, na ktorom beží úloha, sa nevysúva (Pane._group_idle)
check("def _group_idle" in src and "tasks_on(v[\"mount\"])" in src, "každý zväzok skupiny sa kontroluje na bežiace úlohy")
check("same_group(disk, volumes, now_disk, now)" in src, "po potvrdení sa skupina zisťuje znova")

# kto drží disk (Linux, falošný /proc)
import os, tempfile  # noqa: E401,E402
with tempfile.TemporaryDirectory() as fake:
    def proc_entry(pid, comm, cwd, fds):
        base = os.path.join(fake, pid)
        os.makedirs(os.path.join(base, "fd"))
        Path(base, "comm").write_text(comm + "\n")
        os.symlink(cwd, os.path.join(base, "cwd"))
        os.symlink("/", os.path.join(base, "root"))
        for i, target in enumerate(fds):
            os.symlink(target, os.path.join(base, "fd", str(i)))
    proc_entry("101", "vlc", "/home/u", ["/media/u/Lab/film.mkv", "/dev/null"])
    proc_entry("102", "bash", "/media/u/Prenos/x", [])
    proc_entry("103", "vlc", "/media/u/Lab", [])
    proc_entry("104", "nano", "/home/u", ["/media/u/Lab2/a.txt"])
    os.makedirs(os.path.join(fake, "self"))
    check(EjectGroup.linux_users(["/media/u/Lab"], proc=fake) == ["vlc"], "Linux: program s otvoreným súborom, bez opakovania, nie podobné meno Lab2")
    check(sorted(EjectGroup.linux_users(["/media/u/Lab/", "/media/u/Prenos"], proc=fake)) == ["bash", "vlc"], "Linux: aktuálny priečinok tiež drží disk")
    check(EjectGroup.linux_users(["/media/u/Iny"], proc=fake) == [], "Linux: nič nedrží")
check("VMware" in EjectGroup.busy_text(["VMware"]) and EjectGroup.busy_text([]) != "", "text o používanom disku")

print("ok" if not failed else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
