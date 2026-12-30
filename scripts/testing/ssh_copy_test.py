#!/usr/bin/env python3
"""Scenáre proti strate dát s falošným ssh (príkazy „servera“ bežia lokálne): ssh_copy_test.py <jadro> [skupina…]

Kontrola pred prepísaním, prenos a presun cez tar+ssh (server bez rsyncu), zrkadlenie zo servera, presun cez tento
počítač a rovnaké názvy zdrojov. Len dočasné priečinky.
"""
import io
import os
import shutil
import signal
import stat
import subprocess
import sys
import tarfile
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


BUNDLED = os.environ.get("RSC_BUNDLED_RSYNC", "")
SERVER_PATH = "'%s':" % os.path.dirname(BUNDLED) if BUNDLED and os.path.exists(BUNDLED) else ""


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
PATH=%s$PATH; export PATH
%s
exec sh -c "$*"
""" % (SERVER_PATH, hook))
    os.chmod(path, 0o755)
    return path


SSH = fake_ssh("ssh")
HOME = folder("home")


def run(*args, ssh=SSH, timeout=60):
    env = dict(os.environ, RSC_SSH_TOOL=ssh, CFFIXED_USER_HOME=HOME, RSC_RELAY_ROOT=os.path.join(ROOT, "relay"))
    p = subprocess.run([BIN, "-language", "sk", *args], env=env, capture_output=True, text=True, errors="replace", timeout=timeout,
                       stdin=subprocess.DEVNULL, cwd=ROOT)
    return p.returncode, p.stdout + p.stderr


def leftovers(path):
    return [n for _, dirs, files in os.walk(path) for n in dirs + files if n.startswith(".rsc-")]


# MARK: kontrola pred prepísaním

def overwrite():
    tools = [("rsync", [])]
    if sys.platform == "darwin":
        tools.append(("pribalený rsync", ["-forceBundledRsync", "YES"]))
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
        # Server so starým rsyncom od Applu: priečinok na mieste súboru ukáže ako nový, musí sa naň prísť inak.
        if sys.platform == "darwin" and b"openrsync" in subprocess.run(["/usr/bin/rsync", "--version"], capture_output=True).stdout:
            old = fake_ssh("ssh-openrsync" + str(len(flags)), "PATH=/usr/bin:/bin; export PATH")
            _, out = run(*flags, "--overwrite-check", "srv:" + dst, src, ssh=old)
            check(f"{label}: cieľ na serveri s openrsync: oba konflikty",
                  "conflicts=2 " in out and "src/subor |" in out and "src/priecinok |" in out and "incomplete" not in out, out)


# MARK: presun zo servera cez ssh+tar

def removal():
    base = folder("mv")
    src = base + "/server/data"
    put(src + "/stary.txt", "starý")
    put(src + "/meneny.txt", "pred")
    put(src + "/sub/f.txt", "f")
    hook = f"""case $1 in *"tar -cf"*) sh -c "$*"; rc=$?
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
    hook = f"""case $1 in *"tar -cf"*) sh -c "$*"; rc=$?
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
            ssh = fake_ssh("ssh-cut-d", 'case $1 in *"tar -cf"*) sh -c "$*" | head -c 60000; exit 255;; esac')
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
    ssh = fake_ssh("ssh-slow", 'case $1 in *"tar -cf"*) sh -c "$*" | head -c 60000; exec sleep 30;; esac')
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


# MARK: veľký presun – mazanie po dávkach

def batches():
    shell = "/bin/dash" if os.path.exists("/bin/dash") else "sh"
    for label, fail in (("všetky dávky", 0), ("zlyhaná dávka", 2)):
        base = folder(f"batch-{fail}")
        src = base + "/server/data"
        for i in range(2500):
            put(f"{src}/d{i % 7}/sub/f{i}", "x", MTIME)
        hook = f"""case $1 in sh) f='{base}'/script; cat > "$f"
  if grep -q '^f() ' "$f"; then echo >> '{base}/n'; cp "$f" '{base}'/script.$(wc -l < '{base}/n' | tr -d ' ')
    [ $(wc -l < '{base}/n') -eq {fail} ] && {{ echo 'spojenie spadlo' >&2; exit 255; }}; fi
  exec {shell} "$f";; esac"""
        code, out = run("--headless", "move", base + "/ciel", "srv:" + src, "--via-ssh", ssh=fake_ssh(f"ssh-batch-{fail}", hook), timeout=300)
        longest = 0
        for name in os.listdir(base):
            if name.startswith("script."):
                block = 0
                for line in open(base + "/" + name).read().split("\n"):
                    # Ráta sa len príkazy s položkami, nie záver bloku a skriptu.
                    block = 0 if line.startswith("( ") else block + line.startswith(("f '", "l '", "d '", "junk "))
                    longest = max(longest, block)
        left = sum(len(f) for _, _, f in os.walk(src))
        check(f"{label}: jeden blok skriptu má najviac 1000 položiek", 0 < longest <= 1000, f"{longest}\n{out}")
        if fail:
            check("zlyhaná dávka: úloha povie, že mazanie sa nedokončilo a koľko ostalo",
                  code != 0 and "nedokončilo" in out and "spojenie spadlo" in out and 0 < left < 2500, f"{left}\n{out}")
        else:
            check("po dávkach sa zmazalo všetko", code == 0 and not os.path.exists(src), f"{left}\n{out}")


# MARK: archív prišiel celý, ale tar vynechal jednotlivé položky

def server_tar(name, base, entries, errors="", status=0, cut=False):
    """Server, ktorého tar pošle zostavený archív, vypíše `errors` a skončí `status`."""
    archive = f"{base}/{name}.tar"
    with tarfile.open(archive, "w", format=tarfile.GNU_FORMAT) as t:
        for entry, kind, value, mode in entries:
            info = tarfile.TarInfo(entry)
            info.mtime, info.mode, info.type = MTIME, mode, kind
            data = None
            if kind == tarfile.REGTYPE:
                raw = value.encode()
                info.size, data = len(raw), io.BytesIO(raw)
            else:
                info.linkname = value
            t.addfile(info, data)
    if cut:
        with open(archive, "r+b") as f:
            f.truncate(512 * 3)
    with open(f"{base}/{name}.err", "w") as f:
        f.write(errors)
    return fake_ssh("ssh-" + name, f"""case $1 in *"tar -cf"*) cat '{archive}'; cat '{base}/{name}.err' >&2; exit {status};; esac""")


def partial():
    base = folder("part")
    reg, sym, dirs = tarfile.REGTYPE, tarfile.SYMTYPE, tarfile.DIRTYPE
    cases = [
        ("doplnený nulami", [("./data", dirs, "", 0o755), ("./data/ok", reg, "nové", 0o644), ("./data/menil", reg, "\0\0\0", 0o644)],
         "tar: ./data/menil: File shrank by 3 bytes; padding with zeros\n", 1, False, True),
        ("menil sa počas čítania", [("./data/ok", reg, "nové", 0o644), ("./data/menil", reg, "pol", 0o644)],
         "tar: ./data/menil: file changed as we read it\n", 1, False, True),
        ("nečitateľná položka", [("./data/ok", reg, "nové", 0o644)],
         "tar: ./data/nie: Cannot open: Permission denied\ntar: Exiting with failure status due to previous errors\n", 2, False, True),
        ("odkaz sa nedá uložiť", [("./data/ok", reg, "nové", 0o644), ("./data/odkaz", sym, "a" * 5000, 0o777)], "", 0, False, True),
        ("neurčiteľný zmenený súbor", [("./data/ok", reg, "nové", 0o644)],
         "tar: nieco: File shrank by 3 bytes; padding with zeros\n", 1, False, False),
        ("useknutý prúd", [("./data/ok", reg, "nové", 0o644), ("./data/menil", reg, "n" * 4000, 0o644)],
         "tar: ./data/nie: Cannot open: Permission denied\n", 1, True, False),
    ]
    for n, (label, entries, errors, status, cut, delivered) in enumerate(cases):
        here = f"{base}/{n}"
        src, dst = here + "/server/data", here + "/ciel"
        put(src + "/ok", "nové", MTIME)
        put(src + "/menil", "celé", MTIME)
        put(dst + "/data/menil", "dobré")
        ssh = server_tar(f"part-{n}", base, entries, errors, status, cut)
        code, out = run("--headless", "move", dst, "srv:" + src, "--via-ssh", ssh=ssh)
        got = (read(dst + "/data/ok"), read(dst + "/data/menil"))
        check(f"sťahovanie, {label}: " + ("celé položky sú na mieste" if delivered else "na miesto sa nedá nič"),
              got == ("nové" if delivered else None, "dobré"), f"{got}\n{out}")
        check(f"sťahovanie, {label}: chyba a zo servera sa nič nezmazalo",
              code != 0 and read(src + "/ok") == "nové" and read(src + "/menil") == "celé" and not leftovers(dst)
              and ("Prenos nie je úplný" in out) == delivered, out)

    # Skutočný tar „servera“ s nečitateľným súborom.
    src, dst = base + "/real/server/data", base + "/real/ciel"
    put(src + "/a", "a")
    put(src + "/zamknuty", "z")
    os.chmod(src + "/zamknuty", 0)
    code, out = run("--headless", "move", dst, "srv:" + src, "--via-ssh")
    check("sťahovanie so skutočným tar: čiastočný prenos sa ohlási a zdroj ostane",
          code != 0 and os.path.exists(dst + "/data") and read(src + "/a") == "a" and os.path.exists(src + "/zamknuty"), out)
    os.chmod(src + "/zamknuty", 0o644)

    # Nahrávanie s nečitateľným miestnym súborom a priečinkom.
    src, dst = base + "/up/data", base + "/up/server"
    put(src + "/a", "a")
    put(src + "/zamknuty", "z")
    put(src + "/zz/f", "f")
    put(src + "/zavrety/g", "g")
    put(dst + "/data/zamknuty", "dobré")
    os.chmod(src + "/zamknuty", 0)
    os.chmod(src + "/zavrety", 0)
    code, out = run("--headless", "move", "srv:" + dst, src, "--via-ssh")
    os.chmod(src + "/zamknuty", 0o644)
    os.chmod(src + "/zavrety", 0o755)
    check("nahrávanie s nečitateľnou položkou: ostatné sú na serveri, cieľ neprepísaný",
          read(dst + "/data/a") == "a" and read(dst + "/data/zz/f") == "f" and read(dst + "/data/zamknuty") == "dobré", out)
    check("nahrávanie s nečitateľnou položkou: chyba ju menuje a nič sa nezmaže",
          code != 0 and "zamknuty" in out and read(src + "/a") == "a" and read(src + "/zz/f") == "f" and not leftovers(dst), out)

    # tar na serveri nevie vytvoriť jednu položku / nevie zapísať.
    for label, message, delivered in (("nevie vytvoriť odkaz", "x: Can't create 'x': Operation not permitted", True),
                                      ("zlyhaný zápis", "tar: x: Write failed", False)):
        here = folder("up-" + str(int(delivered)))
        put(here + "/bin/tar", f"#!/bin/sh\n/usr/bin/tar \"$@\"\necho \"{message}\" >&2\nexit 1\n")
        os.chmod(here + "/bin/tar", 0o755)
        put(here + "/data/a", "nové")
        put(here + "/server/data/a", "staré")
        ssh = fake_ssh("ssh-servertar-" + str(int(delivered)), f"PATH='{here}/bin':$PATH; export PATH")
        code, out = run("--headless", "move", f"srv:{here}/server", here + "/data", "--via-ssh", ssh=ssh)
        check(f"nahrávanie, server {label}: " + ("rozbalené sa dá na miesto" if delivered else "na miesto sa nedá nič"),
              read(here + "/server/data/a") == ("nové" if delivered else "staré") and code != 0
              and read(here + "/data/a") == "nové" and not leftovers(here + "/server"), out)


# MARK: nepriateľský archív zo servera

def hostile():
    base = folder("evil")
    reg, sym, hard, dirs = tarfile.REGTYPE, tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.DIRTYPE
    out_dir = base + "/mimo"
    put(out_dir + "/poklad", "poklad")
    os.chmod(out_dir + "/poklad", 0o600)
    attacks = [
        ("pevný odkaz von a zápis cez neho", [("./data/h", hard, out_dir + "/poklad", 0o644), ("./data/h", reg, "PWN", 0o644)]),
        ("relatívny pevný odkaz von", [("./data/h", hard, "../../mimo/poklad", 0o644), ("./data/h", reg, "PWN", 0o644)]),
        ("odkaz a súbor cez neho", [("./data/l", sym, out_dir, 0o777), ("./data/l/poklad", reg, "PWN", 0o644)]),
        ("relatívny odkaz a súbor cez neho", [("./data/l", sym, "../../../mimo", 0o777), ("./data/l/poklad", reg, "PWN", 0o644)]),
        ("bodkobodky", [("./data/../../../mimo/poklad", reg, "PWN", 0o644), ("../mimo/nove", reg, "PWN", 0o644)]),
        ("absolútne meno", [(out_dir + "/poklad", reg, "PWN", 0o644), (out_dir + "/nove", reg, "PWN", 0o644)]),
        ("zariadenia", [("./data/dev", tarfile.CHRTYPE, "", 0o666), ("./data/blk", tarfile.BLKTYPE, "", 0o666),
                        ("./data/fifo", tarfile.FIFOTYPE, "", 0o666)]),
        ("setuid a sticky", [("./data", dirs, "", 0o7777), ("./data/s", reg, "x", 0o6755), ("./data/d", dirs, "", 0o7555),
                             ("./data/d/f", reg, "x", 0o644)]),
    ]
    for n, (label, entries) in enumerate(attacks):
        dst = f"{base}/{n}/ciel"
        os.makedirs(dst)
        ssh = server_tar(f"evil-{n}", base, [("./data/ok", reg, "ok", 0o644)] + entries)
        code, out = run("--headless", "copy", dst, "srv:/x/data", "--via-ssh", ssh=ssh)
        safe = (read(out_dir + "/poklad") == "poklad" and os.listdir(out_dir) == ["poklad"]
                and os.stat(out_dir + "/poklad").st_nlink == 1 and stat.S_IMODE(os.stat(out_dir + "/poklad").st_mode) == 0o600)
        bad = []
        for d, names, files in os.walk(dst):
            for name in names + files:
                m = os.lstat(os.path.join(d, name)).st_mode
                if stat.S_ISCHR(m) or stat.S_ISBLK(m) or m & (stat.S_ISUID | stat.S_ISVTX) or (stat.S_ISREG(m) and m & stat.S_ISGID):
                    bad.append(f"{name} {oct(m)}")
        check(f"nepriateľský archív, {label}: nič mimo cieľa ani nebezpečné práva", safe and not bad and not leftovers(dst),
              f"{bad}\n{out}")


# MARK: nezmyselné časy a veľkosti v archíve

def extremes():
    base = folder("extreme")

    def header(name, size=0, mtime=MTIME, pax=None, form=tarfile.PAX_FORMAT):
        info = tarfile.TarInfo(name)
        info.size, info.mtime, info.mode = size, mtime, 0o644
        info.pax_headers = pax or {}
        return info.tobuf(form)

    def body(data):
        return data + bytes(-len(data) % 512)

    def whole(**values):
        return header("./data/f", size=4, **values) + body("nové".encode()[:4])

    cases = [(f"čas pax {value}", whole(pax={"mtime": value}))
             for value in ("1e300", "-1e300", "nan", "inf", "99999999999999999999", "-9223372036854775808",
                           "9223372036854774784")]
    cases += [(f"čas base-256 {value}", whole(mtime=value, form=tarfile.GNU_FORMAT))
              for value in (2 ** 62, -(2 ** 62), 2 ** 80)]
    record = b"9223372036854775807 path=x\n"
    long_header = bytearray(header("./x", size=len(record), form=tarfile.USTAR_FORMAT))
    long_header[156] = ord("x")
    long_header[148:156] = b"        "
    long_header[148:156] = b"%06o\0 " % sum(long_header)
    cases += [
        ("veľkosť pax mimo rozsahu", header("./data/f", pax={"size": "99999999999999999999"})),
        ("veľkosť pax najväčšia", header("./data/f", pax={"size": "9223372036854775807"})),
        ("veľkosť base-256 obrovská", header("./data/f", size=2 ** 80, form=tarfile.GNU_FORMAT)),
        ("dĺžka záznamu pax obrovská", bytes(long_header) + body(record)),
    ]
    for n, (label, blocks) in enumerate(cases):
        here = f"{base}/{n}"
        src, dst = here + "/server/data", here + "/ciel"
        put(src + "/f", "data", MTIME)
        os.makedirs(dst)
        with open(here + "/a.tar", "wb") as f:
            f.write(blocks + bytes(1024))
        ssh = fake_ssh(f"ssh-extreme-{n}", f"""case $1 in *"tar -cf"*) cat '{here}/a.tar'; exit 0;; esac""")
        code, out = run("--headless", "move", dst, "srv:" + src, "--via-ssh", ssh=ssh)
        check(f"{label}: appka nespadne a zdroj na serveri ostane", code > 0 and read(src + "/f") == "data", f"{code}\n{out}")


# MARK: práva priečinkov

def modes():
    base = folder("modes")
    dirs, reg = tarfile.DIRTYPE, tarfile.REGTYPE
    dst, outside = base + "/ciel", base + "/mimo"
    put(dst + "/data/uz/x", "x")
    put(outside + "/f")
    os.chmod(outside, 0o700)
    os.chmod(dst + "/data/uz", 0o755)
    os.symlink(outside, dst + "/data/secret")
    ssh = server_tar("modes", base, [("./data", dirs, "", 0o755), ("./data/uz", dirs, "", 0o500), ("./data/uz/nove", dirs, "", 0o500),
                                     ("./data/uz/nove/f", reg, "f", 0o644), ("./data/secret", dirs, "", 0o500)])
    code, out = run("--headless", "copy", dst, "srv:/x/data", "--via-ssh", "--excludes", "secret", ssh=ssh)
    mode = lambda p: stat.S_IMODE(os.stat(p).st_mode)
    check("nový priečinok v zlúčenom dostane práva zo servera", code == 0 and mode(dst + "/data/uz/nove") == 0o500,
          f"{oct(mode(dst + '/data/uz/nove'))}\n{out}")
    check("existujúcemu priečinku sa práva nemenia", mode(dst + "/data/uz") == 0o755, out)
    check("vynechaná položka nezmení práva cez odkaz v cieli", mode(outside) == 0o700, f"{oct(mode(outside))}\n{out}")


# MARK: súbory a obsah priečinka priamo do cieľa na serveri

def upload():
    base = folder("upload")
    put(base + "/lokal/a.txt", "a")
    put(base + "/lokal/b č.txt", "b")
    put(base + "/lokal/data/c", "c")
    os.symlink("a.txt", base + "/lokal/odkaz")
    for name, sources, flags in (("jeden súbor", ["a.txt"], []), ("viac položiek", ["a.txt", "b č.txt", "odkaz", "data"], []),
                                 ("obsah priečinka", ["data"], ["--contents"])):
        dst = base + "/server/" + name
        os.makedirs(dst)
        code, out = run("--headless", "copy", "srv:" + dst, *[base + "/lokal/" + s for s in sources], "--via-ssh", *flags)
        want = ["c"] if flags else sources
        check(f"nahratie ({name}) skončí v poriadku", code == 0 and sorted(os.listdir(dst)) == sorted(want), f"{code} {os.listdir(dst)}\n{out}")
    os.makedirs(base + "/server/presun")
    code, out = run("--headless", "move", "srv:" + base + "/server/presun", base + "/lokal/a.txt", "--via-ssh")
    check("presun súboru na server ho zo zdroja zmaže", code == 0 and read(base + "/server/presun/a.txt") == "a"
          and not os.path.exists(base + "/lokal/a.txt"), out)


# MARK: odkaz na priečinok, ktorý už v cieli je

def links():
    base = folder("links")
    # `mv` bez -T aj -h (ani GNU, ani BSD): skript musí vystačiť so zmazaním samotného odkazu.
    put(base + "/bin/mv", '#!/bin/sh\ncase $1 in -*[Th]*) echo "mv: invalid option" >&2; exit 1;; esac\nexec /bin/mv "$@"\n')
    os.chmod(base + "/bin/mv", 0o755)
    plain = fake_ssh("ssh-plain-mv", f"PATH='{base}/bin':$PATH; export PATH")
    for n, (label, up, ssh) in enumerate((("sťahovanie", False, SSH), ("nahrávanie", True, SSH),
                                          ("nahrávanie, mv bez -T a -h", True, plain))):
        here = f"{base}/{n}"
        src, dst, outside = here + "/src/data", here + "/ciel", here + "/mimo"
        put(src + "/priecinok/f", "f")
        put(outside + "/poklad", "poklad")
        os.symlink("priecinok", src + "/odkaz")
        os.symlink("priecinok", src + "/priecinok/vnoreny-von")
        os.symlink("priecinok", src + "/von")
        os.makedirs(dst + "/data/priecinok")
        os.symlink(outside, dst + "/data/von")
        os.symlink(outside, dst + "/data/priecinok/vnoreny-von")

        def copy(*flags):
            target, source = ("srv:" + dst, src) if up else (dst, "srv:" + src)
            return run("--headless", "copy", target, source, "--via-ssh", *flags, ssh=ssh)

        def untouched():
            return os.listdir(outside) == ["poklad"] and read(outside + "/poklad") == "poklad"

        def replaced():
            return all(os.path.islink(p) and os.readlink(p) == "priecinok"
                       for p in (dst + "/data/odkaz", dst + "/data/von", dst + "/data/priecinok/vnoreny-von"))

        code, out = copy("--skip-existing")
        check(f"{label}: preskočiť existujúce nechá odkaz na priečinok", code == 0 and untouched()
              and os.readlink(dst + "/data/von") == outside, out)
        for turn in ("prvý", "druhý"):
            code, out = copy()
            check(f"{label}: {turn} prenos odkazu na priečinok prejde, odkaz von sa nahradí a priečinok mimo ostane",
                  code == 0 and replaced() and untouched() and not leftovers(dst)
                  and sorted(os.listdir(dst + "/data/priecinok")) == ["f", "vnoreny-von"], f"{code}\n{out}")

        # Súbor ani priečinok sa cez odkaz v cieli nezapíšu.
        for kind, path in (("súbor", "/subor"), ("priečinok", "/zlozka/g")):
            put(src + path, "nové")
            name = path.split("/")[1]
            os.symlink(outside, dst + "/data/" + name)
            code, out = copy()
            check(f"{label}: {kind} na mieste odkazu na priečinok sa nezapíše", code != 0 and "rovnakým názvom" in out
                  and untouched() and os.path.islink(dst + "/data/" + name), f"{code}\n{out}")
            os.remove(dst + "/data/" + name)
            shutil.rmtree(f"{src}/{name}") if os.path.isdir(f"{src}/{name}") else os.remove(f"{src}/{name}")

        # Skutočný priečinok v cieli sa odkazom nenahradí.
        os.remove(dst + "/data/odkaz")
        put(dst + "/data/odkaz/zostane", "z")
        code, out = copy()
        check(f"{label}: odkaz nenahradí skutočný priečinok", code != 0 and read(dst + "/data/odkaz/zostane") == "z"
              and os.listdir(dst + "/data/odkaz") == ["zostane"], f"{code}\n{out}")


# MARK: „~//“ ostáva v domovskom priečinku

def tilde():
    base = folder("tilde")
    home = base + "/home"
    absolute = base + "/abs/data"
    inside = home + absolute
    put(absolute + "/f", "mimo domova")
    put(inside + "/f", "doma")
    ssh = fake_ssh("ssh-home", f"HOME='{home}'; export HOME; cd \"$HOME\"")
    code, out = run("--headless", "move", base + "/ciel", "srv:~/" + absolute, "--via-ssh", ssh=ssh)
    check("~//cesta: presunie a zmaže v domovskom priečinku, nie absolútnu cestu",
          code == 0 and read(base + "/ciel/data/f") == "doma" and read(absolute + "/f") == "mimo domova"
          and not os.path.exists(inside), out)
    put(home + "/nechaj", "x")
    for source in ("srv:~", "srv:~/", "srv:~///", "srv:~/./", "srv:~/../home"):
        code, out = run("--headless", "move", base + "/ciel2", source, "--via-ssh", ssh=ssh)
        check(f"presun {source} sa odmietne", code != 0 and read(home + "/nechaj") == "x", out)


# MARK: mená, ktoré disk považuje za jedno

def folding():
    base = folder("fold")
    put(base + "/a/σ.txt", "AAAA", MTIME)
    put(base + "/b/ς.txt", "BBBB", MTIME)
    code, out = run("--headless", "move", base + "/ciel", f"srv:{base}/a", f"srv:{base}/b", "--via-ssh", "--contents")
    kept = [read(base + "/a/σ.txt"), read(base + "/b/ς.txt"), read(base + "/ciel/σ.txt"), read(base + "/ciel/ς.txt")]
    check("σ a ς: presun nestratí ani jeden obsah", "AAAA" in kept and "BBBB" in kept, f"{kept}\n{out}")
    put(base + "/c/ς", "C")
    put(base + "/d/σ", "D")
    code, out = run("--headless", "copy", base + "/ciel2", base + "/c/ς", base + "/d/σ")
    check("σ a ς sú pre kontrolu zdrojov jeden názov", code != 0 and not os.path.exists(base + "/ciel2/σ"), out)


# MARK: hlásenia

def messages():
    base = folder("msg")
    put(base + "/server/data/x", "x")
    os.makedirs(base + "/ciel/data/x")
    code, out = run("--headless", "copy", base + "/ciel", f"srv:{base}/server/data", "--via-ssh")
    check("sťahovanie: chyba ukladania nehovorí o kóde 0", code != 0 and "rovnakým názvom" in out and "kódom 0" not in out, out)
    put(base + "/up/data/x", "x")
    os.makedirs(base + "/server2/data/x")
    code, out = run("--headless", "copy", f"srv:{base}/server2", base + "/up/data", "--via-ssh")
    check("nahrávanie: hlásenie o rovnakom názve bez zatúlanej zátvorky", code != 0 and "názvom: x" in out and "názvom: )" not in out, out)


# MARK: zrušenie počas mazania

def cancel_removal():
    base = folder("stop")
    src = base + "/server/data"
    for i in range(2500):
        put(f"{src}/f{i}", "x", MTIME)
    hook = f"""case $1 in sh) f='{base}'/script; cat > "$f"
  if grep -q '^f() ' "$f"; then echo >> '{base}/n'; ps -o pid=,ppid=,command= -p $PPID >> '{base}/parent'; kill -TERM $PPID; sleep 1; fi
  exec sh "$f";; esac"""
    code, out = run("--headless", "move", base + "/ciel", "srv:" + src, "--via-ssh", ssh=fake_ssh("ssh-stop", hook), timeout=300)
    left = len(os.listdir(src)) if os.path.isdir(src) else 0
    with open(base + "/n") as f:
        calls = len(f.readlines())
    check("zrušenie počas mazania: ďalšia dávka sa už nepošle", calls == 1 and left >= 1400 and code != 0
          and len(os.listdir(base + "/ciel/data")) == 2500, f"{calls} {left}\n{read(base + '/parent')}\n{out}")


# MARK: server s iným jazykom

def language():
    base = folder("lang")
    src, dst = base + "/server/data", base + "/ciel"
    put(src + "/menil", "celé", MTIME)
    put(dst + "/data/menil", "dobré")
    # tar „servera“ doplní súbor nulami a hlási to po nemecky, ak mu jazyk hlásení nikto neprepne na C.
    put(base + "/bin/tar", '''#!/bin/sh
/usr/bin/tar "$@"
if [ "${LC_ALL:-$LC_MESSAGES}" = C ]; then echo "tar: ./data/menil: File shrank by 3 bytes; padding with zeros" >&2
else echo "tar: ./data/menil: Datei wurde um 3 Bytes kleiner; mit Nullen aufgefüllt" >&2; fi
exit 1
''')
    os.chmod(base + "/bin/tar", 0o755)
    ssh = fake_ssh("ssh-lang", f"PATH='{base}/bin':$PATH; LC_ALL=de_DE.UTF-8; export PATH LC_ALL")
    code, out = run("--headless", "move", dst, "srv:" + src, "--via-ssh", ssh=ssh)
    check("server s LC_ALL: doplnený súbor neprepíše dobrý", code != 0 and read(dst + "/data/menil") == "dobré"
          and read(src + "/menil") == "celé", out)
    # Nahrávanie: jedna položka sa na serveri nedá vytvoriť, ostatné sa majú dať na miesto v každom jazyku.
    put(base + "/lokal/data/ok", "nové")
    os.makedirs(base + "/server2")
    put(base + "/bin/tar", '''#!/bin/sh
/usr/bin/tar "$@" || exit
if [ "${LC_ALL:-$LC_MESSAGES}" = C ]; then echo "tar: data/x: Cannot create symlink to 'y': File name too long" >&2
else echo "tar: data/x: Kann symbolische Verknüpfung auf »y« nicht erstellen" >&2; fi
exit 2
''')
    code, out = run("--headless", "copy", "srv:" + base + "/server2", base + "/lokal/data", "--via-ssh", ssh=ssh)
    check("server s LC_ALL: nahrávanie dá celé položky na miesto a chybu povie",
          code != 0 and read(base + "/server2/data/ok") == "nové", out)


# MARK: cieľ na FAT (časy po 2 s)

def fat():
    if sys.platform != "darwin":
        return
    base = folder("fat")
    image, point = base + "/fat.dmg", base + "/disk"
    os.makedirs(point)
    try:
        made = subprocess.run(["hdiutil", "create", "-size", "20m", "-fs", "MS-DOS", "-volname", "RSCFAT", image],
                              capture_output=True, timeout=120)
        if made.returncode or subprocess.run(["hdiutil", "attach", "-nobrowse", "-mountpoint", point, image],
                                             capture_output=True, timeout=120).returncode:
            print("      (obraz FAT sa nedá vytvoriť – preskočené)")
            return
        src = base + "/server/data"
        for i in range(6):
            put(f"{src}/f{i}", "x" * i, MTIME + i)
        code, out = run("--headless", "move", point, "srv:" + src, "--via-ssh")
        check("presun na FAT: zmaže sa všetko, hoci disk časy zaokrúhli", code == 0 and not os.path.exists(src), out)
    finally:
        if os.path.ismount(point):
            subprocess.run(["hdiutil", "detach", "-force", point], capture_output=True, timeout=60)


# Po prekročení časového limitu (run_limited.py) príde TERM: skončiť cez finally, aby sa obraz disku odpojil.
signal.signal(signal.SIGTERM, lambda *_: sys.exit(124))

GROUPS = [overwrite, removal, truncation, rules, mirror, relay, duplicates, batches, partial, hostile, extremes, modes, folding,
          messages, cancel_removal, language, fat, tilde, upload, links]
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
