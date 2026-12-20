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
check(others and others[0]["device"] == "luks-x", "zariadenie šifrovaného zväzku")
check(EjectGroup.linux_siblings(LSBLK, "/media/u/Kluc") == ("sdc", []), "kľúč s jedným zväzkom: bez ponuky (starý lsblk s reťazcami)")
check(EjectGroup.linux_siblings(LSBLK, "/")[1] == [] and EjectGroup.linux_siblings(LSBLK, "/boot/efi")[1] == [], "systémový disk: bez ponuky")
check(EjectGroup.linux_siblings(LSBLK, "/media/u/Neexistuje") == ("", []), "neznámy zväzok: bez ponuky")
check(EjectGroup.linux_siblings("nie je json", "/media/u/Lab") == ("", []), "poškodený výpis: bez ponuky")
mixed = json.loads(LSBLK)
mixed["blockdevices"][1]["children"].append(part("sdb4", "/home/data"))
check(len(EjectGroup.linux_siblings(json.dumps(mixed), "/media/u/Lab")[1]) == 2, "zväzok mimo /media a /mnt sa nenavrhuje")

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

print("ok" if not failed else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
