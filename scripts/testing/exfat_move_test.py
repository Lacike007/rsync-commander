#!/usr/bin/env python3
"""Presun súborov s diakritikou z disku exFAT a FAT32 (len macOS; vlastné dočasné obrazy diskov):

    python3 scripts/testing/exfat_move_test.py ExFAT|MS-DOS [jadro]

macOS nedovolí zmazať súbor pod menom, aké sám vypísal; v zdroji nesmie nič ostať a obsah v cieli musí sedieť."""
import os, shutil, subprocess, sys, tempfile, unicodedata

FS = sys.argv[1] if len(sys.argv) > 1 else "ExFAT"
ENGINE = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else ".build/release/RsyncCommander")
NAME = "RSCMV" + FS[0]
MOUNT = "/Volumes/" + NAME
work = tempfile.mkdtemp(prefix="rsc-exfat-move-")
image, bad = work + "/x.dmg", 0


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True, stdin=subprocess.DEVNULL)


def check(ok, what, detail=""):
    global bad
    bad += not ok
    print("ok   " if ok else "FAIL ", what, "" if ok else detail)


def files(root):
    return {unicodedata.normalize("NFC", os.path.relpath(os.path.join(d, f), root)): open(os.path.join(d, f)).read()
            for d, _, names in os.walk(root) for f in names if not f.startswith("._")}


if os.path.exists(MOUNT):
    sys.exit(MOUNT + " už existuje")
made = sh("diskutil", "image", "create", "blank", "--fs", FS, "--size", "60m", "--volumeName", NAME, image)
if made.returncode:
    made = sh("hdiutil", "create", "-size", "60m", "-fs", FS, "-volname", NAME, image)
assert made.returncode == 0, made.stderr
try:
    assert sh("hdiutil", "attach", "-nobrowse", image).returncode == 0
    for flags in ([], ["--no-verify"], ["--contents"]):
        source, target = MOUNT + "/Číslo", tempfile.mkdtemp(dir=work)
        want = {}
        for name in ("súbor.txt", "plain.txt", "pod/ďalší.txt", "pod/ešte/ľahký.txt"):
            path = source + "/" + name
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as handle:
                handle.write(name)
            os.utime(path, (1_700_000_000, 1_700_000_000))
            want[name if flags == ["--contents"] else "Číslo/" + name] = name
        done = sh(ENGINE, "--headless", "move", target, source, "--json", *flags)
        left = files(source) if os.path.isdir(source) else {}
        check(done.returncode == 0 and not left, f"{FS} {flags}: v zdroji nič neostalo", (done.returncode, left, done.stdout[-400:], done.stderr[-300:]))
        check(files(target) == want, f"{FS} {flags}: obsah v cieli sedí", files(target))
        check(os.path.isdir(source) == (flags == ["--contents"]), f"{FS} {flags}: priečinok zdroja", os.listdir(MOUNT))
finally:
    sh("hdiutil", "detach", "-force", MOUNT)
    shutil.rmtree(work)
sys.exit(bad > 0)
