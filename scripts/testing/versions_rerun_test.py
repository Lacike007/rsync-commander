#!/usr/bin/env python3
"""Verzie pri opakovanom spustení rsyncu do toho istého priečinka (vlastný dočasný priečinok alebo obraz disku):

    python3 scripts/testing/versions_rerun_test.py [priečinok|ExFAT|MS-DOS] [jadro]

rsync prepíše verziu, ktorá v --backup-dir už je. Overuje sa, že po zmene limitu rýchlosti (rsync sa spustí znova), po
ďalšom behu do toho istého priečinka aj po zvyškoch prerušeného behu ostane pod pravým menom pôvodný obsah a nič sa
nestratí. Na macOS s oboma rsyncmi. FS = obraz disku (len macOS) ako cieľ."""
import json, os, shutil, subprocess, sys, tempfile, threading, time, unicodedata

FS = sys.argv[1] if len(sys.argv) > 1 else "priečinok"
ENGINE = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else ".build/release/RsyncCommander")
NAME = "RSCTVR" + FS[0]
work = os.path.realpath(tempfile.mkdtemp(prefix="rsct-versions-"))
image, bad = work + "/x.dmg", 0
ENV = {k: v for k, v in os.environ.items() if k != "LANG" and not k.startswith("LC_")}
ENV["HOME"] = ENV["CFFIXED_USER_HOME"] = work + "/domov"
APPLE = []


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True, errors="replace", stdin=subprocess.DEVNULL, timeout=90)


def check(ok, what, detail=""):
    global bad
    bad += not ok
    print("ok   " if ok else "FAIL ", what, "" if ok else str(detail)[:900], flush=True)


def put(path, text, when=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(text if isinstance(text, bytes) else text.encode())
    if when:
        os.utime(path, (when, when))


def read(path):
    try:
        if os.path.islink(path):
            return "->" + os.readlink(path)
        with open(path, "rb") as handle:
            return handle.read().decode(errors="replace")
    except OSError:
        return None


def files(root):
    """{cesta v zloženom zápise: začiatok obsahu}; bez „._“."""
    found = {}
    for folder, folders, names in os.walk(root):
        for name in folders + names:
            path = folder + "/" + name
            if not name.startswith("._") and (os.path.islink(path) or not os.path.isdir(path)):
                found[unicodedata.normalize("NFC", os.path.relpath(path, root))] = (read(path) or "")[:20]
    return found


class Job:
    def __init__(self, mode, destination, source, *flags):
        args = [ENGINE, *APPLE, "--headless", mode, destination, source, "--json", "--no-verify", "--backup-dir", "_verzie/1", *flags]
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=ENV)
        self.out = []
        self.reader = threading.Thread(target=lambda: self.out.extend(self.p.stdout), daemon=True)
        self.reader.start()

    def send(self, text):
        try:
            self.p.stdin.write((text + "\n").encode())
            self.p.stdin.flush()
        except OSError:
            pass

    def wait_for(self, path, text):
        end = time.time() + 30
        while time.time() < end and self.p.poll() is None:
            if read(path) == text:
                return True
            time.sleep(0.02)
        return False

    def finish(self):
        try:
            self.p.wait(60)
        except subprocess.TimeoutExpired:
            self.p.kill()
        self.reader.join(5)
        try:
            self.p.stdin.close()
        except OSError:
            pass
        return self.p.returncode

    def tail(self):
        return b"".join(self.out)[-400:].decode(errors="replace")


BIG = os.urandom(7_000_000)


def fresh(label, base):
    source, target = f"{work}/{label}/Zdroj č", f"{base}/{label}"
    os.makedirs(source)
    os.makedirs(target + "/Zdroj č")
    return source, target, target + "/Zdroj č", target + "/_verzie/1/Zdroj č"


def scenario_limit(label, base, changed):
    """Dve zmeny limitu; medzi spusteniami sa súbor v zdroji dotkne (rovnaký obsah) alebo zmení."""
    source, target, mirror, kept = fresh(label, base)
    contents = ["prvý", "druhý obsah", "tretí obsah súboru"] if changed else ["prvý"] * 3
    put(source + "/a č.txt", contents[0], 1_700_000_000)
    put(source + "/z.bin", BIG, 1_700_000_000)
    put(mirror + "/a č.txt", "PÔVODNÝ", 1_600_000_000)
    put(mirror + "/z.bin", "PÔVODNÝ VEĽKÝ", 1_600_000_000)
    job = Job("copy", target, source, "--control", "--bw", "1")
    reached = job.wait_for(mirror + "/a č.txt", contents[0])
    for n in (1, 2):
        time.sleep(0.7)
        put(source + "/a č.txt", contents[n], 1_700_000_000 + 100 * n)
        job.send(f"limit {1 + n}")
        reached = job.wait_for(mirror + "/a č.txt", contents[n]) if changed else reached
        if not changed:
            time.sleep(0.7)
    job.send("limit 0")
    code, got = job.finish(), files(kept)
    check(reached and code == 0 and read(mirror + "/a č.txt") == contents[2] and read(mirror + "/z.bin") == read(source + "/z.bin"),
          f"{label}: prenos s dvoma zmenami limitu skončí", (reached, code, job.tail()))
    check(got.get("a č.txt") == "PÔVODNÝ" and got.get("z.bin") == "PÔVODNÝ VEĽKÝ", f"{label}: vo verziách je pôvodný obsah", got)
    if changed:
        check(sorted(got.values()) == sorted(["PÔVODNÝ", "PÔVODNÝ VEĽKÝ", "prvý", "druhý obsah"]), f"{label}: ani medzistavy sa nestratili", got)
    else:
        check(sorted(got) == ["a č.txt", "z.bin"], f"{label}: vlastné medzikópie sa nehromadia", got)
    check(os.listdir(target + "/_verzie") == ["1"], f"{label}: dočasné priečinky sú preč", os.listdir(target + "/_verzie"))


def scenario_link_folder(label, base):
    source, target, mirror, kept = fresh(label, base)
    put(source + "/d é/f.txt", "nový", 1_700_000_000)
    put(source + "/d é/z.bin", BIG, 1_700_000_000)   # po f.txt: rsync ešte beží, keď sa mení limit
    try:
        os.symlink("nikde", mirror + "/d é")
    except OSError:
        return
    job = Job("copy", target, source, "--control", "--bw", "1")
    reached = job.wait_for(mirror + "/d é/f.txt", "nový")
    time.sleep(0.7)
    os.utime(source + "/d é/f.txt", (1_700_000_100,) * 2)
    job.send("limit 2")
    time.sleep(0.7)
    job.send("limit 0")
    code, got = job.finish(), files(kept)
    check(reached and code == 0 and got.get("d é") == "->nikde", f"{label}: odkaz vymenený za priečinok ostal vo verziách", (reached, code, got, job.tail()))


def scenario_reuse(label, base):
    source, target, mirror, kept = fresh(label, base)
    put(mirror + "/a č.txt", "PÔVODNÝ", 1_600_000_000)
    codes = []
    for n, text in enumerate(["prvý", "druhý obsah", "tretí obsah súboru"]):
        put(source + "/a č.txt", text, 1_700_000_000 + 100 * n)
        job = Job("copy", target, source)
        codes.append(job.finish())
    got = files(kept)
    check(codes == [0] * 3 and got.get("a č.txt") == "PÔVODNÝ" and sorted(got.values()) == sorted(["PÔVODNÝ", "prvý", "druhý obsah"]),
          f"{label}: ďalší beh do toho istého priečinka nič neprepíše", (codes, got))


def scenario_leftovers(label, base):
    source, target, mirror, kept = fresh(label, base)
    put(source + "/a č.txt", "nový", 1_700_000_000)
    staged = target + "/_verzie/.1.rsc-beh-999999-AAAA/Zdroj č"
    put(kept + "/a č.txt", "PÔVODNÝ")
    put(staged + "/a č.txt", "medzistav")
    put(staged + "/len tu č.txt", "zvyšok")
    code, got = Job("copy", target, source).finish(), files(kept)
    check(code == 0 and got == {"a č.txt": "PÔVODNÝ", "a č (2).txt": "medzistav", "len tu č.txt": "zvyšok"} and os.listdir(target + "/_verzie") == ["1"],
          f"{label}: zvyšky prerušeného behu sa pripoja", (code, got, os.listdir(target + "/_verzie")))


def scenario_mirror(label, base):
    source, target, mirror, kept = fresh(label, base)
    put(source + "/a č.txt", "a", 1_700_000_000)
    codes = []
    for text in ("navyše prvé", "navyše druhé obsah"):
        put(mirror + "/x š.txt", text, 1_600_000_000)
        codes.append(Job("mirror", target, source).finish())
    got = files(kept)
    check(codes == [0, 0] and got.get("x š.txt") == "navyše prvé" and got.get("x š (2).txt") == "navyše druhé obsah"[:20],
          f"{label}: zrkadlenie do toho istého priečinka verzií nič neprepíše", (codes, got))


mount = None
try:
    os.makedirs(work + "/domov")
    if FS in ("ExFAT", "MS-DOS"):
        if os.path.exists("/Volumes/" + NAME):
            sys.exit("/Volumes/" + NAME + " už existuje")
        made = sh("diskutil", "image", "create", "blank", "--fs", FS, "--size", "120m", "--volumeName", NAME, image)
        if made.returncode:
            made = sh("hdiutil", "create", "-size", "120m", "-fs", FS, "-volname", NAME, image)
        assert made.returncode == 0, made.stderr
        assert sh("hdiutil", "attach", "-nobrowse", image).returncode == 0
        mount = "/Volumes/" + NAME
    base = mount or work + "/ciele"
    for number, system in enumerate(([], ["-forceSystemRsync", "YES"]) if sys.platform == "darwin" else ([],)):
        APPLE = system
        who = f"{FS} {'rsync od Applu' if system else 'rsync'}"
        for i, run in enumerate([lambda l: scenario_limit(l, base, False), lambda l: scenario_limit(l, base, True),
                                 lambda l: scenario_link_folder(l, base), lambda l: scenario_reuse(l, base),
                                 lambda l: scenario_leftovers(l, base), lambda l: scenario_mirror(l, base)]):
            label = f"{who.replace(' ', '-')}-{i}"
            try:
                run(label)
            except Exception as error:
                check(False, f"{label}: výnimka", repr(error))
            shutil.rmtree(f"{base}/{label}", ignore_errors=True)
            shutil.rmtree(f"{work}/{label}", ignore_errors=True)
finally:
    if mount:
        sh("hdiutil", "detach", "-force", mount)
    shutil.rmtree(work, ignore_errors=True)
print("spolu chýb:", bad)
sys.exit(bad > 0)
