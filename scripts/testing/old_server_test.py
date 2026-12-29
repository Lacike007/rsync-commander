#!/usr/bin/env python3
"""Server so starým rsyncom (openrsync na inom Macu): skúška jadra s falošným ssh, ktorého druhá strana je /usr/bin/rsync.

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
        p = subprocess.run([BIN, *args], env=env, capture_output=True, text=True, timeout=90)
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
    for mode in ("copy", "move"):
        base = tree(f"{direction}-{mode}")
        src, dst = base + "/src", base + "/dst"
        if direction == "push":
            dst = "srv:" + dst
        else:
            src = "srv:" + src
        code, out = run("--headless", mode, dst, src)
        check(code == 0 and same(base), f"{direction} {mode}", out)
        check("openrsync" in out and " -s" not in calls() and "--info" not in calls(), f"{direction} {mode}: bez -s a --info", calls())
        if mode == "move":
            check(not os.path.exists(base + "/src/one"), f"{direction} move: zdroj zmazaný", out)

# zrkadlenie bez verzií
for direction in ("push", "pull"):
    base = tree(f"mirror-{direction}")
    put(base + "/dst/src/extra", "x")
    src, dst = base + "/src", base + "/dst"
    args = (("srv:" + dst, src) if direction == "push" else (dst, "srv:" + src))
    code, out = run("--headless", "mirror", *args)
    check(code == 0 and same(base) and not os.path.exists(base + "/dst/src/extra"), f"mirror {direction}", out)

# verzie: na openrsync serveri by zmazal bez uloženia → odmietnuť; z neho na tento počítač fungujú
for mode in ("copy", "mirror"):
    base = tree(f"versions-push-{mode}")
    put(base + "/dst/src/extra", "x")
    put(base + "/dst/src/one", "old-one")
    code, out = run("--headless", mode, "srv:" + base + "/dst", base + "/src", "--backup-dir", "_v/x")
    check(code != 0 and read(base + "/dst/src/extra") == "x" and read(base + "/dst/src/one") == "old-one" and "openrsync" in out,
          f"verzie push {mode}: odmietnuté, nič sa nezmenilo", out)
base = tree("versions-pull")
put(base + "/dst/src/extra", "x")
put(base + "/dst/src/one", "old-one")
code, out = run("--headless", "mirror", base + "/dst", "srv:" + base + "/src", "--backup-dir", "_v/x")
check(code == 0 and same(base) and read(base + "/dst/_v/x/src/extra") == "x" and read(base + "/dst/_v/x/src/one") == "old-one",
      "verzie pull mirror: staršie uložené", out)

# rozšírené atribúty
base = tree("xattr-copy")
code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", "--xattrs")
check(code == 0 and same(base) and "atrib" in out, "xattr copy: prenesené a povedané, že bez atribútov", out)
for direction in ("push", "pull"):
    base = tree(f"xattr-move-{direction}")
    src, dst = base + "/src", base + "/dst"
    args = (("srv:" + dst, src) if direction == "push" else (dst, "srv:" + src))
    code, out = run("--headless", "move", *args, "--xattrs")
    check(code != 0 and read(base + "/src/one") == "1" and not os.path.exists(base + "/dst/src"), f"xattr move {direction}: odmietnutý", out)

# nebezpečné názvy v ceste: odmietnuté s hláškou, nič sa nevykoná
for label, odd in (("medzera", "a b"), ("apostrof", "a'b"), ("úvodzovka", 'a"b'), ("$()", "a$(touch PWNED)b"), ("nový riadok", "a\ntouch PWNED")):
    base = tree("unsafe-" + str(len(os.listdir(ROOT))))
    put(base + "/" + odd + "/f", "f")
    for args in (("srv:" + base + "/dst/" + odd, base + "/src"), (base + "/dst", "srv:" + base + "/" + odd)):
        code, out = run("--headless", "copy", *args)
        check(code != 0 and "PWNED" not in calls() and odd not in calls() and not pwned() and os.listdir(base + "/dst") == [],
              f"nebezpečný názov ({label}) odmietnutý", out + calls())

# priebeh a overenie cieľa, ktorý ešte neexistuje, s preskakovaním existujúcich
base = tree("newdst")
code, out = run("--headless", "copy", "srv:" + base + "/dst/novy", base + "/src", "--skip-existing")
check(code == 0 and same(base, "dst/novy/src"), "push do nového priečinka s preskakovaním", out)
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

# starším serverom nepomôže ani voľba verzií dopísaná medzi vlastné parametre
for extra in ("--backup", "-ab", "--backup-dir _v", "--backup-dir=_v"):
    base = tree("extra-backup-" + str(len(os.listdir(ROOT))))
    put(base + "/dst/src/one", "old-one")
    code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", "--extra-args", extra)
    check(code != 0 and read(base + "/dst/src/one") == "old-one" and "openrsync" in out, f"verzie cez {extra}: odmietnuté", out)

# súbor alebo odkaz na mieste priečinka: openrsync by ho nahradil aj pri „preskočiť“ a „len novšie“
for label, args in (("preskočiť", ("--skip-existing",)), ("len novšie", ("--update-only",)), ("-u", ("--extra-args", "-u")),
                    ("--ignore-existing", ("--extra-args", "--ignore-existing"))):
    for kind in ("súbor", "odkaz"):
        base = tree("replace-" + str(len(os.listdir(ROOT))))
        os.makedirs(base + "/dst/src")
        if kind == "súbor":
            put(base + "/dst/src/dir", "keep")
        else:
            os.symlink("elsewhere", base + "/dst/src/dir")
        code, out = run("--headless", "move", "srv:" + base + "/dst", base + "/src", *args)
        kept = read(base + "/dst/src/dir") == "keep" if kind == "súbor" else os.path.islink(base + "/dst/src/dir")
        check(code != 0 and kept and "src/dir" in out and read(base + "/src/one") == "1", f"{label}: {kind} na mieste priečinka ostal", out)
    base = tree("noconflict-" + str(len(os.listdir(ROOT))))
    put(base + "/dst/src/dir/other", "o")
    code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", *args)
    check(code == 0 and same(base), f"{label}: bez konfliktu prebehne", out)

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
for label, args, said in (("verzie", ("mirror", "--backup-dir", "_v/x"), "openrsync"),
                    ("--delete-excluded", ("mirror", "--extra-args", "--delete-excluded"), "--delete-excluded"),
                    ("presun s atribútmi", ("move", "--xattrs"), "atribút")):
    base = tree("pair-" + str(len(os.listdir(ROOT))))
    put(base + "/dst/src/one", "old-one")
    put(base + "/dst/src/extra", "x")
    code, out = run("--headless", args[0], "srvb:" + base + "/dst", "srva:" + base + "/src", *args[1:], ssh=UNKNOWN)
    check(code != 0 and read(base + "/dst/src/one") == "old-one" and read(base + "/dst/src/extra") == "x" and read(base + "/src/one") == "1"
          and "✗" in out and said in out, f"server → server, neznámy cieľ, {label}: odmietnuté", out)
base = tree("pair-plain")
code, out = run("--headless", "copy", "srvb:" + base + "/dst", "srva:" + base + "/src", ssh=UNKNOWN)
check(code == 0 and same(base), "server → server, neznámy cieľ, obyčajné kopírovanie", out)

# server → server: oba openrsync
PAIR = host_ssh("ssh-pair", "/usr/bin:/bin")
for label, args in (("-b vo vlastných parametroch", ("--extra-args", "-b")), ("preskočiť a súbor na mieste priečinka", ("--skip-existing",))):
    base = tree("pair-" + str(len(os.listdir(ROOT))))
    put(base + "/dst/src/dir", "keep")
    code, out = run("--headless", "copy", "srvb:" + base + "/dst", "srva:" + base + "/src", *args, ssh=PAIR)
    check(code != 0 and read(base + "/dst/src/dir") == "keep" and "openrsync" in out, f"server → server, {label}: odmietnuté", out)

# cez tento počítač
for label, ssh in (("starý server", OLD), ("server bez odpovede o verzii", UNKNOWN)):
    base = tree("relay-" + str(len(os.listdir(ROOT))))
    code, out = run("--headless", "move", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", "--xattrs", ssh=ssh)
    check(code != 0 and read(base + "/src/one") == "1" and not os.path.exists(base + "/dst/src") and "atribút" in out, f"cez Mac, {label}: presun s atribútmi odmietnutý", out)
base = tree("relay-replace")
put(base + "/dst/src/dir", "keep")
code, out = run("--headless", "move", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", "--skip-existing", ssh=PAIR)
check(code != 0 and read(base + "/dst/src/dir") == "keep" and read(base + "/src/one") == "1", "cez Mac, preskočiť a súbor na mieste priečinka: odmietnuté", out)

base = tree("relay-mirror-old")
os.symlink("/etc/hosts", base + "/src/outside")
put(base + "/dst/src/outside", "keep")
put(base + "/dst/src/extra", "x")
code, out = run("--headless", "mirror", "srvb:" + base + "/dst", "srva:" + base + "/src", "--via-mac", ssh=PAIR)
check(code == 0 and same(base) and read(base + "/dst/src/outside") == "keep" and not os.path.exists(base + "/dst/src/extra") and "src/outside" in out,
      "cez Mac, oba servery openrsync: zrkadlenie nechá v cieli, čo sa nestiahlo", out)

# openrsync na tomto počítači (-forceSystemRsync): to isté platí pre miestny cieľ
for label, args in (("preskočiť", ("--skip-existing",)), ("len novšie", ("--update-only",)), ("verzie", ("--backup-dir", "_v/x"))):
    base = tree("local-" + str(len(os.listdir(ROOT))))
    put(base + "/dst/src/dir", "keep")
    code, out = run("-forceSystemRsync", "YES", "--headless", "copy", base + "/dst", base + "/src", *args)
    check(code != 0 and read(base + "/dst/src/dir") == "keep" and "src/dir" in out, f"miestny openrsync, {label}: odmietnuté", out)

# dva zdroje: konflikt v poslednom sa nesmie prehliadnuť (rsync bez cieľa by posledný zdroj pokladal za cieľ)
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


def two(name):
    base = fresh(name)
    put(base + "/A/x/1", "1")
    put(base + "/B/x/1", "1")
    return base


for label, ssh, args in (("z tohto počítača", OLD, ("copy", "srv:{b}/dst", "{b}/A", "{b}/B")),
                         ("server → server", PAIR, ("copy", "srvb:{b}/dst", "srva:{b}/A", "srva:{b}/B")),
                         ("presun cez Mac", PAIR, ("move", "srvb:{b}/dst", "srva:{b}/A", "srva:{b}/B", "--via-mac"))):
    base = two("two")
    put(base + "/dst/B/x", "keep")
    code, out = run("--headless", *(a.format(b=base) for a in args), "--skip-existing", ssh=ssh)
    check(code != 0 and read(base + "/dst/B/x") == "keep" and read(base + "/B/x/1") == "1" and "B/x" in out,
          f"dva zdroje, {label}: konflikt v druhom sa našiel", out)
    base = two("two-ok")
    code, out = run("--headless", *(a.format(b=base) for a in args), "--skip-existing", ssh=ssh)
    check(code == 0 and read(base + "/dst/A/x/1") == "1" and read(base + "/dst/B/x/1") == "1", f"dva zdroje, {label}: bez konfliktu prebehne", out)

# odkaz alebo rúra zo zdroja: openrsync by nimi s „preskočiť“ nahradil to, čo v cieli je → vynechajú sa a povie sa to
for label, ssh, head in (("z tohto počítača", OLD, ("srv:{b}/dst", "{b}/src")), ("server → server", PAIR, ("srvb:{b}/dst", "srva:{b}/src")),
                         ("cez Mac", PAIR, ("srvb:{b}/dst", "srva:{b}/src", "--via-mac"))):
    for how in (("--skip-existing",), ("--extra-args", "-v --ignore-existing")):
        base = fresh("links")
        put(base + "/src/plain", "p")
        for name in ("over[1] file", "same", "newlink"):
            os.symlink("plain", f"{base}/src/{name}")
        os.mkfifo(base + "/src/pipe")
        put(base + "/dst/src/over[1] file", "keep")
        put(base + "/dst/src/pipe", "keep")
        os.symlink("plain", base + "/dst/src/same")
        code, out = run("--headless", "move", *(a.format(b=base) for a in head), *how, ssh=ssh)
        check(code == 0 and read(base + "/dst/src/over[1] file") == "keep" and read(base + "/dst/src/pipe") == "keep"
              and os.path.islink(base + "/src/over[1] file") and os.path.exists(base + "/src/pipe")
              and read(base + "/dst/src/plain") == "p" and os.path.islink(base + "/dst/src/newlink")
              and sorted(os.listdir(base + "/src")) == ["over[1] file", "pipe"] and "ostali v zdroji: src/" in out,
              f"odkaz na mieste súboru, {label}, {how[-1]}: vynechaný, ostatné presunuté", out)

# nečitateľný podpriečinok: skontroluje sa, čo sa vypísalo, a zvyšok sa prenesie (rsync skončí kódom 23)
for conflict in (False, True):
    base = tree("unreadable-" + str(conflict))
    os.makedirs(base + "/src/locked")
    if conflict:
        put(base + "/dst/src/locked", "keep")
    os.chmod(base + "/src/locked", 0)
    code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", "--skip-existing")
    os.chmod(base + "/src/locked", 0o755)
    if conflict:
        check(code != 0 and read(base + "/dst/src/locked") == "keep" and not os.path.exists(base + "/dst/src/one"), "nečitateľný priečinok na mieste súboru: odmietnuté", out)
    else:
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

# nový riadok v mene priečinka pri miestnom openrsync: overiť sa nedá, súbor s ním neprekáža (majú ho všetky `tree`)
base = tree("local-newline")
code, out = run("-forceSystemRsync", "YES", "--headless", "copy", base + "/dst", base + "/src", "--skip-existing")
check(code == 0 and same(base), "miestny openrsync: súbor s novým riadkom v mene neprekáža", out)
base = tree("local-newline-dir")
put(base + "/src/a\n-rw-r--r-- 1 2026/01/01 00:00:00 b/f", "f")
put(base + "/dst/src/a\n-rw-r--r-- 1 2026/01/01 00:00:00 b", "keep")
code, out = run("-forceSystemRsync", "YES", "--headless", "copy", base + "/dst", base + "/src", "--skip-existing")
check(code != 0 and read(base + "/dst/src/a\n-rw-r--r-- 1 2026/01/01 00:00:00 b") == "keep", "miestny openrsync: priečinok s novým riadkom sa neprehliadne", out)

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
p = subprocess.Popen([BIN, "--headless", "copy", base + "/dst", base + "/big", "--json", "--control", "--bw", "2"],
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
p = subprocess.Popen([BIN, "--headless", "copy", base + "/dst", base + "/src", "--json", "--control"],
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
