#!/usr/bin/env python3
"""Súbory nad 4 GB na disk FAT32 (len macOS; vlastný malý obraz disku, veľký súbor v zdroji je riedky – nič sa nezapisuje):

    python3 scripts/testing/fat32_limit_test.py [jadro]"""
import json, os, shutil, subprocess, sys, tempfile

ENGINE = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".build/release/RsyncCommander")
NAME, BIG = "RSCT4G", "Veľký č.bin"
MOUNT = "/Volumes/" + NAME
work = os.path.realpath(tempfile.mkdtemp(prefix="rsct-fat32-"))
image, bad = work + "/x.dmg", 0
ENV = {k: v for k, v in os.environ.items() if k != "LANG" and not k.startswith("LC_")}
ENV["HOME"] = ENV["CFFIXED_USER_HOME"] = work + "/domov"


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL, env=ENV, timeout=90)


def check(ok, what, detail=""):
    global bad
    bad += not ok
    print("ok   " if ok else "FAIL ", what, "" if ok else str(detail)[:900], flush=True)


def engine(mode, destination, source, *flags):
    done = sh(ENGINE, "--headless", mode, destination, source, "--json", *flags)
    for line in reversed(done.stdout.splitlines()):
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event.get("done"):
            return event
    return {"ok": False, "text": done.stdout[-300:] + done.stderr[-300:]}


def source(label):
    folder = f"{work}/{label}/zdroj"
    os.makedirs(folder + "/pod")
    for name in ("a.txt", "z.txt"):
        with open(f"{folder}/{name}", "w") as handle:
            handle.write(name)
    with open(f"{folder}/pod/{BIG}", "wb") as handle:
        handle.truncate(4_300_000_000)
    return folder


if os.path.exists(MOUNT):
    sys.exit(MOUNT + " už existuje")
os.makedirs(work + "/domov")
made = sh("diskutil", "image", "create", "blank", "--fs", "MS-DOS", "--size", "60m", "--volumeName", NAME, image)
if made.returncode:
    made = sh("hdiutil", "create", "-size", "60m", "-fs", "MS-DOS", "-volname", NAME, image)
assert made.returncode == 0, made.stderr
try:
    assert sh("hdiutil", "attach", "-nobrowse", image).returncode == 0
    for mode in ("copy", "mirror", "move"):
        folder, target = source(mode), f"{MOUNT}/{mode}"
        os.makedirs(target)
        done = engine(mode, target, folder)
        check(not done["ok"] and done.get("tooBig") == ["zdroj/pod/" + BIG] and "4 GB" in done["text"], f"{mode}: odmietne a menuje súbor", done)
        check(not os.path.exists(target + "/zdroj/a.txt") and os.path.exists(folder + "/a.txt"), f"{mode}: nič sa neprenieslo ani nezmazalo")
        done = engine(mode, target, folder, "--extra-args", "--max-size=4294967295")
        check(done["ok"] and "tooBig" not in done, f"{mode}: bez veľkých prejde", done)
        check(os.path.exists(target + "/zdroj/z.txt") and not os.path.exists(f"{target}/zdroj/pod/{BIG}"), f"{mode}: malé sú v cieli, veľký nie")
        check(os.path.exists(f"{folder}/pod/{BIG}"), f"{mode}: veľký ostal v zdroji")
    folder, target = source("vylucene"), MOUNT + "/vylucene"
    done = engine("copy", target, folder, "--excludes", "*.bin")
    check(done["ok"] and "tooBig" not in done, "vylúčený veľký súbor neprekáža", done)
    done = engine("copy", MOUNT + "/nanecisto", source("nanecisto"), "--dry-run")
    check(not done["ok"] and done.get("tooBig"), "nanečisto ho ohlási", done)
    folder, target = source("existuje"), MOUNT + "/existuje"
    os.makedirs(target + "/zdroj/pod")
    with open(f"{target}/zdroj/pod/{BIG}", "w") as handle:
        handle.write("menší súbor")
    later = os.path.getmtime(f"{folder}/pod/{BIG}") + 3600   # v cieli novší (FAT ukladá čas po 2 s)
    os.utime(f"{target}/zdroj/pod/{BIG}", (later, later))
    for flag in (("--skip-existing",), ("--update-only",), ("--extra-args", "-au")):
        done = engine("copy", target, folder, *flag)
        check(done["ok"] and "tooBig" not in done, f"{flag}: veľký súbor, ktorý sa neprenáša, neprekáža", done)
    done = engine("copy", work + "/iny-disk", source("iny"), "--dry-run")
    check(done["ok"] and "tooBig" not in done, "na inom disku než FAT32 sa nič nekontroluje", done)
finally:
    sh("hdiutil", "detach", "-force", MOUNT)
    shutil.rmtree(work, ignore_errors=True)
print("spolu chýb:", bad)
sys.exit(bad > 0)
