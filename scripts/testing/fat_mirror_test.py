#!/usr/bin/env python3
"""Zrkadlenie na disk exFAT a FAT32 a presun z neho (len macOS; vlastný dočasný obraz disku):

    python3 scripts/testing/fat_mirror_test.py ExFAT|MS-DOS [jadro]

Systém na týchto diskoch vypisuje mená s diakritikou v inom zápise, než pod akým ich dovolí zmazať. Overuje sa: položky
navyše sa naozaj zmažú (alebo presunú do verzií), nič iné sa nezmaže, druhý beh nič nekopíruje ani nemaže, nanečisto
ukáže to isté, čo sa potom zmaže, a presun nenechá v zdroji odkazy ani súbory s dátumom v budúcnosti. Oba rsynce."""
import json, os, shutil, signal, subprocess, sys, tempfile, time, unicodedata

FS = sys.argv[1] if len(sys.argv) > 1 else "ExFAT"
ENGINE = os.path.abspath(sys.argv[2] if len(sys.argv) > 2 else ".build/release/RsyncCommander")
NAME = "RSCTFM" + FS[0]
MOUNT = "/Volumes/" + NAME
ONLY = os.environ.get("RSC_ONLY")
work = os.path.realpath(tempfile.mkdtemp(prefix="rsct-fat-mirror-"))
image, bad = work + "/x.dmg", 0
ENV = {k: v for k, v in os.environ.items() if k != "LANG" and not k.startswith("LC_")}
ENV["HOME"] = ENV["CFFIXED_USER_HOME"] = work + "/domov"


def nfc(text):
    return unicodedata.normalize("NFC", text)


def sh(*args):
    return subprocess.run(args, capture_output=True, text=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL, env=ENV, timeout=90)


def check(ok, what, detail=""):
    global bad
    bad += not ok
    print("ok   " if ok else "FAIL ", what, "" if ok else str(detail)[:900], flush=True)


def put(path, text=None, when=1_700_000_000):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as handle:
        handle.write(os.path.basename(path) if text is None else text)
    os.utime(path, (when, when))


def tree(root, skip=("_verzie",)):
    """{meno v zloženom zápise: obsah, „->cieľ“ alebo „/“}; bez „._“."""
    found = {}
    for folder, folders, names in os.walk(root):
        if folder == root:
            folders[:] = [d for d in folders if d not in skip]
        for name in folders + names:
            if name.startswith("._") or name == ".DS_Store":
                continue
            path = folder + "/" + name
            key = nfc(os.path.relpath(path, root))
            if os.path.islink(path):
                found[key] = "->" + nfc(os.readlink(path))
            elif os.path.isdir(path):
                found[key] = "/"
            else:
                with open(path, errors="replace") as handle:
                    found[key] = handle.read()
    return found


class Result:
    def __init__(self, done):
        self.code = done.returncode
        lines = []
        self.text = ""
        for line in done.stdout.splitlines():
            try:
                lines.append(json.loads(line))
            except ValueError:
                pass
        output = "".join(line.get("output", "") for line in lines).replace("\r", "\n")
        self.output = output
        self.text = next((line.get("text", "") for line in reversed(lines) if line.get("done")), done.stdout[-300:] + done.stderr[-300:])
        self.sent = [line.split(":")[1].strip() for line in output.splitlines() if "files transferred" in line]
        # „deleting meno“ (bez riadkov rozdielov „*deleting“); \#ooo späť na znaky
        self.deleted = sorted(nfc(unescape(line[9:]).rstrip("/")) for line in output.splitlines() if line.startswith("deleting "))

    def __repr__(self):
        return f"kód {self.code}: {self.text[:300]} | {self.output[-300:]}"


def unescape(text):
    raw, out, i = text.encode(), bytearray(), 0
    while i < len(raw):
        if raw[i:i + 2] == b"\\#" and raw[i + 2:i + 5].isdigit():
            out.append(int(raw[i + 2:i + 5], 8))
            i += 5
        else:
            out.append(raw[i])
            i += 1
    return out.decode("utf-8", "replace")


FLAGS = []
# Po prekročení časového limitu (run_limited.py) príde TERM: skončiť cez finally, aby sa obraz disku odpojil.
signal.signal(signal.SIGTERM, lambda *_: sys.exit(124))


def engine(mode, destination, *sources, flags=()):
    return Result(sh(ENGINE, *FLAGS, "--headless", mode, destination, *sources, "--json", *flags))


def remount():
    sh("hdiutil", "detach", "-force", MOUNT)
    assert sh("hdiutil", "attach", "-nobrowse", image).returncode == 0


def source_tree(base):
    for name in ("priečinok/súbor.txt", "priečinok/hlbšie/ďalší.txt", "čaj.txt", "plain.txt", "Veľké.txt", "bez-diakritiky/a.txt",
                 "bol-súborom/vnútri.txt", "bol-priečinkom-č"):
        put(base + "/" + name, when=1_700_000_001)   # nepárna sekunda: FAT ju neuloží presne
    put(base + "/prázdny-ž", "")
    os.symlink("čaj.txt", base + "/odkaz-ľ")


def old_copy(base, tag=""):
    """Zrkadlo staršieho stavu (mená v zloženom zápise, ako po zápise z Windowsu) s položkami navyše."""
    extras = ("navyše-š.txt", "navyše-d/vnútri.txt", "navyše-d/hlb/ž.txt", "priečinok/navyše-ť.txt", "odkaz-navyše-ň", "prázdne-navyše-ó")
    for name in extras:
        if name.startswith("odkaz"):
            os.symlink("nikde", base + "/" + name + tag)
        else:
            put(base + "/" + name, "staré " + name, 1_600_000_000)
    put(base + "/bol-súborom", "starý súbor na mieste priečinka", 1_600_000_000)
    put(base + "/bol-priečinkom-č/obsah-č.txt", "starý obsah priečinka", 1_600_000_000)
    put(base + "/veľké.txt", "starý obsah, iná veľkosť písmen", 1_600_000_000)


GONE = {"navyše-š.txt", "navyše-d", "navyše-d/vnútri.txt", "navyše-d/hlb", "navyše-d/hlb/ž.txt", "priečinok/navyše-ť.txt",
        "odkaz-navyše-ň", "prázdne-navyše-ó"}


def fresh(label):
    source, target = f"{work}/{label}/Zdroj ž", f"{MOUNT}/{label}"
    shutil.rmtree(f"{work}/{label}", ignore_errors=True)
    os.makedirs(source)
    os.makedirs(target + "/Zdroj ž")
    return source, target


def want_tree(source):
    # veľkosť písmen ostáva, akú mal cieľ
    return {("veľké.txt" if k == "Veľké.txt" else k): v for k, v in tree(source).items()}


def same(got, want):
    low = lambda t: {k.lower(): v for k, v in t.items()}
    return low(got) == low(want)


def difference(got, want):
    low = lambda t: {k.lower(): v for k, v in t.items()}
    a, b = low(got), low(want)
    return ("navyše", sorted(set(a) - set(b)), "chýba", sorted(set(b) - set(a)), "iné", sorted(k for k in set(a) & set(b) if a[k] != b[k]))


def scenario_mirror(label, versions, remounted):
    source, target = fresh(label)
    source_tree(source)
    mirror = target + "/Zdroj ž"
    old_copy(mirror)
    before = tree(mirror)
    if remounted:
        remount()
    flags = ["--backup-dir", "_verzie/1"] if versions else []
    preview = engine("mirror", target, source, flags=["--dry-run", *flags])
    check(preview.code == 0 and tree(mirror) == before, f"{label}: nanečisto nič nezmení", (preview, difference(tree(mirror), before)))
    done = engine("mirror", target, source, flags=flags)
    check(done.code == 0, f"{label}: zrkadlenie s overením skončí v poriadku", done)
    check(same(tree(mirror), tree(source)), f"{label}: cieľ zodpovedá zdroju", difference(tree(mirror), tree(source)))
    # nanečisto ukáže všetko, čo sa zmazalo (predmet inej povahy na mieste položky zdroja sa vymení, ten v zozname byť nemusí)
    clashes = {"Zdroj ž/bol-súborom", "Zdroj ž/bol-priečinkom-č"}
    # čo je pod vymieňanou položkou, patrí k výmene; riadky „deleting“ samotného rsyncu (nanečisto s --force) majú v
    # jeho prostredí mená zapísané spolovice ako \#ooo, v zozname appky sú tie isté celé
    outside = lambda names: {n for n in names if "\ufffd" not in n and not any(n == c or n.startswith(c + "/") for c in clashes)}
    shown, removed = outside(preview.deleted), outside(done.deleted)
    check(shown == removed and {"Zdroj ž/" + n for n in GONE} <= removed, f"{label}: nanečisto = skutočne zmazané",
          ("len nanečisto", sorted(shown - removed), "len naozaj", sorted(removed - shown), "chýba", sorted({"Zdroj ž/" + n for n in GONE} - removed)))
    if versions:
        kept = tree(target + "/_verzie/1/Zdroj ž", skip=())
        lost = [k for k, v in before.items() if v != "/" and k.lower() != "veľké.txt" and tree(mirror).get(k) != v and kept.get(k) != v]
        check(not lost, f"{label}: zmazané a vymenené sú vo verziách", (lost, sorted(kept)))
    again = engine("mirror", target, source, flags=flags)
    check(again.code == 0 and again.sent == ["0"] and not again.deleted, f"{label}: druhý beh nič nekopíruje ani nemaže",
          (again, again.sent, again.deleted))


def scenario_skip_existing(label):
    source, target = fresh(label)
    source_tree(source)
    mirror = target + "/Zdroj ž"
    old_copy(mirror)
    before = tree(mirror)
    preview = engine("mirror", target, source, flags=["--skip-existing", "--dry-run"])
    done = engine("mirror", target, source, flags=["--skip-existing"])
    after = tree(mirror)
    lost = [k for k, v in before.items() if k not in GONE and after.get(k) != v]
    check(not lost, f"{label}: preskočiť existujúce: položky iného druhu ostanú aj s obsahom", (lost, done))
    named = [n for r in (preview, done) for n in r.deleted if "bol-" in n]
    check(not named, f"{label}: preskočiť existujúce: nehlásia sa ako zmazané", named)
    # na mieste priečinka je súbor: kópia sa nedokončí (tak aj samotný rsync), preto sa nič navyše nemaže
    check(done.code != 0 and GONE <= set(after), f"{label}: preskočiť existujúce: po neúplnej kópii sa nič navyše nezmaže", (sorted(GONE - set(after)), done))
    shutil.rmtree(source + "/bol-súborom")
    done = engine("mirror", target, source, flags=["--skip-existing"])
    after = tree(mirror)
    kept = {k: v for k, v in before.items() if k.startswith("bol-priečinkom-č")}
    # priečinok na mieste súboru ostane, preto beh (ako aj na inom disku) skončí chybou; ostatné sa urobí
    check(done.code != 0 and not GONE & set(after) and all(after.get(k) == v for k, v in kept.items()),
          f"{label}: preskočiť existujúce: bez prekážky sa položky navyše zmažú, priečinok na mieste súboru ostane", (sorted(GONE & set(after)), done))


def scenario_exclude(label):
    source, target = fresh(label)
    source_tree(source)
    mirror = target + "/Zdroj ž"
    put(mirror + "/tajné-ž.txt", "nechať")
    put(mirror + "/tajný priečinok/x.txt", "nechať")
    put(mirror + "/navyše-š.txt")
    remount()
    done = engine("mirror", target, source, flags=["--excludes", "tajné-ž.txt, tajný priečinok"])
    got = tree(mirror)
    check(done.code == 0 and got.get("tajné-ž.txt") == "nechať" and got.get("tajný priečinok/x.txt") == "nechať" and "navyše-š.txt" not in got,
          f"{label}: vylúčené s diakritikou ostane, ostatné navyše sa zmaže", (done, sorted(got)))


def scenario_dot_files(label):
    source, target = fresh(label)
    source_tree(source)
    for name in ("čaj.txt", "plain.txt", "priečinok"):
        sh("xattr", "-w", "com.example.znacka", "modrá", source + "/" + name)
    mirror = target + "/Zdroj ž"
    put(mirror + "/navyše-š.txt")
    sh("xattr", "-w", "com.example.znacka", "červená", mirror + "/navyše-š.txt")
    done = engine("mirror", target, source)
    check(done.code == 0, f"{label}: súbory „._“ nie sú rozdiel", done)
    left = [n for _, _, names in os.walk(mirror) for n in names if nfc(n) in ("._navyše-š.txt", "navyše-š.txt")]
    check(not left, f"{label}: navyše súbor aj jeho „._“ sú preč", left)


def scenario_sources(label, contents):
    source, target = fresh(label)
    second = f"{work}/{label}/Druhý č"
    source_tree(source)
    put(second + "/druhý-ž.txt")
    flags = ["--contents"] if contents else []
    if contents:
        sources = [source, second]
        root = target + "/obsah"
        os.makedirs(root)
        put(root + "/navyše-š.txt")
        put(root + "/priečinok/navyše-ť.txt")
        want = {**tree(source), **tree(second)}
    else:
        sources = [source, second, source + "/čaj.txt"]
        root = target
        put(root + "/Zdroj ž/navyše-š.txt")
        put(root + "/Druhý č/navyše-ď.txt")
        put(root + "/mimo-výberu-ž.txt", "nepatrí k prenosu")
        want = {"mimo-výberu-ž.txt": "nepatrí k prenosu", "čaj.txt": "čaj.txt", "Zdroj ž": "/", "Druhý č": "/"}
        want.update({"Zdroj ž/" + k: v for k, v in tree(source).items()})
        want.update({"Druhý č/" + k: v for k, v in tree(second).items()})
    remount()
    done = engine("mirror", root, *sources, flags=flags)
    check(done.code == 0 and tree(root) == want, f"{label}: viac zdrojov{' (obsah)' if contents else ''}", (done, difference(tree(root), want)))


def scenario_limit(label):
    source, target = fresh(label)
    source_tree(source)
    mirror = target + "/Zdroj ž"
    for i in range(4):
        put(f"{mirror}/navyše-š{i}.txt")
    done = engine("mirror", target, source, flags=["--extra-args", "--max-delete=1"])
    left = [k for k in tree(mirror) if k.startswith("navyše")]
    check(done.code != 0 and len(left) == 3 and "25" in done.text, f"{label}: --max-delete=1 zmaže jednu a ohlási to", (done, left))


def scenario_unreadable(label):
    source, target = fresh(label)
    source_tree(source)
    mirror = target + "/Zdroj ž"
    for name in ("navyše-š.txt", "navyše-d/hlb/ž.txt", "priečinok/navyše-ť.txt"):
        put(mirror + "/" + name, "staré " + name, 1_600_000_000)
    remount()
    put(source + "/zavretý-ž/x.txt")
    os.chmod(source + "/zavretý-ž", 0)
    before = tree(mirror)
    try:
        done = engine("mirror", target, source)
    finally:
        os.chmod(source + "/zavretý-ž", 0o755)
    got = tree(mirror)
    check(done.code != 0 and all(k in got for k in before), f"{label}: nečitateľný priečinok v zdroji = nič sa nezmaže", (done, sorted(set(before) - set(got))))
    again = engine("mirror", target, source)
    check(again.code == 0 and same(tree(mirror), tree(source)), f"{label}: po oprave sa dokončí", (again, difference(tree(mirror), tree(source))))


def scenario_cancel(label):
    source, target = fresh(label)
    source_tree(source)
    with open(source + "/veľký-ž.bin", "wb") as handle:
        handle.write(os.urandom(6_000_000))
    mirror = target + "/Zdroj ž"
    put(mirror + "/navyše-š.txt")
    put(mirror + "/navyše-d/vnútri.txt")
    remount()
    process = subprocess.Popen([ENGINE, *FLAGS, "--headless", "mirror", target, source, "--json", "--bw", "1"],
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=ENV, start_new_session=True)
    time.sleep(2.5)
    process.send_signal(signal.SIGTERM)
    out = process.communicate(timeout=30)[0].decode("utf-8", "replace")
    got = tree(mirror)
    check(process.returncode != 0 and "navyše-š.txt" in got and "navyše-d/vnútri.txt" in got, f"{label}: zrušenie počas kopírovania nič nezmaže",
          (process.returncode, sorted(got), out[-300:]))
    again = engine("mirror", target, source)
    check(again.code == 0 and set(tree(mirror)) == set(tree(source)), f"{label}: ďalší beh dokončí", (again, difference(tree(mirror), tree(source))))


def scenario_move(label, remounted):
    base, target = f"{MOUNT}/{label}", tempfile.mkdtemp(dir=work)
    source = base + "/Zdroj ž"
    for name, when in (("cieľ.txt", 1_700_000_000), ("budúci-č.txt", 4_070_908_800), ("o hodinu.txt", int(time.time()) // 2 * 2 + 3600),
                       ("pod/ďalší budúci.txt", 4_070_908_800)):
        put(source + "/" + name, when=when)
    os.symlink("cieľ.txt", source + "/odkaz-ľ")
    os.symlink("nikde-ň", source + "/pod/odkaz zlý")
    want = tree(source)
    if remounted:
        remount()
    done = engine("move", target, source)
    left = tree(source) if os.path.isdir(source) else {}
    check(done.code == 0 and not left, f"{label}: presun nenechá v zdroji odkazy ani budúce dátumy", (done, sorted(left)))
    check(tree(target + "/Zdroj ž") == want, f"{label}: obsah v cieli sedí", difference(tree(target + "/Zdroj ž"), want))


if os.path.exists(MOUNT):
    sys.exit(MOUNT + " už existuje")
os.makedirs(work + "/domov")
made = sh("diskutil", "image", "create", "blank", "--fs", FS, "--size", "60m", "--volumeName", NAME, image)
if made.returncode:
    made = sh("hdiutil", "create", "-size", "60m", "-fs", FS, "-volname", NAME, image)
assert made.returncode == 0, made.stderr
try:
    assert sh("hdiutil", "attach", "-nobrowse", image).returncode == 0
    for number, system in enumerate(([], ["-forceBundledRsync", "YES"])):
        FLAGS = system
        who = f"{FS} {'pribalený rsync' if system else 'rsync'}"
        scenarios = [("zrkadlo", lambda l: scenario_mirror(l, False, False)), ("zrkadlo po pripojení", lambda l: scenario_mirror(l, False, True)),
                     ("verzie", lambda l: scenario_mirror(l, True, False)), ("verzie po pripojení", lambda l: scenario_mirror(l, True, True)),
                     ("vylúčené", scenario_exclude), ("preskočiť", scenario_skip_existing), ("bodkové", scenario_dot_files), ("zdroje", lambda l: scenario_sources(l, False)),
                     ("obsah", lambda l: scenario_sources(l, True)), ("limit", scenario_limit), ("nečitateľný", scenario_unreadable),
                     ("zrušenie", scenario_cancel), ("presun", lambda l: scenario_move(l, False)),
                     ("presun po pripojení", lambda l: scenario_move(l, True))]
        for i, (title, run) in enumerate(scenarios):
            if ONLY and ONLY not in title:
                continue
            print(f"-- {who}: {title}", flush=True)
            label = f"{who.replace(' ', '-')}-{i}"
            try:
                run(label)
            except Exception as error:
                check(False, f"{label}: výnimka", repr(error))
            shutil.rmtree(f"{MOUNT}/{label}", ignore_errors=True)
finally:
    sh("hdiutil", "detach", "-force", MOUNT)
    shutil.rmtree(work, ignore_errors=True)
print("spolu chýb:", bad)
sys.exit(bad > 0)
