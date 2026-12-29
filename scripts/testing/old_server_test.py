#!/usr/bin/env python3
"""Server so starým rsyncom (openrsync na inom Macu): skúška jadra s falošným ssh, ktorého druhá strana je /usr/bin/rsync.

Len macOS; žiadne obrazy diskov, všetko v dočasnom priečinku s vlastným HOME.
Použitie: python3 -I scripts/testing/old_server_test.py <RsyncCommander>
"""
import os, shutil, subprocess, sys, tempfile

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


def run(*args, ssh=OLD):
    open(CALLS, "w").close()
    env = dict(os.environ, RSC_SSH_TOOL=ssh, HOME=HOME, CFFIXED_USER_HOME=HOME)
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

# server s novým rsyncom: nič sa neuberá
bundled = os.path.join(ROOT, "newbin")
os.makedirs(bundled)
modern = os.environ.get("RSC_BUNDLED_RSYNC") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build/mac-rsync/rsync")
if os.path.exists(modern):
    os.symlink(os.path.abspath(modern), bundled + "/rsync")
    base = tree("modern")
    code, out = run("--headless", "copy", "srv:" + base + "/dst", base + "/src", "--xattrs", ssh=fake_ssh("ssh-new", bundled + ":/usr/bin:/bin"))
    check(code == 0 and same(base) and "openrsync" not in out and "--server -slog" in calls(), "nový server: voľby ostávajú", out + calls())

if failed:
    print(f"{failed} failed (ponechané: {ROOT})")
    sys.exit(1)
shutil.rmtree(ROOT)
print("all passed")
