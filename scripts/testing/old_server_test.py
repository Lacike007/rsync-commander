#!/usr/bin/env python3
"""Server so starým rsyncom (openrsync na inom Macu): skúška jadra s falošným ssh, ktorého druhá strana je /usr/bin/rsync.

S openrsync na ktorejkoľvek strane smie bežať len obyčajné kopírovanie; všetko ostatné sa musí odmietnuť skôr, než sa
čokoľvek zmení.

Len macOS; žiadne obrazy diskov, všetko v dočasnom priečinku s vlastným HOME.
Použitie: python3 -I scripts/testing/old_server_test.py <RsyncCommander>
"""
import os, shutil, subprocess, sys, tempfile, time

BIN = os.path.abspath(sys.argv[1])
if sys.platform != "darwin" or "openrsync" not in subprocess.run(["/usr/bin/rsync", "--version"], capture_output=True, text=True).stdout:
    print("SKIP: /usr/bin/rsync nie je openrsync")
    sys.exit(0)
ROOT = os.path.realpath(tempfile.mkdtemp(prefix="rsc-old-server-", dir="/private/tmp"))
HOME = os.path.join(ROOT, "home")
os.makedirs(HOME)
CALLS = os.path.join(ROOT, "calls")
# Skúšky čítajú slovenské hlášky: jazyk nesmie závisieť od stroja (CI je po anglicky).
LANGUAGE = os.environ.get("RSC_TEST_LANGUAGE", "sk")
failed = 0


def check(ok, what, detail=""):
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what, "" if ok else detail[-1500:])


def fake_ssh(name, path):
    script = os.path.join(ROOT, name)
    with open(script, "w") as f:
        f.write(f"""#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -o|-p|-i|-l) shift 2;; --) shift; break;; -*) shift;; *) break;; esac; done
shift
[ "$1" = "--" ] && shift
printf '%s\\n' "$*" >> '{CALLS}'
cd '{ROOT}' && PATH='{path}' exec /bin/sh -c "$*"
""")
    os.chmod(script, 0o755)
    return script


OLD = fake_ssh("ssh-old", "/usr/bin:/bin")


def host_ssh(name, path, unknown="", source=""):
    """Ako `fake_ssh`, navyše odpovie na `ssh -G` (prenos server → server) a server `unknown` na otázku o verzii
    rsyncu neodpovie; `source` je iná cesta k programom na serveri srva. Na serveri je v ceste vlastné `ssh` (spojenie A → B), ktoré príkaz spustí tu."""
    hop = os.path.join(ROOT, name + "-hop")
    os.makedirs(hop)
    script = f"""#!/bin/sh
g=0
while [ $# -gt 0 ]; do case "$1" in -G) g=1; shift;; -o|-p|-i|-l) shift 2;; --) shift; break;; -*) shift;; *) break;; esac; done
host="$1"; shift
[ "$1" = "--" ] && shift
if [ $g = 1 ]; then printf 'hostname %s.test\\nuser u\\nport 22\\n' "$host"; exit 0; fi
[ "$host" = "{unknown}" ] && [ "$*" = "rsync --version" ] && exit 255
printf '%s\\n' "$*" >> '{CALLS}'
path='{path}'
[ "$host" = srva ] && path='{source or path}'
cd '{ROOT}' && PATH="{hop}:$path" exec /bin/sh -c "$*"
"""
    for target in (os.path.join(hop, "ssh"), os.path.join(ROOT, name)):
        with open(target, "w") as f:
            f.write(script)
        os.chmod(target, 0o755)
    return os.path.join(ROOT, name)


KNOWN = os.path.join(ROOT, "known_hosts")
subprocess.run(["/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", os.path.join(ROOT, "key")], check=True)
with open(os.path.join(ROOT, "key.pub")) as f, open(KNOWN, "w") as out:
    kind, body = f.read().split()[:2]
    out.write("".join(f"{h}.test {kind} {body}\n" for h in ("srva", "srvb")))


def run(*args, ssh=OLD):
    open(CALLS, "w").close()
    env = dict(os.environ, RSC_SSH_TOOL=ssh, RSC_KNOWN_HOSTS=KNOWN, HOME=HOME, CFFIXED_USER_HOME=HOME)
    try:
        p = subprocess.run([BIN, "-language", LANGUAGE, *args], env=env, capture_output=True, text=True, timeout=90)
    except subprocess.TimeoutExpired:
        return 99, "TIMEOUT"
    out = p.stdout + p.stderr
    for line in p.stdout.splitlines():
        if line.startswith("log: "):
            with open(line[5:], errors="replace") as f:
                out += f.read()
    return p.returncode, out


def calls():
    with open(CALLS, errors="replace") as f:
        return f.read()


def put(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        f.write(text)


def read(path):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return None


def snapshot(base):
    """Všetko pod `base` bez nasledovania odkazov."""
    out = {}
    for folder, dirs, files in os.walk(base):
        for name in dirs + files:
            path = os.path.join(folder, name)
            rel = os.path.relpath(path, base)
            if os.path.islink(path):
                out[rel] = ("link", os.readlink(path))
            elif os.path.isfile(path):
                out[rel] = ("file", read(path))
            else:
                out[rel] = ("dir" if os.path.isdir(path) else "special", "")
    return out


def refused(base, what, *args, ssh=OLD):
    """Prenos sa odmietne s hláškou o openrsync, na oboch stranách sa nič nezmení a na serveri sa neprenáša (pred
    zrkadlením medzi servermi sa zdroj najprv len vypíše)."""
    before = snapshot(base)
    code, out = run(*args, ssh=ssh)
    check(code != 0 and "openrsync" in out and ("obyčajne kopírovať" in out or "plain copying" in out)
          and snapshot(base) == before and not any("--server" in c and "--list-only" not in c for c in calls().splitlines()), what + ": odmietnuté, nič sa nezmenilo", out + calls())


ODD = "a b 'c' \"d\" $(touch PWNED)\ne"


def tree(name):
    """Zdroj s bežnými aj zvláštnymi názvami VNÚTRI (tie idú protokolom, nie shellom)."""
    base = os.path.join(ROOT, name)
    put(base + "/src/one", "1")
    put(base + "/src/dir/two", "22")
    put(base + "/src/dir/" + ODD, "odd")
    os.makedirs(base + "/dst")
    return base


def same(base, sub="dst/src"):
    return (read(f"{base}/{sub}/one") == "1" and read(f"{base}/{sub}/dir/two") == "22"
            and read(f"{base}/{sub}/dir/{ODD}") == "odd")


def pwned():
    return any("PWNED" == n for _, _, files in os.walk(ROOT) for n in files)


for direction in ("push", "pull"):
    for mode in ("copy", "move", "mirror"):
        base = tree(f"{direction}-{mode}")
        put(base + "/dst/src/extra", "x")
        src, dst = base + "/src", base + "/dst"
        args = ("srv:" + dst, src) if direction == "push" else (dst, "srv:" + src)
        if mode != "copy":
            refused(base, f"{direction} {mode}", "--headless", mode, *args)
            continue
        code, out = run("--headless", mode, *args)
        check(code == 0 and same(base) and read(base + "/dst/src/extra") == "x", f"{direction} copy", out)
        check("openrsync" in out and " -s" not in calls() and "--info" not in calls(), f"{direction} copy: bez -s a --info", calls())

# verzie, preskakovanie a mazanie: aj napísané medzi vlastnými parametrami
for how in (("--backup-dir", "_v/x"), ("--skip-existing",), ("--update-only",), ("--extra-args", "-u"), ("--extra-args", "--update"),
            ("--extra-args", "--ignore-existing"), ("--extra-args", "--existing"), ("--extra-args", "--remove-source-files"),
            ("--extra-args", "--delete"), ("--extra-args", "--delete-excluded"), ("--extra-args", "--link-dest=../x"),
            ("--extra-args", "--backup"), ("--extra-args", "-ab"), ("--extra-args", "--backup-dir _v"), ("--extra-args", "--backup-dir=_v")):
    for direction in ("push", "pull"):
        base = tree("how-" + str(len(os.listdir(ROOT))))
        put(base + "/dst/src/one", "old-one")
        src, dst = base + "/src", base + "/dst"
        args = ("srv:" + dst, src) if direction == "push" else (dst, "srv:" + src)
        refused(base, f"{direction} {' '.join(how)}", "--headless", "copy", *args, *how)

# voľby pre druhú stranu a skratky dlhých volieb, ktoré openrsync prijme
for option in ("-M--delete", "-M --delete", "--remote-option=--delete", "-aM--backup", "--delet", "--backu", "--remove-source", "--ignore-ex", "--updat", "--exist"):
    for label, ssh, tool, dst, src in (("na server", OLD, (), "srv:{b}/dst", "{b}/src"), ("miestne", OLD, ("-forceSystemRsync", "YES"), "{b}/dst", "{b}/src")):
        base = tree("short-" + str(len(os.listdir(ROOT))))
        put(base + "/dst/src/one", "old-one")
        before = snapshot(base)
        code, out = run(*tool, "--headless", "copy", dst.format(b=base), src.format(b=base), "--extra-args", option, ssh=ssh)
        check(code != 0 and snapshot(base) == before and "--server" not in calls(), f"openrsync {label}, {option}: odmietnuté", out + calls())

# „Preskočiť“ z otázky o prepísaní sa odmietne; obyčajné vynechanie (chránené vzory) nie
for option in ("--skip-answered", "--skip-list"):
    base = tree("answered-" + str(len(os.listdir(ROOT))))
    put(base + "/dst/src/one", "old-one")
    put(base + "/list", "/src/one\n")
    args = ("--headless", "copy", "srv:" + base + "/dst", base + "/src", option, base + "/list")
    if option == "--skip-answered":
        refused(base, "otázka: preskočiť", *args)
    else:
        code, out = run(*args)
        check(code == 0 and read(base + "/dst/src/one") == "old-one" and read(base + "/dst/src/dir/two") == "22", "zoznam vynechaných: kopírovanie prebehne", out)

# kontrola pred prepísaním pri prenose, ktorý sa nespustí, sa na nič nepýta
base = tree("check-refused")
put(base + "/dst/src/one", "old-one")
code, out = run("--overwrite-check", "srv:" + base + "/dst", base + "/src", "--extra-args", "-u")
check(code == 0 and "conflicts=0 other=1" in out, "kontrola prepísania pri odmietnutom prenose", out)

# rozšírené atribúty
base = tree("xattr-copy")
code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", "--xattrs")
check(code == 0 and same(base) and "atrib" in out, "xattr copy: prenesené a povedané, že bez atribútov", out)

# nebezpečné názvy v ceste: odmietnuté s hláškou, nič sa nevykoná
for label, odd in (("medzera", "a b"), ("apostrof", "a'b"), ("úvodzovka", 'a"b'), ("$()", "a$(touch PWNED)b"), ("nový riadok", "a\ntouch PWNED")):
    base = tree("unsafe-" + str(len(os.listdir(ROOT))))
    put(base + "/" + odd + "/f", "f")
    for args in (("srv:" + base + "/dst/" + odd, base + "/src"), (base + "/dst", "srv:" + base + "/" + odd)):
        code, out = run("--headless", "copy", *args)
        check(code != 0 and "PWNED" not in calls() and odd not in calls() and not pwned() and os.listdir(base + "/dst") == [],
              f"nebezpečný názov ({label}) odmietnutý", out + calls())

# priebeh a overenie cieľa, ktorý ešte neexistuje
base = tree("newdst")
code, out = run("--headless", "copy", "srv:" + base + "/dst/novy", base + "/src")
check(code == 0 and same(base, "dst/novy/src"), "push do nového priečinka", out)
code, out = run("--headless", "verify", "srv:" + base + "/dst/iny", base + "/src")
check("rozdiel" in out.lower(), "overenie voči neexistujúcemu cieľu hlási rozdiely", out)

# výpis: aj priečinok s medzerou (cez shell s úvodzovkami, rsync sa s ním nespustí)
base = tree("list")
put(base + "/a $(touch PWNED) b/inside", "i")
for folder in (base + "/src", base + "/a $(touch PWNED) b"):
    code, out = run("--list", "srv:" + folder)
    check(code == 0 and ("one" in out or "inside" in out) and not pwned() and " -s" not in calls(), "výpis " + os.path.basename(folder), out + calls())

# porovnanie a kontrola prepísania
base = tree("compare")
code, out = run("--compare", base + "/src", "srv:" + base + "/dst", "--json")
check(code == 0 and "error" not in out and "one" in out, "porovnanie priečinkov", out)
code, out = run("--overwrite-check", "srv:" + base + "/dst/novy", base + "/src")
check("iná veľkosť" not in out and "líši" not in out and "differs" not in out, "kontrola prepísania do nového priečinka bez falošných zhôd", out)

# prepínač -I spojený s inými: rovnaký súbor sa nesmie tváriť ako nový
base = tree("ignore-times")
put(base + "/dst/one", "1")
shutil.copystat(base + "/src/one", base + "/dst/one")
code, out = run("--overwrite-check", "srv:" + base + "/dst", base + "/src/one", "--extra-args", "-aI")
check("new=0" in out, "kontrola prepísania s -aI", out)

# neplatný prenos medzi servermi: odmietne sa bez pýtania sa serverov
code, out = run("--headless", "copy", "srvb:/tmp/x", "srva:/tmp/y", "srvc:/tmp/z")
check(code != 0 and calls() == "", "zdroje na dvoch serveroch: hneď, bez spojenia", out + calls())

# server → server: na A openrsync, B na otázku neodpovie (môže tam byť tiež openrsync)
UNKNOWN = host_ssh("ssh-unknown", "/usr/bin:/bin", unknown="srvb")
PAIR = host_ssh("ssh-pair", "/usr/bin:/bin")
CASES = (("copy", ("--backup-dir", "_v/x")), ("mirror", ()), ("move", ()), ("move", ("--xattrs",)), ("copy", ("--skip-existing",)),
         ("copy", ("--update-only",)), ("copy", ("--extra-args", "-b")), ("copy", ("--extra-args", "--delete-excluded")))
for label, ssh in (("neznámy cieľ", UNKNOWN), ("oba staré", PAIR)):
    for via in ((), ("--via-mac",)):
        for mode, how in CASES:
            # Cez tento počítač má časť volieb vlastné odmietnutie ešte skôr.
            base = tree("pair-" + str(len(os.listdir(ROOT))))
            put(base + "/dst/src/dir", "keep") if "--skip-existing" in how else put(base + "/dst/src/one", "old-one")
            put(base + "/dst/src/extra", "x")
            refused(base, f"server → server {' '.join(via)}, {label}, {mode} {' '.join(how)}",
                    "--headless", mode, "srvb:" + base + "/dst", "srva:" + base + "/src", *via, *how, ssh=ssh)
        # Cez tento počítač na server, ktorý o sebe nič nepovie, ide nový rsync ako doteraz (openrsync ho odmietne).
        if via and label == "neznámy cieľ":
            continue
        base = tree("pair-plain-" + str(len(os.listdir(ROOT))))
        code, out = run("--headless", "copy", "srvb:" + base + "/dst", "srva:" + base + "/src", *via, ssh=ssh)
        check(code == 0 and same(base), f"server → server {' '.join(via)}, {label}, obyčajné kopírovanie", out)

# openrsync na tomto počítači (-forceSystemRsync): to isté platí pre miestny cieľ
for mode, how in (("move", ()), ("mirror", ()), ("copy", ("--skip-existing",)), ("copy", ("--update-only",)), ("copy", ("--backup-dir", "_v/x"))):
    base = tree("local-" + str(len(os.listdir(ROOT))))
    put(base + "/dst/src/dir", "keep")
    refused(base, f"miestny openrsync, {mode} {' '.join(how)}", "-forceSystemRsync", "YES", "--headless", mode, base + "/dst", base + "/src", *how)
base = tree("local-plain")
code, out = run("-forceSystemRsync", "YES", "--headless", "copy", base + "/dst", base + "/src")
check(code == 0 and same(base), "miestny openrsync: obyčajné kopírovanie", out)

NEW_BIN = os.path.join(ROOT, "newbin")
modern = os.environ.get("RSC_BUNDLED_RSYNC") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build/mac-rsync/rsync")
os.makedirs(NEW_BIN)
if os.path.exists(modern):
    os.symlink(os.path.abspath(modern), NEW_BIN + "/rsync")
NEW = host_ssh("ssh-both-new", NEW_BIN + ":/usr/bin:/bin")


def fresh(name):
    base = os.path.join(ROOT, name + "-" + str(len(os.listdir(ROOT))))
    os.makedirs(base + "/dst")
    return base


# nečitateľný podpriečinok: zvyšok sa prenesie (rsync skončí kódom 23)
base = tree("unreadable")
os.makedirs(base + "/src/locked")
os.chmod(base + "/src/locked", 0)
code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src")
os.chmod(base + "/src/locked", 0o755)
check(code != 0 and same(base) and "23" in out, "nečitateľný podpriečinok: ostatné sa prenesie", out)
if os.path.isdir(base + "/dst/src/locked"):
    os.chmod(base + "/dst/src/locked", 0o755)

# hodnota filtra nie je prepínač
base = tree("filter-value")
put(base + "/src/build", "b")
code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", "--extra-args", "-f '- build'")
check(code == 0 and same(base) and not os.path.exists(base + "/dst/src/build"), "-f '- build': filter, nie -b", out)
base = tree("filter-value-pair")
put(base + "/src/temp", "t")
code, out = run("--headless", "copy", "srvb:" + base + "/dst", "srva:" + base + "/src", "--extra-args", "-f '- temp'", ssh=PAIR)
check(code == 0 and same(base) and not os.path.exists(base + "/dst/src/temp"), "-f '- temp' medzi servermi: nie -e", out)

if os.path.exists(modern):
    # presun: čo sa preskočilo, do cieľa neprišlo – zdroj ostane a nepovie sa „hotovo“
    for how in ("-u", "-vu", "--update", "--ignore-existing", "--append", "--append-verify", "-q --ignore-existing", "--no-checksum --size-only"):
        for via in ((), ("--via-mac",)):
            base = fresh("skip-move")
            put(base + "/src/f", "SOURCE")
            put(base + "/src/g", "g")
            put(base + "/dst/src/f", "OTHER!")
            os.utime(base + "/src/f", (1.6e9, 1.6e9))
            code, out = run("--headless", "move", "srvb:" + base + "/dst", "srva:" + base + "/src", *via, "--extra-args", how, ssh=NEW)
            check(code != 0 and read(base + "/src/f") == "SOURCE", f"presun {' '.join(via)} {how}: zdroj ostal, nie je to úspech", out)
    base = fresh("skip-copy")
    put(base + "/src/f", "SOURCE")
    put(base + "/dst/src/f", "OTHER!")
    os.utime(base + "/src/f", (1.6e9, 1.6e9))
    code, out = run("--headless", "copy", base + "/dst", base + "/src", "--extra-args", "-vu --exclude 'a \"b'")
    check(code == 0 and read(base + "/dst/src/f") == "OTHER!" and "overené" not in out, "kopírovanie s -vu: prebehne, ale nie je „overené“", out)
    base = fresh("relative")
    put(base + "/src/f", "f")
    code, out = run("--headless", "move", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", "--extra-args", "-R", ssh=NEW)
    check(code != 0 and read(base + "/src/f") == "f" and os.listdir(base + "/dst") == [], "cez Mac -R: odmietnuté", out)

    # zrkadlenie cez Mac: čo sa nestiahlo (alebo nemalo), sa v cieli nezmaže
    for label, args in (("odkaz mimo stromu", ()), ("--no-specials", ("--extra-args", "--no-specials")), ("--max-size", ("--extra-args", "--max-size=5")),
                        ("preskočené", ("--skip-list",)), ("kopírovanie s --delete", ("--extra-args", "--delete"))):
        base = fresh("relay-mirror")
        put(base + "/src/f", "1")
        put(base + "/src/big", "0123456789")
        put(base + "/src/skip me", "s")
        put(base + "/dst/src/skip me", "MINE")
        put(base + "/dst/src/big", "0")
        put(base + "/dst/src/extra", "x")
        os.symlink("/etc/hosts", base + "/src/out [1]")
        os.symlink("/etc/hosts", base + "/dst/src/out [1]")
        os.mkfifo(base + "/src/pipe")
        os.mkfifo(base + "/dst/src/pipe")
        if label == "preskočené":
            put(base + "/skip", "/src/skip me\n")
            args = args + (base + "/skip",)
        code, out = run("--headless", "copy" if "--delete" in args else "mirror", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", *args, ssh=NEW)
        check(code == 0 and os.path.islink(base + "/dst/src/out [1]") and os.path.exists(base + "/dst/src/pipe") and os.path.exists(base + "/dst/src/big")
              and not os.path.exists(base + "/dst/src/extra") and read(base + "/dst/src/f") == "1" and "src/out [1]" in out
              and (label != "preskočené" or read(base + "/dst/src/skip me") == "MINE"), f"zrkadlenie cez Mac, {label}: v cieli ostalo", out)
    base = fresh("relay-files-from")
    put(base + "/src/f", "1")
    put(base + "/dst/other", "MINE")
    put(base + "/list", "f\n")
    code, out = run("--headless", "mirror", "srvb:" + base + "/dst", "srva:" + base + "/src", "--contents", "--via-mac", "--files-from", base + "/list", ssh=NEW)
    check(code != 0 and read(base + "/dst/other") == "MINE", "zrkadlenie cez Mac so zoznamom súborov: odmietnuté", out)

    # cieľ, kde je „é“ zložené aj rozložené a „A“ aj „a“ ten istý súbor: zrkadlenie ho nesmie zmazať ani prepísať
    import unicodedata
    composed, split = (unicodedata.normalize(f, "é") for f in ("NFC", "NFD"))
    probe = fresh("alias-probe")
    put(probe + "/" + composed, "x")
    if os.path.exists(probe + "/" + split):
        routes = (("miestne", NEW, "{b}/dst", "{b}/src", ()), ("na server", NEW, "srvb:{b}/dst", "{b}/src", ()),
                  ("zo servera", NEW, "{b}/dst", "srva:{b}/src", ()), ("server → server", NEW, "srvb:{b}/dst", "srva:{b}/src", ()),
                  ("cez Mac", NEW, "srvb:{b}/dst", "srva:{b}/src", ("--via-mac",)))
        for label, ssh, dst, src, via in routes:
            for how, kept in ((("--skip-existing",), "OLD"), (("--update-only",), "OLD"), (("--extra-args", "--delete-after"), "SOURCE"),
                              (("--extra-args", "--existing"), "SOURCE")):
                if via and "--existing" in how:
                    continue   # cez tento počítač sa --existing odmieta celé
                base = fresh("alias")
                names = ((composed + "/in", split + "/in"), ("x " + composed + "\ny", "x " + split + "\ny"), ("low [1]", "Low [1]"))
                for new, old in names:
                    put(base + "/src/" + new, "SOURCE")
                    put(base + "/dst/src/" + old, "OLD")
                    os.utime(base + "/src/" + new, (1.6e9, 1.6e9))
                put(base + "/dst/src/extra", "x")
                run("--headless", "mirror", dst.format(b=base), src.format(b=base), *via, *how, "--no-verify", ssh=ssh)
                found = [read(base + "/dst/src/" + old) for _, old in names]
                check(found == [kept] * 3 and not os.path.exists(base + "/dst/src/extra"), f"mená v inom zápise, {label}, {how[-1]}",
                      f"{found} {snapshot(base + '/dst')}")

        # vynechané zo zdroja, v cieli pod iným zápisom mena (aj s novým riadkom): ostane
        def left_out(base, how):
            put(base + "/list", "".join(f"/src/{n}\n" for n in ("x " + composed, "Low", "Dir")))
            return {"zoznam": ("--skip-list", base + "/list"), "odpoveď": ("--skip-answered", base + "/list"),
                    "vzory": ("--excludes", f"x {composed},Low,Dir"), "-f": ("--extra-args", f"-f '- x {composed}' -f '- Low' -f '- Dir'")}[how]
        for label, ssh, dst, src, via in routes:
            for how in ("zoznam", "odpoveď", "vzory", "-f"):
                base = fresh("alias-left-out")
                for new, old in (("x " + composed, "x " + split), ("Low", "low"), ("Dir/in", "dir/in")):
                    put(base + "/src/" + new, "SOURCE")
                    put(base + "/dst/src/" + old, "OLD")
                put(base + "/src/f", "f")
                put(base + "/dst/src/extra", "x")
                code, out = run("--headless", "mirror", dst.format(b=base), src.format(b=base), *via, *left_out(base, how), ssh=ssh)
                now = snapshot(base + "/dst/src")
                check(code == 0 and [now.get(n, ("", ""))[1] for n in ("x " + split, "low", "dir/in")] == ["OLD"] * 3 and "f" in now and "extra" not in now,
                      f"vynechané mená v inom zápise, {label}, {how}", out + repr(now))

        # cez tento počítač: čo sa nestiahlo, je v cieli pod iným zápisom mena
        for args in ((), ("--extra-args", "--max-size=5")):
            base = fresh("relay-alias")
            put(base + "/src/f", "f")
            os.symlink("/etc/hosts", base + "/src/Hosts")
            put(base + "/dst/src/hosts", "PRECIOUS")
            put(base + "/dst/src/extra", "x")
            kept = {"hosts": ("file", "PRECIOUS")}
            if args:
                put(base + "/src/Big\nfile", "0123456789")
                put(base + "/dst/src/big\nfile", "OLD")
                put(base + "/src/Big", "0123456789")
                put(base + "/dst/src/big", "OLD")
            code, out = run("--headless", "mirror", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", *args, ssh=NEW)
            now = snapshot(base + "/dst/src")
            if args:   # meno s novým riadkom, ktoré sa nestiahlo, sa vylúčiť nedá: celé sa odmietne
                check(code != 0 and now.get("big") == now.get("big\nfile") == ("file", "OLD") and "extra" in now, "cez Mac, nestiahnuté meno s novým riadkom: odmietnuté", out + repr(now))
                os.remove(base + "/src/Big\nfile")
                os.remove(base + "/dst/src/big\nfile")
                code, out = run("--headless", "mirror", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", *args, ssh=NEW)
                now = snapshot(base + "/dst/src")
                kept["big"] = ("file", "OLD")
            check(code == 0 and now == dict(kept, f=("file", "f")), f"cez Mac, nestiahnuté v inom zápise {' '.join(args)}", out + repr(now))

        # cieľ s vlnovkou
        put(HOME + "/t/src/r.txt", "OLD")
        base = fresh("tilde")
        put(base + "/src/R.txt", "NEW")
        code, out = run("--headless", "mirror", "~/t", base + "/src", "--skip-existing")
        check(code == 0 and snapshot(HOME + "/t/src") == {"r.txt": ("file", "OLD")}, "cieľ s vlnovkou, meno v inom zápise", out + repr(snapshot(HOME + "/t")))

        # server B je dostupný len zo servera A
        with open(NEW) as f:
            text = f.read()
        AWAY = os.path.join(ROOT, "ssh-away")
        put(AWAY, text.replace("if [ $g = 1 ]", 'if [ $g = 0 ] && [ "$host" = srvb ]; then echo "ssh: connect to host srvb port 22: No route to host" >&2; exit 255; fi\nif [ $g = 1 ]', 1))
        os.chmod(AWAY, 0o755)
        for how in (("--skip-existing",), ("--update-only",), ("--extra-args", "--delete-delay"), ("--excludes", "Low")):
            base = fresh("away")
            put(base + "/src/Low", "SOURCE")
            put(base + "/src/f", "f")
            os.utime(base + "/src/Low", (1.6e9, 1.6e9))
            put(base + "/dst/src/low", "OLD")
            put(base + "/dst/src/extra", "x")
            code, out = run("--headless", "mirror", "srvb:" + base + "/dst", "srva:" + base + "/src", *how, ssh=AWAY)
            now = snapshot(base + "/dst/src")
            check(code == 0 and now == {"low": ("file", "SOURCE" if "--delete-delay" in how else "OLD"), "f": ("file", "f")},
                  f"cieľový server nedostupný z tohto počítača, {how[-1]}", out + repr(now))

        # veľa chránených mien s dlhými cestami: nesmú ísť ako argumenty
        for label, ssh, dst, src, via in routes[:2] + routes[3:4]:
            base = fresh("many")
            deep = "/".join(c * 200 for c in "DEG")
            for i in range(2500):
                put(f"{base}/src/{deep}/F{i}", "n")
                put(f"{base}/dst/src/{deep}/f{i}", "o")
            code, out = run("--headless", "mirror", dst.format(b=base), src.format(b=base), "--skip-existing", ssh=ssh)
            folder = f"{base}/dst/src/{deep}"
            check(code == 0 and len(os.listdir(folder)) == 2500 and all(read(f"{folder}/f{i}") == "o" for i in range(2500)), f"2500 mien v inom zápise, {label}", out)
            shutil.rmtree(base)

    # výpis presmerovaný na chybový výstup nesmie skryť rozdiely
    for how in ("--stderr=all", "--stderr all", "--msgs2stderr", "--stderr=client"):
        base = fresh("stderr")
        for name in ("src/f", "dst/src/f"):
            put(base + "/" + name, "SOURCE" if name == "src/f" else "OTHER!")
            os.utime(base + "/" + name, (1.6e9, 1.6e9))
        code, out = run("--headless", "verify", base + "/dst", base + "/src", "--extra-args", how)
        check("rozdiel" in out.lower() and ">fc" in out, f"overenie s {how}", out)
        code, out = run("--headless", "move", base + "/dst", base + "/src", "--extra-args", how + " --size-only")
        check(code != 0 and read(base + "/src/f") == "SOURCE", f"presun s {how}: zdroj ostal", out)
        os.utime(base + "/dst/src/f", (1.5e9, 1.5e9))
        code, out = run("--overwrite-check", base + "/dst", base + "/src", "--extra-args", how)
        check("conflicts=1" in out, f"kontrola prepísania s {how}", out)

    # vlastné parametre, s ktorými by presun zmazal, čo do cieľa neprišlo, alebo by sa nič neprenieslo
    for how in ("--list-only", "-V", "-aV", "--version", "--help", "--no-r", "--no-recursive", "--compare-dest=../other", "-M--ignore-existing", "-M-u",
                "-M --existing", "--remote-option=--ignore-existing", "--rsync-path='rsync --ignore-existing'"):
        base = fresh("refused-option")
        put(base + "/src/f", "SOURCE")
        put(base + "/dst/src/f", "OTHER!xx")
        put(base + "/dst/other/src/f", "SOURCE")
        before = snapshot(base)
        code, out = run("--headless", "move", "srv:" + base + "/dst", base + "/src", "--extra-args", how, ssh=NEW)
        check(code != 0 and snapshot(base) == before and "Voľba" in out, f"presun s {how}: odmietnutý", out)
    base = fresh("remote-option")
    put(base + "/src/f", "SOURCE")
    code, out = run("--headless", "move", "srv:" + base + "/dst", base + "/src", "--extra-args", f"-M--log-file={base}/log --rsync-path='rsync --bwlimit=9999'", ssh=NEW)
    check(code == 0 and read(base + "/dst/src/f") == "SOURCE" and not os.path.exists(base + "/src/f") and os.path.exists(base + "/log"), "presun s neškodným -M: prebehne", out)

    # mená, ktoré sa líšia len veľkosťou písmen (na tomto disku sa nedajú vytvoriť: druhé pridá do výpisu obal okolo rsyncu)
    wrapper = os.path.join(ROOT, "twins", "rsync")
    put(wrapper, f"""#!/bin/sh
case " $* " in *" --list-only "*) '{os.path.abspath(modern)}' "$@" || exit; echo '-rw-r--r--              1 2026/12/29 20:00:00 src/F'; exit 0;; esac
exec '{os.path.abspath(modern)}' "$@"
""")
    os.chmod(wrapper, 0o755)
    for mode in ("move", "mirror", "copy"):
        base = fresh("twins")
        put(base + "/src/f", "1")
        put(base + "/dst/src/extra", "x")
        os.environ["RSC_BUNDLED_RSYNC"], before = wrapper, os.environ.get("RSC_BUNDLED_RSYNC")
        code, out = run("-forceBundledRsync", "YES", "--headless", mode, "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", ssh=NEW)
        os.environ.pop("RSC_BUNDLED_RSYNC") if before is None else os.environ.update(RSC_BUNDLED_RSYNC=before)
        if mode == "copy":
            check(code == 0 and read(base + "/dst/src/f") == "1", "cez Mac, mená F a f, kopírovanie: prebehne", out)
        else:
            check(code != 0 and read(base + "/src/f") == "1" and os.listdir(base + "/dst/src") == ["extra"] and "src/F" in out,
                  f"cez Mac, mená F a f, {mode}: odmietnuté", out)

    # rozšírené atribúty zo servera so starým GNU rsyncom: 3.0 dostane -X, 2.x nič a povie sa to
    for version, takes in (("3.0.9", True), ("2.6.9", False)):
        folder = os.path.join(ROOT, "gnu-" + version)
        put(folder + "/rsync", f"""#!/bin/sh
[ "$1" = "--version" ] && {{ echo "rsync  version {version}  protocol version 29"; exit 0; }}
exec '{os.path.abspath(modern)}' "$@"
""")
        os.chmod(folder + "/rsync", 0o755)
        pair = host_ssh("ssh-" + version, NEW_BIN + ":/usr/bin:/bin", source=folder + ":/usr/bin:/bin")
        base = fresh("old-gnu")
        put(base + "/src/f", "1")
        subprocess.run(["/usr/bin/xattr", "-w", "user.test", "v", base + "/src/f"], check=True)
        code, out = run("--headless", "copy", "srvb:" + base + "/dst", "srva:" + base + "/src", "--xattrs", ssh=pair)
        names = subprocess.run(["/usr/bin/xattr", base + "/dst/src/f"], capture_output=True, text=True).stdout.split()
        check(code == 0 and ("user.test" in names) == takes and ("bez rozšírených atribútov" in out) != takes, f"server → server, GNU rsync {version}: atribúty", out)

# zmena limitu počas pozastavenia prenos nerozbehne
base = fresh("limit")
with open(base + "/big", "wb") as f:
    f.write(os.urandom(30 << 20))
p = subprocess.Popen([BIN, "-language", LANGUAGE, "--headless", "copy", base + "/dst", base + "/big", "--json", "--control", "--bw", "2"],
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                     env=dict(os.environ, HOME=HOME, CFFIXED_USER_HOME=HOME), text=True)
for command, wait in (("pause", 2), ("limit 0", 2)):
    time.sleep(wait)
    p.stdin.write(command + "\n")
    p.stdin.flush()
time.sleep(4)
waiting = p.poll() is None
try:
    out = p.communicate("pause\n", timeout=60)[0]
except subprocess.TimeoutExpired:
    p.kill()
    out = "TIMEOUT " + p.communicate()[0]
with open(base + "/big", "rb") as a:
    done = os.path.exists(base + "/dst/big") and open(base + "/dst/big", "rb").read() == a.read()
check(waiting and p.returncode == 0 and done, "zmena limitu počas pozastavenia: ostane pozastavené, potom dobehne", out)

# pozastavenie, keď ešte nebeží žiadny proces (kontroly pred prenosom), si úloha zapamätá
base = tree("pause")
env = dict(os.environ, HOME=HOME, CFFIXED_USER_HOME=HOME)
p = subprocess.Popen([BIN, "-language", LANGUAGE, "--headless", "copy", base + "/dst", base + "/src", "--json", "--control"],
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env, text=True)
p.stdin.write("pause\n")
p.stdin.flush()
time.sleep(5)
waiting = p.poll() is None
try:
    out = p.communicate("pause\n", timeout=60)[0]
except subprocess.TimeoutExpired:
    p.kill()
    out = "TIMEOUT " + p.communicate()[0]
check(waiting and p.returncode == 0 and same(base), "pozastavenie medzi fázami vydrží a druhé ho pustí ďalej", out)

# server s novým rsyncom: nič sa neuberá
bundled = NEW_BIN
if os.path.exists(modern):
    base = tree("modern")
    code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", "--xattrs", ssh=fake_ssh("ssh-new", bundled + ":/usr/bin:/bin"))
    check(code == 0 and same(base) and "openrsync" not in out and "--server -slog" in calls(), "nový server: voľby ostávajú", out + calls())
    # cez tento počítač: odkaz mimo stromu ostane v zdroji a presun sa dokončí
    base = tree("relay-links")
    os.symlink("/etc/hosts", base + "/src/dir/outside")
    code, out = run("--headless", "move", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac",
                    ssh=host_ssh("ssh-relay-new", bundled + ":/usr/bin:/bin"))
    check(code == 0 and same(base) and os.path.islink(base + "/src/dir/outside") and not os.path.exists(base + "/src/one")
          and not os.path.lexists(base + "/dst/src/dir/outside") and "src/dir/outside" in out, "cez Mac: presun s odkazom mimo stromu", out)

if failed:
    print(f"{failed} failed (ponechané: {ROOT})")
    sys.exit(1)
shutil.rmtree(ROOT)
print("all passed")
