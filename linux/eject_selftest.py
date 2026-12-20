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
        {"name": "sdb3", "type": "part", "mountpoints": [None], "children": [
            {"name": "luks-x", "type": "crypt", "mountpoints": ["/media/u/Prenos"]}]}]},
    {"name": "sdc", "type": "disk", "rm": "1", "hotplug": "1", "mountpoints": [None], "children": [part("sdc1", "/media/u/Kluc")]},
]})

disk, others = EjectGroup.linux_siblings(LSBLK, "/media/u/Lab")
check(disk == "sdb" and [o["title"] for o in others] == ["Prenos", "TimeMachine"], "Lab: súrodenci, aj za šifrovaním")
check(others and others[0]["device"] == "/dev/mapper/luks-x", "zariadenie šifrovaného zväzku: /dev/mapper/NAME")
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
nested["blockdevices"][1]["children"][2]["children"].append({"name": "vg-root", "type": "lvm", "mountpoints": ["/"]})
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
check(not any("force" in " ".join(c) or "-f" in c for c in calls), "nikdy násilne")
check(EjectGroup.linux_eject_all([], "sdb", lambda argv: (1, "chyba")) == ([], "chyba", []), "chyba vypnutia sa vráti")

parts = [{"disk": 2, "letter": "E", "label": "Lab", "removable": True}, {"disk": 2, "letter": "F", "label": "Prenos", "removable": True},
         {"disk": 0, "letter": "C", "label": "Windows", "removable": False}, {"disk": 2, "letter": "", "label": "bez písmena", "removable": True},
         {"disk": 3, "letter": "G", "label": "Kluc", "removable": True}]
check([p["label"] for p in EjectGroup.windows_siblings(parts, "E:\\")] == ["Prenos"], "Windows: zväzky toho istého disku")
check(EjectGroup.windows_siblings(parts, "C:\\") == [] and EjectGroup.windows_siblings(parts, "G:\\") == [], "Windows: systémový a jediný zväzok")

# 10: _translations nesmie pri chybe l10n.json vrátiť anglické reťazce; anglické texty patria do slovníka EN
src = (Path(__file__).resolve().parent / "rsync_commander.py").read_text(encoding="utf-8")
check('_TRANSLATIONS["_"] = {}\n' in src, "_translations: výnimka vráti prázdny slovník")
l10n = json.loads((Path(__file__).resolve().parent / "l10n.json").read_text(encoding="utf-8"))
for key in ("Na tom istom disku sú ďalšie zväzky", "Vysunúť všetky", "Len „%s“", "Disky sa medzitým zmenili, preto sa nič nevysunulo. Skúste to znova.",
            "Na zväzku „%s“ práve beží úloha, preto sa disk nevysunie so všetkými zväzkami."):
    check(f'    "{key}":'.replace("\n", "\\n") in src.split("\nEN = {", 1)[1].split("\n}\n", 1)[0], f"slovník EN má: {key[:30]}")
    check(all(key.replace("%s", "%@") in l10n[lang] for lang in ("fr", "es", "cs", "pl")), f"l10n.json má: {key[:30]}")
# 1: zväzok so súrodencom, na ktorom beží úloha, sa nevysúva (Pane._group_idle)
check("def _group_idle" in src and "tasks_on(v[\"mount\"])" in src, "každý zväzok skupiny sa kontroluje na bežiace úlohy")
check("same_group(disk, volumes, now_disk, now)" in src, "po potvrdení sa skupina zisťuje znova")

print("ok" if not failed else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
