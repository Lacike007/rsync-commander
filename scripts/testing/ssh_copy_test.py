#!/usr/bin/env python3
"""Scenáre proti strate dát s falošným ssh (príkazy „servera“ bežia lokálne): ssh_copy_test.py <jadro> [skupina…]

Kontrola pred prepísaním, prenos a presun cez tar+ssh (server bez rsyncu), zrkadlenie zo servera, presun cez tento
počítač a rovnaké názvy zdrojov. Len dočasné priečinky.
"""
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time

BIN = os.path.abspath(sys.argv[1])
ROOT = os.path.realpath(tempfile.mkdtemp(prefix="rsc-sshcopy-"))
FAILED = []
MTIME = 1_700_000_000


def check(name, ok, detail=""):
    print(("ok    " if ok else "FAIL  ") + name)
    if not ok:
        FAILED.append(name)
        if detail:
            print("        " + detail.strip()[-900:].replace("\n", "\n        "))


def put(path, text="x", mtime=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if os.path.islink(path):
        os.remove(path)
    with open(path, "w") as f:
        f.write(text)
    if mtime is not None:
        os.utime(path, (mtime, mtime))


def read(path):
    try:
        with open(path, errors="replace") as f:
            return f.read()
    except OSError:
        return None


def folder(name):
    path = os.path.join(ROOT, name)
    os.makedirs(path)
    return path


def fake_ssh(name, hook=""):
    """Falošné ssh: preskočí voľby a meno servera, zvyšok spustí cez sh. `hook` môže príkaz spustiť po svojom."""
    path = os.path.join(ROOT, name)
    with open(path, "w") as f:
        f.write("""#!/bin/sh
while [ $# -gt 0 ]; do case $1 in -o|-p|-i|-l) shift 2;; --) shift; break;; -*) shift;; *) break;; esac; done
[ "$1" = "--" ] && shift
host=$1
shift
[ "$1" = "--" ] && shift
%s
exec sh -c "$*"
""" % hook)
    os.chmod(path, 0o755)
    return path


SSH = fake_ssh("ssh")
HOME = folder("home")


def run(*args, ssh=SSH, timeout=60):
    env = dict(os.environ, RSC_SSH_TOOL=ssh, CFFIXED_USER_HOME=HOME, RSC_RELAY_ROOT=os.path.join(ROOT, "relay"))
    p = subprocess.run([BIN, *args], env=env, capture_output=True, text=True, errors="replace", timeout=timeout,
                       stdin=subprocess.DEVNULL, cwd=ROOT)
    return p.returncode, p.stdout + p.stderr


def leftovers(path):
    return [n for _, dirs, files in os.walk(path) for n in dirs + files if n.startswith(".rsc-")]


# MARK: kontrola pred prepísaním

def overwrite():
    tools = [("rsync", [])]
    if sys.platform == "darwin":
        tools.append(("systémový rsync", ["-forceSystemRsync", "YES"]))
    for label, flags in tools:
        base = folder("ow-" + str(len(flags)))
        src, dst = base + "/src", base + "/dst"
        os.makedirs(src)
        os.makedirs(dst + "/src")
        put(src + "/a.txt")
        put(src + "/zamknuty/b.txt")
        os.chmod(src + "/zamknuty", 0)
        _, out = run(*flags, "--overwrite-check", dst, src)
        check(f"{label}: nečitateľný podpriečinok = neúplná kontrola", "incomplete" in out.splitlines(), out)
        os.chmod(src + "/zamknuty", 0o755)

        os.symlink("/etc/hosts", src + "/odkaz")
        put(dst + "/src/odkaz", "skutočný obsah")
        _, out = run(*flags, "--overwrite-check", dst, src)
        check(f"{label}: odkaz namiesto súboru je konflikt", "conflicts=1 " in out and "src/odkaz |" in out, out)

        os.remove(dst + "/src/odkaz")
        put(src + "/subor")
        os.symlink("niekam", dst + "/src/subor")
        put(src + "/priecinok/c.txt")
        put(dst + "/src/priecinok", "obsah, ktorý by zmizol")
        _, out = run(*flags, "--overwrite-check", dst, src)
        check(f"{label}: súbor namiesto odkazu a priečinok namiesto súboru sú konflikty",
              "conflicts=2 " in out and "src/subor |" in out and "src/priecinok |" in out, out)

        put(base + "/nove/x/y/z.txt")
        os.symlink("kamkolvek", base + "/nove/x/l")
        _, out = run(*flags, "--overwrite-check", dst, base + "/nove")
        check(f"{label}: nový strom nie je konflikt", "conflicts=0 " in out and "incomplete" not in out, out)

        _, out = run(*flags, "--overwrite-check", "srv:" + dst, src)
        check(f"{label}: to isté s cieľom na serveri", "conflicts=2 " in out, out)


# MARK: presun zo servera cez ssh+tar

def removal():
    base = folder("mv")
    src = base + "/server/data"
    put(src + "/stary.txt", "starý")
    put(src + "/meneny.txt", "pred")
    put(src + "/sub/f.txt", "f")
    hook = f"""case $1 in "tar -cf"*) sh -c "$*"; rc=$?
  echo nový > '{src}/pribudol.txt'; echo 'po zmene' > '{src}/meneny.txt'; exit $rc;; esac"""
    code, out = run("--headless", "move", base + "/ciel", "srv:" + src, "--via-ssh", ssh=fake_ssh("ssh-mv", hook))
    check("presun: súbor pridaný po prečítaní ostane na serveri", read(src + "/pribudol.txt") == "nový\n", out)
    check("presun: zmenený súbor ostane na serveri", read(src + "/meneny.txt") == "po zmene\n", out)
    check("presun: prenesené sa zmazalo a úloha povie, že niečo ostalo",
          not os.path.exists(src + "/stary.txt") and not os.path.exists(src + "/sub") and code != 0
          and read(base + "/ciel/data/stary.txt") == "starý", out)

    # Nepriateľské názvy a odkazy: všetko sa prenesie a zmaže, cieľ odkazu ostane.
    base = folder("mv-zle")
    src, outside = base + "/server/zle dáta", base + "/mimo"
    put(outside + "/poklad", "poklad")
    names = ["nový\nriadok", "-rf", "..x", ".skrytý", "a'b \"c\" $(touch PWN)"]
    for name in names:
        put(src + "/" + name, name)
    os.symlink(outside, src + "/von")
    os.makedirs(src + "/prazdny")
    put(src + "/.DS_Store")
    code, out = run("--headless", "move", base + "/ciel", "srv:" + src, "--via-ssh")
    check("presun: nepriateľské názvy sa preniesli a zdroj zmizol",
          code == 0 and not os.path.exists(src) and all(read(base + "/ciel/zle dáta/" + n) == n for n in names), out)
    check("presun: cez odkaz sa nemazalo", read(outside + "/poklad") == "poklad" and not os.path.exists(ROOT + "/PWN"), out)

    # Nadradený priečinok medzičasom nahradený odkazom: cez neho sa nemaže.
    base = folder("mv-link")
    src, outside = base + "/server/data", base + "/mimo"
    put(src + "/sub/f.txt", "rovnaké", MTIME)
    put(outside + "/f.txt", "rovnaké", MTIME)
    hook = f"""case $1 in "tar -cf"*) sh -c "$*"; rc=$?
  mv '{src}/sub' '{base}/odlozene'; ln -s '{outside}' '{src}/sub'; exit $rc;; esac"""
    code, out = run("--headless", "move", base + "/ciel", "srv:" + src, "--via-ssh", ssh=fake_ssh("ssh-link", hook))
    check("presun: podstrčený odkaz na mieste priečinka nič mimo nezmaže", os.path.exists(outside + "/f.txt") and code != 0, out)

    # Obsah dvoch priečinkov s rovnakým názvom (aj rovnaká veľkosť a čas): v cieli ostane jeden, nezmaže sa ani jeden.
    base = folder("mv-dva")
    put(base + "/a/x", "AAAA", MTIME)
    put(base + "/b/x", "BBBB", MTIME)
    put(base + "/b/len", "len")
    code, out = run("--headless", "move", base + "/ciel", f"srv:{base}/a", f"srv:{base}/b", "--via-ssh", "--contents")
    check("presun obsahu z dvoch zdrojov: splývajúce súbory ostanú na serveri",
          code != 0 and read(base + "/a/x") == "AAAA" and read(base + "/b/x") == "BBBB" and not os.path.exists(base + "/b/len"), out)
    code, out = run("--headless", "move", "srv:" + base + "/hore", base + "/a", base + "/b", "--via-ssh", "--contents")
    check("to isté pri nahrávaní: miestne splývajúce súbory ostanú",
          code != 0 and read(base + "/a/x") == "AAAA" and read(base + "/b/x") == "BBBB", out)


# MARK: prerušený prenos

def truncation():
    base = folder("cut")
    old, new = "dobrý starý obsah", "n" * 200_000
    for direction in ("sťahovanie", "nahrávanie"):
        src, dst = f"{base}/{direction}/src/data", f"{base}/{direction}/dst"
        put(src + "/a.txt", new)
        put(src + "/b.txt", new)
        put(dst + "/data/a.txt", old)
        put(dst + "/data/b.txt", old)
        if direction == "sťahovanie":
            ssh = fake_ssh("ssh-cut-d", 'case $1 in "tar -cf"*) sh -c "$*" | head -c 60000; exit 255;; esac')
            # Obsah priečinka sa predtým rozbaľoval rovno do cieľa.
            code, out = run("--headless", "copy", dst + "/data", "srv:" + src, "--via-ssh", "--contents", ssh=ssh)
        else:
            ssh = fake_ssh("ssh-cut-u", 'head -c 300000 | sh -c "$*"; exit $?')
            code, out = run("--headless", "copy", "srv:" + dst, src, "--via-ssh", ssh=ssh)
        check(f"{direction}: spadnuté spojenie nenechá useknutý súbor",
              code != 0 and read(dst + "/data/a.txt") == old and read(dst + "/data/b.txt") == old, out)
        check(f"{direction}: po spadnutom spojení neostali dočasné priečinky", not leftovers(dst), str(leftovers(dst)))
        if direction == "sťahovanie":
            code, out = run("--headless", "copy", dst + "/data", "srv:" + src, "--via-ssh", "--contents")
        else:
            code, out = run("--headless", "copy", "srv:" + dst, src, "--via-ssh")
        check(f"{direction}: celý prenos potom prejde a uprace",
              code == 0 and read(dst + "/data/a.txt") == new and not leftovers(dst), out)

    # Zrušenie uprostred sťahovania.
    src, dst = base + "/cancel/src/data", base + "/cancel/dst"
    put(src + "/a.txt", new)
    put(dst + "/data/a.txt", old)
    ssh = fake_ssh("ssh-slow", 'case $1 in "tar -cf"*) sh -c "$*" | head -c 60000; exec sleep 30;; esac')
    env = dict(os.environ, RSC_SSH_TOOL=ssh, CFFIXED_USER_HOME=HOME)
    p = subprocess.Popen([BIN, "--headless", "copy", dst + "/data", "srv:" + src, "--via-ssh", "--contents"], env=env,
                         stdout=subprocess.PIPE, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
    for _ in range(200):
        if any(files for d, _, files in os.walk(dst) if ".rsc-download-" in d):
            break
        time.sleep(0.05)
    p.send_signal(signal.SIGTERM)
    out = p.communicate(timeout=60)[0].decode(errors="replace")
    check("zrušenie: cieľ ostal celý a bez zvyškov", read(dst + "/data/a.txt") == old and not leftovers(dst), out)


# MARK: pravidlá úlohy cez ssh+tar

def rules():
    base = folder("rules")

    def prepare(name):
        src, dst = f"{base}/{name}/src/data", f"{base}/{name}/dst"
        put(src + "/novsi-v-cieli", "zdroj", MTIME)
        put(src + "/starsi-v-cieli", "zdroj", MTIME)
        put(src + "/novy", "zdroj", MTIME)
        put(src + "/sub/x.log", "log", MTIME)
        put(src + "/preskoc me", "zdroj", MTIME)
        put(dst + "/data/novsi-v-cieli", "cieľ", MTIME + 500)
        put(dst + "/data/starsi-v-cieli", "cieľ", MTIME - 500)
        return src, dst

    for direction in ("down", "up"):
        for flag, expected in (("--skip-existing", ("cieľ", "cieľ")), ("--update-only", ("cieľ", "zdroj"))):
            src, dst = prepare(direction + flag)
            skip = base + "/rsc-skip.txt"
            put(skip, "/data/preskoc me\n")
            target, source = (dst, "srv:" + src) if direction == "down" else ("srv:" + dst, src)
            code, out = run("--headless", "copy", target, source, "--via-ssh", flag, "--excludes", "*.log", "--skip-list", skip)
            got = (read(dst + "/data/novsi-v-cieli"), read(dst + "/data/starsi-v-cieli"))
            check(f"{direction} {flag}: existujúce podľa voľby", code == 0 and got == expected and read(dst + "/data/novy") == "zdroj", f"{got}\n{out}")
            check(f"{direction} {flag}: vzory a zoznam preskočených",
                  not os.path.exists(dst + "/data/sub/x.log") and not os.path.exists(dst + "/data/preskoc me") and not leftovers(dst), out)
        src, dst = prepare(direction + "-move")
        target, source = (dst, "srv:" + src) if direction == "down" else ("srv:" + dst, src)
        code, out = run("--headless", "move", target, source, "--via-ssh", "--skip-existing", "--excludes", "*.log")
        check(f"{direction} presun s preskočením: zmaže len prenesené",
              code != 0 and read(src + "/novsi-v-cieli") == "zdroj" and read(src + "/starsi-v-cieli") == "zdroj"
              and read(src + "/sub/x.log") == "log" and not os.path.exists(src + "/novy"), out)
        for name, args in (("limit veľkosti", ["--extra-args", "--max-size=1k"]), ("zložitý vzor", ["--excludes", "a/b"]),
                           ("zrkadlenie", [])):
            src, dst = prepare(direction + name)
            target, source = (dst, "srv:" + src) if direction == "down" else ("srv:" + dst, src)
            mode = "mirror" if name == "zrkadlenie" else "copy"
            code, out = run("--headless", mode, target, source, "--via-ssh", *args)
            check(f"{direction}: {name} sa odmietne pred prenosom", code != 0 and not os.path.exists(dst + "/data/novy"), out)

    put(base + "/necitatelny/data/x")
    os.chmod(base + "/necitatelny/data", 0)
    code, out = run("--headless", "copy", "srv:" + base + "/necitatelny-ciel", base + "/necitatelny/data", "--via-ssh", "--contents")
    check("nahrávanie obsahu nečitateľného priečinka zlyhá a menuje ho", code != 0 and "necitatelny/data" in out, out)
    os.chmod(base + "/necitatelny/data", 0o755)


# MARK: zrkadlenie zo servera

def mirror():
    base = folder("mirror")
    os.makedirs(base + "/prazdny")
    put(base + "/plny/a", "a")
    for label, source, extra in (("prázdny priečinok", "prazdny", ["--contents"]), ("prázdny ako položka", "prazdny", []),
                                 ("chýbajúci", "nie-je", ["--contents"]), ("len vynechané", "plny", ["--contents", "--excludes", "a"])):
        dst = f"{base}/ciel {label}"
        put(dst + "/zostane", "z")
        put(dst + "/prazdny/zostane", "z")
        code, out = run("--headless", "mirror", dst, f"srv:{base}/{source}", "--no-verify", *extra)
        check(f"zrkadlenie zo servera ({label}) sa odmietne",
              code != 0 and read(dst + "/zostane") == "z" and read(dst + "/prazdny/zostane") == "z", out)
    dst = base + "/ciel"
    put(dst + "/navyse")
    code, out = run("--headless", "mirror", dst, f"srv:{base}/plny", "--contents")
    check("zrkadlenie neprázdneho zdroja zo servera ide", code == 0 and read(dst + "/a") == "a" and not os.path.exists(dst + "/navyse"), out)
    put(dst + "/plny/navyse")
    code, out = run("--headless", "mirror", dst, f"srv:{base}/plny/a")
    check("zrkadlenie súboru zo servera ide", code == 0, out)


# MARK: presun cez tento počítač

def relay():
    base = folder("relay-t")
    for flag in ("--skip-existing", "--update-only"):
        src, dst = f"{base}/{flag}/a/data", f"{base}/{flag}/b"
        put(src + "/novy", "zdroj", MTIME)
        put(src + "/iny", "zdroj", MTIME)
        put(dst + "/data/iny", "cieľ je iný", MTIME + 500)
        code, out = run("--headless", "move", "pB:" + dst, "pA:" + src, "--via-mac", flag)
        check(f"cez tento počítač {flag}: nehlási hotovo a nezmaže nepresunuté",
              code != 0 and read(src + "/iny") == "zdroj" and read(dst + "/data/iny") == "cieľ je iný", out)
        put(dst + "/data/iny", "zdroj", MTIME)
        code, out = run("--headless", "move", "pB:" + dst, "pA:" + src, "--via-mac", flag)
        check(f"cez tento počítač {flag}: keď je všetko v cieli, zdroj sa zmaže",
              code == 0 and not os.path.exists(src + "/iny") and not os.path.exists(src + "/novy"), out)


# MARK: rovnaké názvy zdrojov

def duplicates():
    base = folder("dup")
    for mode in ("copy", "mirror", "move"):
        put(base + "/a/f", "A")
        put(base + "/b/f", "B")
        code, out = run("--headless", mode, f"{base}/ciel-{mode}", base + "/a/f", base + "/b/f")
        check(f"dva zdroje s rovnakým názvom sa odmietnu ({mode})",
              code != 0 and read(base + "/a/f") == "A" and read(base + "/b/f") == "B" and not os.path.exists(f"{base}/ciel-{mode}/f"), out)
    code, out = run("--headless", "move", base + "/obsah", base + "/a", base + "/b", "--contents", "--no-verify")
    kept = [read(p) for p in (base + "/a/f", base + "/b/f", base + "/obsah/f")]
    check("presun obsahu dvoch priečinkov nestratí ani jeden súbor", "A" in kept and "B" in kept, f"{kept}\n{out}")


GROUPS = [overwrite, removal, truncation, rules, mirror, relay, duplicates]
try:
    for group in GROUPS:
        if len(sys.argv) > 2 and group.__name__ not in sys.argv[2:]:
            continue
        try:
            group()
        except Exception as error:  # jedna skupina nesmie zastaviť ostatné
            check(f"{group.__name__}: {type(error).__name__}", False, str(error))
finally:
    for d, dirs, _ in os.walk(ROOT):
        for n in dirs:
            p = os.path.join(d, n)
            if not os.path.islink(p):
                os.chmod(p, 0o755)
    shutil.rmtree(ROOT, ignore_errors=True)
print("OK" if not FAILED else f"FAILED: {len(FAILED)}")
sys.exit(1 if FAILED else 0)
