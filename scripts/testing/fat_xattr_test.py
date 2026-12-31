#!/usr/bin/env python3
"""Atribúty zo zdroja na FAT32 a „preskočiť existujúce“ so súborom zmeneným počas prenosu (len macOS; vlastné obrazy diskov):

    python3 scripts/testing/fat_xattr_test.py [jadro]"""
import os, shutil, subprocess, sys, tempfile, threading, time

ENGINE = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".build/release/RsyncCommander")
work = os.path.realpath(tempfile.mkdtemp(prefix="rsct-xattr-"))
FAT, EXFAT, bad = work + "/fat", work + "/exfat", 0
ENV = {k: v for k, v in os.environ.items() if k != "LANG" and not k.startswith("LC_")}
ENV["HOME"] = ENV["CFFIXED_USER_HOME"] = work + "/domov"
# Mená pred „._“ aj za ním (podľa toho rsync súbor „._“ buď prepíše, alebo ho prepíše systém), diakritika a priečinok.
NAMES = ["a.txt", "1.txt", "á č.txt", "Z", "(1).jpg", "pod/b", "pod/_x"]


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL, env=ENV, timeout=90)


def check(ok, what, detail=""):
    global bad
    bad += not ok
    print("ok   " if ok else "FAIL ", what, "" if ok else str(detail)[-900:], flush=True)


def engine(mode, destination, source, *flags):
    done = sh(ENGINE, "--headless", mode, destination, source, *flags)
    return done.returncode == 0, done.stdout + done.stderr


def attribute(path):
    return sh("/usr/bin/xattr", "-p", "user.t", path).stdout.rstrip("\n")


def fill():
    for folder in (FAT + "/zdroj", FAT + "/._zdroj", EXFAT + "/c", work + "/apfs"):
        if os.path.isdir(folder):
            shutil.rmtree(folder)
    os.makedirs(FAT + "/zdroj/pod")
    os.makedirs(EXFAT + "/c")
    os.makedirs(work + "/apfs")
    for name in NAMES + ["pod"]:
        path = f"{FAT}/zdroj/{name}"
        if name != "pod":
            with open(path, "w") as handle:
                handle.write(name)
        sh("/usr/bin/xattr", "-w", "user.t", name, path)


def missing(target):
    return [name for name in NAMES + ["pod"] if attribute(f"{target}/{name}") != name]


os.makedirs(work + "/domov")
images = []
try:
    for mount, filesystem in ((FAT, "MS-DOS"), (EXFAT, "ExFAT")):
        image = mount + ".dmg"
        made = sh("diskutil", "image", "create", "blank", "--fs", filesystem, "--size", "60m", "--volumeName", "RSCTX", image)
        if made.returncode:
            made = sh("hdiutil", "create", "-size", "60m", "-fs", filesystem, "-volname", "RSCTX", image)
        assert made.returncode == 0, made.stderr
        os.makedirs(mount)
        attached = sh("hdiutil", "attach", "-nobrowse", "-mountpoint", mount, image)
        assert attached.returncode == 0, attached.stderr
        images.append(mount)

    for mode, flags in (("copy", ["--no-verify"]), ("copy", []), ("copy", ["--xattrs"]), ("mirror", []), ("move", []), ("move", ["--no-verify"])):
        fill()
        label = " ".join([mode] + flags)
        ok, output = engine(mode, EXFAT + "/c", FAT + "/zdroj", *flags)
        check(ok, f"{label}: FAT32 → exFAT prejde", output)
        check(not missing(EXFAT + "/c/zdroj"), f"{label}: atribúty sú v cieli", missing(EXFAT + "/c/zdroj"))
        if mode == "move":
            check(not any(os.path.exists(f"{FAT}/zdroj/{name}") for name in NAMES), f"{label}: zdroj sa zmazal")

    # Cieľ má rovnaké súbory, ale bez atribútov (rsync ich neprenáša): doplnia sa aj tak, presun nič nestratí.
    for mode, flags in (("copy", []), ("copy", ["--no-verify"]), ("move", ["--xattrs"]), ("move", [])):
        for target in (EXFAT + "/c", work + "/apfs"):
            fill()
            for name in ("a.txt", "pod"):
                if name == "pod":
                    shutil.copytree(FAT + "/zdroj/pod", target + "/pod", copy_function=shutil.copyfile)
                else:
                    shutil.copyfile(f"{FAT}/zdroj/{name}", f"{target}/{name}")
                sh("/usr/bin/xattr", "-c", f"{target}/{name}")
                stamp = os.stat(f"{FAT}/zdroj/{name}")
                os.utime(f"{target}/{name}", (stamp.st_atime, stamp.st_mtime))
            for name in ("a.txt", "pod"):
                extra = [f"{FAT}/zdroj/{name}"]
                on_fat = target.startswith(EXFAT)
                if not on_fat and "--xattrs" not in flags:
                    continue
                done = sh(ENGINE, "--headless", mode, target + "/", *extra, *flags)
                label = f"{mode} {' '.join(flags)} už skopírované {name} → {os.path.basename(target)}"
                check(done.returncode == 0 and attribute(f"{target}/{name}") == name, label, done.stdout + done.stderr)

    fill()
    shutil.copyfile(FAT + "/zdroj/a.txt", EXFAT + "/c/a.txt")
    stamp = os.stat(FAT + "/zdroj/a.txt")
    os.utime(EXFAT + "/c/a.txt", (stamp.st_atime, stamp.st_mtime))
    ok, output = engine("verify", EXFAT + "/c/", FAT + "/zdroj/a.txt")
    check("rozdiel" in output, "samotné overenie hlási chýbajúce atribúty", output)

    fill()
    ok, output = engine("copy", work + "/apfs", FAT + "/zdroj", "--xattrs")
    check(ok and not missing(work + "/apfs/zdroj"), "--xattrs: FAT32 → APFS prejde s atribútmi", output)

    fill()
    os.makedirs(EXFAT + "/c/zdroj")
    with open(EXFAT + "/c/zdroj/a.txt", "w") as handle:
        handle.write("starý")
    sh("/usr/bin/xattr", "-w", "user.t", "starý", EXFAT + "/c/zdroj/a.txt")
    ok, output = engine("copy", EXFAT + "/c", FAT + "/zdroj", "--skip-existing")
    check(ok and attribute(EXFAT + "/c/zdroj/a.txt") == "starý", "preskočenému súboru ostanú jeho atribúty", output)

    # Meno súboru s riadiacim znakom ostane vo výstupe zapísané, terminál ho nedostane.
    os.makedirs(work + "/esc/s")
    os.makedirs(work + "/esc/d")
    for folder, text in (("s", "nový obsah"), ("d", "starý")):
        with open(f"{work}/esc/{folder}/č\x1b[2J", "w") as handle:
            handle.write(text)
    ok, output = engine("copy", work + "/esc/d", work + "/esc/s", "--contents", "--skip-existing")
    check("rozdiel" in output and "č\\#033[2J" in output and "\x1b" not in output, "riadiaci znak v mene sa nevypíše", repr(output))

    for mode, flag in (("copy", "--skip-existing"), ("move", "--update-only")):
        source, target = f"{work}/b-{mode}", f"{work}/d-{mode}"
        os.makedirs(source)
        os.makedirs(target)
        with open(source + "/a", "w") as handle:
            handle.write("pôvodný")
        with open(source + "/z", "wb") as handle:
            handle.write(os.urandom(8_000_000))

        def change():
            for _ in range(300):
                if os.path.exists(target + "/a"):
                    break
                time.sleep(0.02)
            with open(source + "/a", "w") as handle:
                handle.write("zmenený počas prenosu")

        worker = threading.Thread(target=change)
        worker.start()
        ok, output = engine(mode, target, source, "--contents", "--bw", "4", flag)
        worker.join()
        check(not ok and os.path.exists(source + "/a"), f"{mode} {flag}: zmena skopírovaného súboru je chyba, nie „existoval predtým“", output)
finally:
    for mount in images:
        sh("hdiutil", "detach", "-force", mount)
    shutil.rmtree(work, ignore_errors=True)
sys.exit(1 if bad else 0)
