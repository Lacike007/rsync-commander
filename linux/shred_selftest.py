"""Test „Prepísať a zmazať“ (rsc_shred.py) – bez obrazovky, na dočasnom priečinku. Spúšťa scripts/test.sh
(Mac aj Linux) a scripts/windows/test.ps1.

Hlavná kontrola: súbor ostane otvorený, zmaže sa, a cez otvorený popisovač sa jeho obsah prečíta – pôvodné dáta
v ňom už nesmú byť. Na Windowse sa otvorený súbor zmazať nedá; tam sa kontroluje zmazanie a čiastočné prepísanie
pri zrušení (to ukáže, že sa naozaj zapisuje na miesto pôvodných dát).
"""
from __future__ import annotations

import os
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_shred  # noqa: E402

ON_WINDOWS = sys.platform == "win32"
failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


SECRET = b"TAJNE-HESLO-1234567890 " * 5000   # ~115 kB, viac než jeden blok zápisu nie, ale viac stránok

with tempfile.TemporaryDirectory(prefix="rsc-shred-") as tmp:
    base = Path(tmp)

    # 1. Obyčajný súbor: prepíše sa na mieste (cez otvorený popisovač vidno, že pôvodné dáta zmizli).
    victim = base / "zmluva.pdf"
    victim.write_bytes(SECRET)
    if not ON_WINDOWS:
        reader = os.open(victim, os.O_RDONLY)
        plan = rsc_shred.plan([str(victim)])
        check(len(plan.files) == 1 and plan.total == len(SECRET), "plán: jeden súbor, správna veľkosť")
        seen: list[int] = []
        errors, damaged = rsc_shred.run(plan, lambda done, _p: seen.append(done))
        check(not errors and damaged is None and not victim.exists(), "súbor zmazaný")
        check(seen and seen[-1] == len(SECRET), "priebeh dobehol do konca")
        # Súbor bol skrátený na 0 – cez popisovač nič; pred skrátením sa prepísal (fsync), takže ani bloky
        # pôvodných dát, ktoré by skrátenie len uvoľnilo, už tajomstvo neobsahujú.
        os.lseek(reader, 0, os.SEEK_SET)
        rest = os.read(reader, len(SECRET))
        check(SECRET[:64] not in rest, "cez otvorený popisovač pôvodný obsah nie je")
        os.close(reader)
        check(not any(p.name.startswith("zmluva") for p in base.iterdir()), "meno sa v priečinku nezachovalo")
    else:
        plan = rsc_shred.plan([str(victim)])
        errors, damaged = rsc_shred.run(plan)
        check(not errors and not victim.exists(), "súbor zmazaný (Windows)")

    # 1a. Prísnejšie: bez skrátenia na 0 (dočasne vypnuté) musí byť cez otvorený popisovač na mieste pôvodných
    # dát v celej dĺžke niečo iné – prepísanie ide na tie isté bloky, nie do nového súboru.
    if not ON_WINDOWS:
        victim = base / "bez-skratenia.txt"
        victim.write_bytes(SECRET)
        reader = os.open(victim, os.O_RDONLY)
        real_truncate = os.ftruncate
        os.ftruncate = lambda fd, length: None
        try:
            errors, _ = rsc_shred.run(rsc_shred.plan([str(victim)]))
        finally:
            os.ftruncate = real_truncate
        os.lseek(reader, 0, os.SEEK_SET)
        content = os.read(reader, len(SECRET) + 10)
        os.close(reader)
        check(not errors and len(content) == len(SECRET), "prepísanie v celej dĺžke")
        check(SECRET[:23] not in content and content.count(0) < len(content) // 10, "na mieste pôvodných dát sú náhodné bajty")
    else:
        print("preskočené: prepísanie sleduje rovnaké bloky (os.open a i-node, len POSIX) (len POSIX)")

    # 1b. Prepísanie naozaj zapisuje náhodné dáta: zastavené zrušením po prvom bloku – súbor je poškodený.
    big = base / "velky.bin"
    big.write_bytes(SECRET * 30)   # ~3,4 MB = viac blokov
    plan = rsc_shred.plan([str(big)])
    calls = {"n": 0}

    def stop_after_first() -> bool:
        calls["n"] += 1
        return calls["n"] > 2
    errors, damaged = rsc_shred.run(plan, None, stop_after_first)
    check(damaged == str(big) and big.exists(), "zrušenie: súbor ostal, hlási sa ako poškodený")
    head = big.read_bytes()[:len(SECRET)]
    check(head != SECRET[:len(head)] and SECRET[:64] not in head, "zrušenie: začiatok súboru už je prepísaný")
    big.unlink()

    # 1c. Zrušenie pred prvým blokom (hneď pri prvom volaní, aj až vnútri prepisovania): súbor nedotknutý.
    for first_call in (1, 2):
        untouched = base / "nedotknuty.bin"
        untouched.write_bytes(SECRET * 30)
        plan = rsc_shred.plan([str(untouched)])
        counter = {"n": 0}

        def stop_at(limit: int = first_call, counter: dict = counter) -> bool:
            counter["n"] += 1
            return counter["n"] >= limit
        errors, damaged = rsc_shred.run(plan, None, stop_at)
        check(damaged is None and untouched.exists() and untouched.read_bytes() == SECRET * 30,
              f"zrušenie pred prvým blokom: súbor nedotknutý, nehlási sa ako poškodený (volanie {first_call})")
        untouched.unlink()

    # 1d. Zakázané: koreň, domov, priečinok v koreni, koreň disku; bežné súbory a priečinky nie.
    home_dir = os.path.expanduser("~")
    probe = base / "bezny.txt"
    probe.write_bytes(b"x")
    if ON_WINDOWS:
        drive = os.environ.get("SystemDrive", "C:") + "\\"
        forbidden_list = [drive, home_dir, os.environ.get("SystemRoot", drive + "Windows")]
    else:
        forbidden_list = ["/", home_dir, "/usr"]
    if sys.platform == "darwin":   # dátový zväzok macOS a jeho priečinky prvej úrovne
        forbidden_list += ["/System/Volumes/Data", "/System/Volumes/Data/Users"]
    check(all(rsc_shred.forbidden(p) for p in forbidden_list) and not rsc_shred.forbidden(str(probe))
          and not rsc_shred.forbidden(str(base)), "zakázané: koreň, domov, priečinok v koreni; dočasný súbor a priečinok nie")
    # nadradený priečinok domova (napr. /home pri /home/alice) sa nemaže tiež
    check(rsc_shred.forbidden(os.path.dirname(os.path.realpath(home_dir))) or os.path.dirname(os.path.realpath(home_dir)) == os.path.realpath(home_dir),
          "zakázané: priečinok nad domovom")
    if not ON_WINDOWS:
        deep = base / "staff" / "alice"
        deep.mkdir(parents=True, exist_ok=True)
        saved = os.environ.get("HOME")
        os.environ["HOME"] = str(deep)
        try:
            check(rsc_shred.forbidden(str(base / "staff")) and not rsc_shred.forbidden(str(deep / "x")),
                  "zakázané: predok domova (staff nad alice), ale nie súbor v ňom")
        finally:
            os.environ["HOME"] = saved if saved is not None else ""
    else:
        print("preskočené: plán domovského priečinka s POSIX cestami (len POSIX)")
    home_plan = rsc_shred.plan([home_dir])   # iba plán, nič sa nespúšťa
    check(not home_plan.items and len(home_plan.problems) == 1, "plán domovského priečinka: nič v položkách, jeden problém")
    probe.unlink()

    # 1e. Pripojený disk vnútri priečinka sa vynechá a hlási (ismount podvrhnuté – skutočné pripojenie chce root).
    (base / "M" / "vnutri").mkdir(parents=True)
    (base / "M" / "vnutri" / "a.txt").write_bytes(SECRET)
    (base / "M" / "bezny.txt").write_bytes(SECRET)
    mounted = str(base / "M" / "vnutri")
    real_ismount = rsc_shred.os.path.ismount
    rsc_shred.os.path.ismount = lambda p: True if str(p) == mounted else real_ismount(p)
    try:
        plan = rsc_shred.plan([str(base / "M")])
    finally:
        rsc_shred.os.path.ismount = real_ismount
    check(all(i.path != mounted and not i.path.startswith(mounted + os.sep) for i in plan.items)
          and any(mounted in p for p in plan.problems) and any(i.path == str(base / "M" / "bezny.txt") for i in plan.items),
          "pripojený disk vnútri priečinka: vynechaný a hlásený")
    check((base / "M" / "vnutri" / "a.txt").read_bytes() == SECRET, "pripojený disk vnútri: obsah nedotknutý")

    # 2. Odkaz (symlink): zmaže sa len odkaz, cieľ ostane nedotknutý.
    if not ON_WINDOWS:
        target = base / "ciel.txt"
        target.write_bytes(SECRET)
        link = base / "odkaz.txt"
        link.symlink_to(target)
        plan = rsc_shred.plan([str(link)])
        check([i.kind for i in plan.items] == ["link"] and plan.total == 0, "odkaz: v pláne len odkaz, nič sa neprepisuje")
        errors, _ = rsc_shred.run(plan)
        check(not errors and not link.is_symlink() and target.read_bytes() == SECRET, "odkaz: cieľ nedotknutý")

        # Odkaz na priečinok vnútri vybraného priečinka: obsah cieľa ostane.
        outside = base / "mimo"
        outside.mkdir()
        (outside / "dolezite.txt").write_bytes(SECRET)
        folder = base / "na-zmazanie"
        (folder / "pod").mkdir(parents=True)
        (folder / "pod" / "a.txt").write_bytes(SECRET)
        (folder / "b.txt").write_bytes(b"x" * 10)
        (folder / "skratka").symlink_to(outside)
        plan = rsc_shred.plan([str(folder)])
        kinds = sorted(i.kind for i in plan.items)
        check(kinds == ["dir", "dir", "file", "file", "link"], f"priečinok: plán {kinds}")
        check(plan.items[-1].path == str(folder), "priečinok sa maže až po obsahu")
        errors, _ = rsc_shred.run(plan)
        check(not errors and not folder.exists(), "priečinok zmazaný aj s obsahom")
        check((outside / "dolezite.txt").read_bytes() == SECRET, "odkaz na priečinok: cieľ nedotknutý")
    else:
        print("preskočené: odkaz a pevný odkaz (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")

    # 3. Pevný odkaz: druhé meno by prepísanie zničilo – neprepíše sa, zmaže sa len vybrané meno.
    if hasattr(os, "link"):
        first = base / "prve.txt"
        first.write_bytes(SECRET)
        second = base / "druhe.txt"
        try:
            os.link(first, second)
            linked = True
        except OSError:
            linked = False
        if linked:
            plan = rsc_shred.plan([str(first)])
            check([i.kind for i in plan.items] == ["hardlink"] and len(plan.hardlinks) == 1, "pevný odkaz: rozpoznaný")
            errors, _ = rsc_shred.run(plan)
            check(not errors and not first.exists() and second.read_bytes() == SECRET, "pevný odkaz: druhé meno nedotknuté")
            second.unlink()

    # 4. Podvrhnutie medzi plánom a zápisom: súbor nahradený odkazom na iný súbor – ten sa neprepíše.
    if not ON_WINDOWS:
        planned = base / "planovany.txt"
        planned.write_bytes(b"a" * 100)
        precious = base / "vzacny.txt"
        precious.write_bytes(SECRET)
        plan = rsc_shred.plan([str(planned)])
        planned.unlink()
        planned.symlink_to(precious)
        errors, _ = rsc_shred.run(plan)
        check(errors and precious.read_bytes() == SECRET, "výmena za odkaz po pláne: cieľ neprepísaný, hlási chybu")
        planned.unlink()
        # Výmena za iný súbor s tým istým menom (iný inode).
        planned.write_bytes(b"a" * 100)
        plan = rsc_shred.plan([str(planned)])
        # Nový súbor vznikne, kým starý ešte existuje (inak by na tmpfs dostal to isté číslo inode a bol by
        # nerozoznateľný od pôvodného), a nahradí ho.
        replacement = base / "nahrada.txt"
        replacement.write_bytes(SECRET)
        os.replace(replacement, planned)
        errors, _ = rsc_shred.run(plan)
        check(errors and planned.read_bytes() == SECRET, "výmena za iný súbor po pláne: neprepísaný")
        planned.unlink()
    else:
        print("preskočené: podvrhnutie odkazu medzi plánom a zápisom (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")

    # 5. Skrytý „._meno“ (macOS na FAT/exFAT) sa prepíše spolu so súborom.
    photo = base / "foto.jpg"
    photo.write_bytes(SECRET)
    companion = base / "._foto.jpg"
    companion.write_bytes(b"\x00\x05\x16\x07" + b"nahlad " * 50)   # AppleDouble od macOS
    plan = rsc_shred.plan([str(photo)])
    check(plan.companions == [str(companion)] and len(plan.files) == 2, "._meno pridané do plánu")
    errors, _ = rsc_shred.run(plan)
    check(not errors and not photo.exists() and not companion.exists(), "._meno zmazané spolu so súborom")
    # Bežný súbor, ktorý sa len volá „._niečo“ (bez značky AppleDouble), sa k výberu nepridá.
    photo.write_bytes(SECRET)
    companion.write_bytes(b"moj vlastny subor")
    plan = rsc_shred.plan([str(photo)])
    check(not plan.companions and companion.exists(), "._meno bez značky AppleDouble sa nepridá")
    rsc_shred.run(plan)
    companion.unlink()

    # 6. Prázdny súbor a súbor bez práva zápisu.
    empty = base / "prazdny"
    empty.write_bytes(b"")
    errors, _ = rsc_shred.run(rsc_shred.plan([str(empty)]))
    check(not errors and not empty.exists(), "prázdny súbor zmazaný")
    if not ON_WINDOWS and os.geteuid() != 0:
        locked = base / "zamknuty.txt"
        locked.write_bytes(SECRET)
        locked.chmod(0o400)
        errors, _ = rsc_shred.run(rsc_shred.plan([str(locked)]))
        check(errors and locked.exists() and locked.read_bytes() == SECRET, "súbor bez práva zápisu: chyba, nič nezmazané")
        locked.chmod(0o600)
    else:
        print("preskočené: súbor bez práva zápisu (Windows nemá POSIX práva súborov) (len POSIX)")

    # 7. Neexistujúca cesta: problém v pláne, nič sa nespraví.
    plan = rsc_shred.plan([str(base / "nie-je")])
    check(plan.problems and not plan.items, "neexistujúca cesta: hlásená v pláne")

    # 7a. Podvrhnutý nadradený priečinok po pláne: nič mimo výberu sa nesmie dotknúť.
    if not ON_WINDOWS:
        (base / "A" / "sub").mkdir(parents=True)
        (base / "A" / "sub" / "x.txt").write_bytes(SECRET)
        (base / "obet").mkdir()
        (base / "obet" / "x.txt").write_bytes(SECRET)
        plan = rsc_shred.plan([str(base / "A" / "sub" / "x.txt")])
        os.rename(base / "A" / "sub", base / "A" / "sub-old")
        (base / "A" / "sub").symlink_to(base / "obet")
        errors, _ = rsc_shred.run(plan)
        check(bool(errors) and (base / "obet" / "x.txt").read_bytes() == SECRET
              and (base / "A" / "sub-old" / "x.txt").read_bytes() == SECRET,
              "podvrhnutý nadradený priečinok: nič mimo výberu")

        # To isté pre odkaz ako položku.
        (base / "A2" / "sub").mkdir(parents=True)
        (base / "A2" / "sub" / "odkaz").symlink_to(base / "ciel.txt" if (base / "ciel.txt").exists() else base / "nikde")
        (base / "obet2").mkdir()
        (base / "obet2" / "odkaz").write_bytes(SECRET)
        plan = rsc_shred.plan([str(base / "A2" / "sub" / "odkaz")])
        check([i.kind for i in plan.items] == ["link"], "odkaz v pláne ako odkaz")
        os.rename(base / "A2" / "sub", base / "A2" / "sub-old")
        (base / "A2" / "sub").symlink_to(base / "obet2")
        errors, _ = rsc_shred.run(plan)
        check(bool(errors) and (base / "obet2" / "odkaz").read_bytes() == SECRET,
              "podvrhnutý nadradený priečinok pri odkaze: nič mimo výberu")
    else:
        print("preskočené: podvrhnutý nadradený priečinok (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")

    # 7b. Priečinok, do ktorého pribudol súbor po pláne, sa nezmaže ani nepremenuje.
    (base / "P").mkdir()
    (base / "P" / "a.txt").write_bytes(SECRET)
    plan = rsc_shred.plan([str(base / "P")])
    (base / "P" / "novy.txt").write_bytes(SECRET)
    errors, _ = rsc_shred.run(plan)
    check(bool(errors) and (base / "P" / "novy.txt").exists()
          and not any(len(p.name) >= 16 and all(c in "0123456789abcdef" for c in p.name) for p in base.iterdir()),
          "priečinok s novým súborom ostane pod pôvodným menom")

    # 7c. Zmazať natrvalo: odkaz na priečinok vnútri sa nesleduje.
    if not ON_WINDOWS:
        (base / "von").mkdir()
        (base / "von" / "ostane.txt").write_bytes(SECRET)
        (base / "F").mkdir()
        (base / "F" / "b.txt").write_bytes(b"x")
        (base / "F" / "skratka").symlink_to(base / "von")
        _renames = []
        _real_rename = rsc_shred._Parent.rename
        rsc_shred._Parent.rename = lambda self, a, b: (_renames.append(a), _real_rename(self, a, b))
        problems = rsc_shred.remove_permanently([str(base / "F")])
        rsc_shred._Parent.rename = _real_rename
        check(not _renames, "zmazať natrvalo: maže sa pod pôvodným menom, bez premenovania")
        check(problems == [] and not (base / "F").exists() and (base / "von" / "ostane.txt").read_bytes() == SECRET,
              "zmazať natrvalo: odkaz sa nesleduje, cieľ ostane")

        # 7d. Kôš: odkaz .Trash-<uid> sa ignoruje.
        import threading
        root = base / "disk"
        (root / "elsewhere" / "files").mkdir(parents=True)
        (root / "elsewhere" / "info").mkdir()
        trash = root / f".Trash-{os.getuid()}"
        trash.symlink_to(root / "elsewhere")
        real_mount_root = rsc_shred.mount_root
        home = str(Path.home())
        rsc_shred.mount_root = lambda p: str(root) if p != home else "/"
        try:
            check(rsc_shred.trash_folders(str(root / "x")) == [], "Kôš: odkaz .Trash-<uid> sa ignoruje")
            trash.unlink()
            (trash / "files").mkdir(parents=True)
            (trash / "info").mkdir()
            check(sorted(rsc_shred.trash_folders(str(root / "x"))) == sorted([str(trash / "files"), str(trash / "info")]),
                  "Kôš: skutočný .Trash-<uid> sa nájde")
        finally:
            rsc_shred.mount_root = real_mount_root

        # 7e. Rúra podvrhnutá po pláne nesmie zablokovať.
        if hasattr(os, "mkfifo"):
            fifo = base / "rura.txt"
            fifo.write_bytes(b"a" * 100)
            plan = rsc_shred.plan([str(fifo)])
            fifo.unlink()
            os.mkfifo(fifo)
            out: list = []
            worker = threading.Thread(target=lambda: out.append(rsc_shred.run(plan)), daemon=True)
            worker.start()
            worker.join(timeout=5)
            check(not worker.is_alive() and bool(out) and bool(out[0][0]), "rúra podvrhnutá po pláne: nezablokuje, hlási chybu")
    else:
        print("preskočené: zmazať natrvalo: odkaz na priečinok (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")

    # Prázdny súbor: iné číslo (inode) sa prehliadne len na FAT, exFAT a FUSE
    import rsc_trash
    empty = base / "stable empty"
    empty.write_bytes(b"")
    info = os.lstat(empty)
    other = rsc_shred.Item(str(empty), "file", 0, info.st_dev, info.st_ino + 1, (0, 0))
    check(rsc_trash.filesystem_type(str(base)) != "" or sys.platform not in ("linux", "darwin", "win32"),
          f"druh súborového systému sa zistí ({rsc_trash.filesystem_type(str(base))!r})")
    check(not rsc_trash.unstable_inodes(str(base)) and rsc_trash.item_identity(str(empty))[6] is False
          and not rsc_shred._same(info, other), "bežný disk: prázdny súbor s iným číslom je iný súbor")
    real_type = rsc_trash.filesystem_type
    try:
        for kind in ("vfat", "exfat", "msdos", "FAT32", "fuseblk", "fuse.sshfs"):
            rsc_trash.filesystem_type = lambda _folder, kind=kind: kind
            check(rsc_trash.item_identity(str(empty))[6] is True and rsc_shred._same(info, other), f"{kind}: prázdny súbor smie mať iné číslo")
    finally:
        rsc_trash.filesystem_type = real_type

    # 7d. Disky FAT32 a exFAT na macOS (USB kľúče, karty; rscc): „._meno“ tam systém premenúva a maže spolu so
    #     súborom a prázdne súbory nemajú stále číslo (inode).
    if sys.platform == "darwin":
        for system, name in (("ExFAT", "exfat"), ("MS-DOS FAT32", "fat32")):
            image, mount = str(base / f"{name}.dmg"), base / f"mount {name}"
            mount.mkdir()
            made = (subprocess.run(["hdiutil", "create", "-size", "64m", "-fs", system, "-volname", "RSCPY", image],
                                   capture_output=True).returncode == 0
                    and subprocess.run(["hdiutil", "attach", "-nobrowse", "-mountpoint", str(mount), image],
                                       capture_output=True).returncode == 0)
            check(made, f"{name}: obraz disku sa podarilo vytvoriť a pripojiť")
            if not made:
                continue
            try:
                for how in ("zmazať natrvalo", "prepísať a zmazať"):
                    folder = mount / "photos"
                    (folder / "inner").mkdir(parents=True)
                    loose = [mount / "notes.txt", mount / "plain.txt", mount / "empty"]
                    files = [folder / f"photo {i}.jpg" for i in range(50)] + [folder / "-first.txt", folder / "inner" / "empty"] + loose
                    for index, file in enumerate(files):
                        file.write_bytes(b"" if file.name == "empty" else b"made-up")
                        if index % 2 == 0:
                            subprocess.run(["xattr", "-w", "com.example.note", "note", str(file)], check=True)
                    subprocess.run(["xattr", "-w", "com.example.note", "note", str(folder)], check=True)
                    chosen = [str(folder), *map(str, loose)]
                    check(any(n.startswith("._") for n in os.listdir(mount)), f"{name}: na disku sú súbory „._meno“")
                    if how == "zmazať natrvalo":
                        errors = rsc_shred.remove_permanently(chosen)
                    else:
                        outcome = rsc_shred.plan(chosen)
                        errors = outcome.problems + rsc_shred.run(outcome)[0]
                    left = [n for n in os.listdir(mount) if n not in (".fseventsd", ".Trashes") and not n.startswith(".Spotlight")]
                    check(not errors and not left, f"{name}: {how} – 0 chýb, nič neostalo {errors[:3]} {left}")
            finally:
                subprocess.run(["hdiutil", "detach", "-force", str(mount)], capture_output=True)
                os.remove(image)

    # 8. Druh disku a rady: vždy aspoň jedna veta, nikdy výnimka.
    info = rsc_shred.disk_info(str(base))
    warnings, good = rsc_shred.advice(info)
    check(bool(warnings or good), f"druh disku: {info.kind} {info.fs}")
    question, answer = rsc_shred.captcha()
    a, b = [int(x) for x in question.rstrip(" =").split(" + ")]
    check(a + b == answer and 2 <= a <= 9 and 2 <= b <= 9, "súčet na potvrdenie")
    # Kôš sa na systémovom disku nehľadá.
    check(rsc_shred.trash_folders(str(base)) == [] or rsc_shred.mount_root(str(base)) != "/", "Kôš: nie na systémovom disku")

    # Rady pre známe druhy diskov.
    for kind, cow, expect_warning in (("flash", False, False), ("hdd", False, False), ("ssd", False, True),
                                      ("network", False, True), ("flash", True, True), ("unknown", False, True)):
        w, g = rsc_shred.advice(rsc_shred.DiskInfo(kind=kind, fs="x", cow=cow))
        check(bool(w) == expect_warning and rsc_shred.unreliable(rsc_shred.DiskInfo(kind=kind, cow=cow)) == expect_warning,
              f"rada pre {kind}{' cow' if cow else ''}")

    # Zmazanie vybranej položky bez dir_fd (Windows): priečinok vymenený za odkaz počas mazania cudzie nezmaže.
    if sys.platform != "win32":
        import contextlib
        import types
        victim, tree = base / "cudzie-f8", base / "strom-f8"
        victim.mkdir()
        (victim / "vzacne").write_text("x")
        (tree / "d").mkdir(parents=True)
        (tree / "d" / "vzacne").write_text("moje")
        swapped, scandir, safe = str(tree / "d"), os.scandir, rsc_shred.SAFE_RMTREE

        def swap(path="."):
            if str(path) == swapped:
                os.rename(swapped, str(base / "odlozene-f8"))
                os.symlink(victim, swapped)
            return scandir(path)
        os.scandir, rsc_shred.SAFE_RMTREE = swap, False
        try:
            with contextlib.suppress(OSError):
                rsc_shred.delete_tree(str(tree))
        finally:
            os.scandir = scandir
        check((victim / "vzacne").read_text() == "x", "zmazanie bez dir_fd: vymenený priečinok cudzie nezmaže")
        os.symlink(victim, tree / "odkaz")
        rsc_shred.delete_tree(str(tree))
        check(not tree.exists() and (victim / "vzacne").exists(), "zmazanie bez dir_fd: odkaz sa zmaže len sám")
        rsc_shred.SAFE_RMTREE = safe

        def fake(tag):
            return types.SimpleNamespace(st_mode=0o040755, st_file_attributes=0x400, st_reparse_tag=tag)
        check(rsc_shred._redirects(fake(0xA0000003)) and rsc_shred._redirects(fake(0xA000000C))
              and not rsc_shred._redirects(fake(0x9000001A)),
              "Windows: junction a odkaz sa nesledujú, priečinok OneDrive sa maže ako priečinok")

# Súbor len na čítanie: práva sa menia len vo Windowse, len na tej istej položke a po neúspechu sa vrátia.
if sys.platform != "win32":
    ro = base_ro = Path(tempfile.mkdtemp(prefix="rsc-ro-"))
    victim, other = ro / "len-citat", ro / "cudzi"
    unlink, chmod, windows = os.unlink, os.chmod, rsc_shred.ON_WINDOWS
    changed: list = []

    def attempt(on_windows: bool, fail) -> tuple:
        for path in (victim, other):
            if path.is_symlink() or path.exists():
                unlink(path)
        victim.write_text("x")
        other.write_text("y")
        chmod(victim, 0o440)
        chmod(other, 0o440)
        changed.clear()
        calls: list = []

        def fake(path, *args, **kwargs):
            calls.append(path)
            fail(len(calls), path)
            unlink(path, *args, **kwargs)
        os.unlink = fake
        os.chmod = lambda path, mode, *a, **k: (changed.append(mode), chmod(path, mode, *a, **k))
        rsc_shred.ON_WINDOWS = on_windows
        error = None
        try:
            rsc_shred.remove_tree_checked(str(victim))
        except OSError as e:
            error = e
        finally:
            os.unlink, os.chmod, rsc_shred.ON_WINDOWS = unlink, chmod, windows
        return error, victim.exists(), list(changed), len(calls)

    def denied(times):
        def fail(n, path):
            if n <= times:
                raise PermissionError(13, "denied", path)
        return fail

    error, there, modes, calls = attempt(False, denied(9))
    check(isinstance(error, PermissionError) and there and not modes and calls == 1 and victim.stat().st_mode & 0o777 == 0o440,
          "len na čítanie: mimo Windowsu sa práva nemenia")
    error, there, modes, calls = attempt(True, denied(1))
    check(error is None and not there and modes == [0o640], "len na čítanie vo Windowse: zmaže sa")
    error, there, modes, calls = attempt(True, denied(9))
    check(isinstance(error, PermissionError) and there and calls == 2 and victim.stat().st_mode & 0o777 == 0o440,
          "len na čítanie vo Windowse: po neúspechu ostanú pôvodné práva")

    def swap(n, path):
        os.rename(victim, ro / f"odlozene{n}")
        os.symlink(other, victim)
        raise PermissionError(13, "denied", path)
    error, there, modes, calls = attempt(True, swap)
    check(error is not None and not modes and calls == 1 and victim.is_symlink() and other.stat().st_mode & 0o777 == 0o440,
          "len na čítanie vo Windowse: na podstrčený odkaz sa nesiaha")
    shutil.rmtree(base_ro)

    # Server: domovský priečinok a nadradený zapísaný celou cestou sa nezmaže.
    shells = [s for s in (["sh"], ["dash"], ["busybox", "sh"]) if shutil.which(s[0])]
    for shell in shells:
        name = " ".join(shell)
        with tempfile.TemporaryDirectory(prefix="rsc-home-") as tmp:
            home = Path(tmp) / "h"
            (home / "a b").mkdir(parents=True)
            (home / "vzacne").write_text("x")
            os.symlink(home, home / "odkaz domov")

            def server(path):
                return subprocess.run([*shell, "-c", rsc_shred.remote_delete_script([shlex.quote(path)])], cwd=home,
                                      env={**os.environ, "HOME": str(home)}, capture_output=True).returncode
            check(server(str(home)) == 1 and server(tmp) == 1 and server("/") == 1 and server("odkaz domov/") == 1
                  and (home / "vzacne").exists(), f"server ({name}): domovský priečinok ani priečinok nad ním sa nemaže")
            check(server("a b") == 0 and not (home / "a b").exists(), f"server ({name}): priečinok v domovskom sa zmaže")
            check(server("odkaz domov") == 0 and not (home / "odkaz domov").is_symlink() and (home / "vzacne").exists(),
                  f"server ({name}): odkaz na domovský priečinok sa zmaže len sám")

# Cesta od domovského priečinka na serveri sa nikdy nesmie stať absolútnou ani viesť domov či nad neho.
_want = {"~//etc/x": ("etc/x", True), "~///": (".", False), "~/": (".", False), "~": (".", False), "": (".", False),
         "~/..": ("..", False), "~/../x": ("../x", False), "~/a/../..": ("a/../..", False), "~/a//b": ("a//b", True),
         "~/.": (".", False), "~/./": ("./", False), "~user/x": ("~user/x", True), "/": ("/", False), "/srv/x": ("/srv/x", True),
         "..": ("..", False), ".": (".", False)}
_got = {p: (rsc_shred.remote_path(p), rsc_shred.remote_deletable(p)) for p in _want}
check(_got == _want, f"cesty od domova na serveri: {({p: v for p, v in _got.items() if v != _want[p]})}")

print()
print("Všetko prešlo." if failed == 0 else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
