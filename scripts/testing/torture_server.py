#!/usr/bin/env python3
"""Týranie prenosov cez ssh proti skutočnému Linuxu (RSC_TEST_LINUX z ~/.config/rsync-commander-dev/test-all.env).

    python3 scripts/testing/torture_server.py [--seed N] [--seconds 120] [--only FILTER] [--host SERVER] [jadro]

Na serveri sa pracuje LEN v jednom priečinku /tmp/rsct-tyranie.XXXXXXXXXX (mktemp); maže sa len on. Scenáre: nahratie,
stiahnutie, presun, zrkadlenie, verzie, to isté bez rsyncu na serveri (--via-ssh, tar), server → server cez tento počítač
(--via-mac, dva vymyslené názvy toho istého stroja), priamy prenos A → B na ten istý stroj (musí sa odmietnuť).
Udalosti: zrušenie, prerušené spojenie (zabité ssh), zabité jadro, zmena limitu, pozastavenie, zmena zdroja.

Invarianty ako v torture_test.py (1 nič sa nestratí, 2 zdroj sa nemení, 3 žiadne falošné „ok“, 4 cieľ nie je pomiešaný,
5 mimo sa nič nezmení, 6 ďalší beh dokončí bez zvyškov, 7 nič neostane bežať – ani na serveri)."""
import json, os, random, re, shlex, shutil, signal, subprocess, sys, threading, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import torture_common as C
import torture_test as T

OPS = ["push-copy", "push-move", "push-mirror", "push-versions", "pull-copy", "pull-move", "pull-mirror", "pull-versions",
       "tarpush-copy", "tarpush-move", "tarpull-copy", "tarpull-move", "relay-copy", "relay-move", "relay-mirror",
       "pair-refused", "tarpush-mirror"]
EVENTS = ["none", "cancel", "killssh", "killengine", "limit", "pause", "change"]
BASE_RE = re.compile(r"^/tmp/rsct-tyranie\.[A-Za-z0-9]{6,}$")
HOST, BASE, OWN_BASE = None, None, False

# Výpis stromu na serveri: to isté, čo robí T.scan.
SCAN = r'''
import hashlib, json, os, stat, sys
root = sys.argv[1]
out = {}
def digest(p):
    h = hashlib.sha256()
    try:
        f = open(p, "rb")
    except PermissionError:
        m = stat.S_IMODE(os.lstat(p).st_mode); os.chmod(p, 0o600)
        try:
            with open(p, "rb") as f: return hashlib.sha256(f.read()).hexdigest()
        finally: os.chmod(p, m)
    with f:
        for b in iter(lambda: f.read(1 << 20), b""): h.update(b)
    return h.hexdigest()
def walk(folder, rel):
    try: names = os.listdir(folder)
    except (FileNotFoundError, NotADirectoryError, PermissionError): return
    for n in names:
        if n == ".DS_Store" or n.startswith("._"): continue
        p, r = folder + "/" + n, (rel + "/" + n if rel else n)
        s = os.lstat(p)
        if stat.S_ISLNK(s.st_mode): out[r] = ["link", os.readlink(p), 0, s.st_mtime]
        elif stat.S_ISDIR(s.st_mode): out[r] = ["dir", "", 0, s.st_mtime]; walk(p, r)
        elif stat.S_ISREG(s.st_mode): out[r] = ["file", digest(p), s.st_size, s.st_mtime]
        else: out[r] = ["other", "", 0, s.st_mtime]
walk(root, "")
sys.stdout.write(json.dumps(out))
'''


class ServerError(Exception):
    pass


def ssh(command, data=None, timeout=90, check=True):
    code, out, err = T.bounded(["/usr/bin/ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ControlMaster=no",
                                "-o", "ControlPath=none", "-o", "ServerAliveInterval=5", "-o", "ServerAliveCountMax=3",
                                "--", HOST, command], timeout, data)
    if check and code != 0:
        raise ServerError("ssh zlyhalo (%s): %s" % (code, err.decode("utf-8", "replace")[-300:]))
    return code, out


def inside(path):
    """Každá cesta, s ktorou sa na serveri niečo robí, musí byť v našom priečinku."""
    if not BASE or not BASE_RE.match(BASE) or not (path == BASE or path.startswith(BASE + "/")) or ".." in path.split("/"):
        raise ServerError("cesta mimo testovacieho priečinka: " + repr(path))
    return path


def remote_remove(path):
    q = shlex.quote(inside(path))
    ssh(f"if [ -d {q} ]; then chmod -R u+rwX -- {q} 2>/dev/null; rm -rf -- {q}; fi", check=False)


def collapse(listing, twins):
    """Výpis zo servera s menami v NFC. Linux môže mať to isté meno v NFC aj NFD ako dva súbory: pod menom v NFC je
    vtedy ten, ktorý je naozaj v NFC (tak posiela jadro cez tar), druhý ostane pod svojím skutočným menom."""
    out = {}
    for name, v in sorted(listing.items(), key=lambda x: x[0] != T.norm(x[0])):   # mená v NFC prvé
        key = T.norm(name)
        if key in out:
            twins.add(key)
            key = name
        out[key] = T.Item(v[0], T.norm(v[1]) if v[0] == "link" else v[1], v[2], v[3])
    return out


class Tree:
    """Priečinok na tomto počítači alebo na serveri."""

    def __init__(self, path, remote):
        self.path, self.remote = path, remote
        self.twins = set()   # mená, ktoré sú na serveri v dvoch zápisoch diakritiky naraz

    @property
    def spec(self):
        return HOST_ALIAS[0] + ":" + self.path if self.remote else self.path

    def scan(self):
        if not self.remote:
            return T.scan(self.path)
        _, out = ssh("python3 -I - " + shlex.quote(inside(self.path)), SCAN.encode())
        return collapse(json.loads(out), self.twins)

    def upload(self, staging):
        """Naplní priečinok na serveri z miestnej predlohy (tar cez ssh, nezávisle od jadra)."""
        env = dict(os.environ, COPYFILE_DISABLE="1")
        extra = ["--no-mac-metadata", "--no-xattrs"] if T.MAC else []
        code, data, err = T.bounded(["tar"] + extra + ["-cf", "-", "-C", staging, "."], 60, env=env)
        if code != 0:
            raise ServerError("tar zlyhal: " + err.decode("utf-8", "replace")[-300:])
        q = shlex.quote(inside(self.path))
        ssh(f"mkdir -p -- {q} && tar -xf - --no-same-owner -C {q}", data)


HOST_ALIAS = ["rsct-a", "rsct-b"]


def setup(args):
    global HOST, BASE, OWN_BASE
    HOST = args.host
    if not HOST:
        try:
            for line in open(os.path.expanduser("~/.config/rsync-commander-dev/test-all.env")):
                if line.startswith("RSC_TEST_LINUX="):
                    HOST = line.split("=", 1)[1].strip().strip("'\"")
        except OSError:
            pass
    if not HOST or not re.match(r"^[A-Za-z0-9][A-Za-z0-9._@-]*$", HOST):
        sys.exit("nie je nastavený stroj s Linuxom (RSC_TEST_LINUX alebo --host)")
    if args.remote_base:
        BASE = args.remote_base
        inside(BASE)
    else:
        BASE = make_base()
        OWN_BASE = True
    # Ssh, ktoré používa jadro aj jeho rsync: bez zdieľaného spojenia (zabitie = skutočné prerušenie), vymyslené
    # názvy rsct-a / rsct-b vedú na ten istý stroj (server → server cez tento počítač).
    wrapper = T.WORK + "/ssh"
    with open(wrapper, "w") as f:
        f.write("""#!/bin/bash
args=()
for a in "$@"; do case $a in rsct-a|rsct-b) a=%s;; esac; args+=("$a"); done
exec /usr/bin/ssh -o ControlMaster=no -o ControlPath=none -o BatchMode=yes -o ConnectTimeout=10 \\
    -o ServerAliveInterval=5 -o ServerAliveCountMax=3 "${args[@]}"
""" % shlex.quote(HOST))
    os.chmod(wrapper, 0o700)
    os.environ["RSC_SSH_TOOL"] = wrapper
    os.environ["RSC_RELAY_ROOT"] = T.WORK + "/relay"


def make_base():
    _, out = ssh("mktemp -d /tmp/rsct-tyranie.XXXXXXXXXX")
    path = out.decode().strip()
    if not BASE_RE.match(path):
        sys.exit("mktemp na serveri vrátil neočakávanú cestu: " + repr(path))
    return path


def teardown():
    if OWN_BASE and BASE:
        try:
            remote_remove(BASE)
        except Exception as error:
            print("priečinok na serveri ostal:", BASE, error)


def parameters(index):
    order = random.Random(f"{T.SEED}/server")
    ops, events = OPS[:], EVENTS[:]
    order.shuffle(ops)
    order.shuffle(events)
    rng = random.Random(f"{T.SEED}/s/{index}")
    op = ops[index % len(ops)]
    event = events[(index + index // len(events)) % len(events)]
    if event == "change" and not op.startswith(("push", "tarpush")):
        event = "cancel"
    if event in ("limit", "pause") and op.startswith("tar") and event == "pause":
        event = "killssh"
    if op.endswith("refused") or op == "tarpush-mirror":
        event = "none"
    # Vstavaný rsync macOS appka pri cestách s medzerami na serveri zámerne odmieta; rsync cez ssh sa preto skúša len
    # s rsyncom z Homebrew. Bez rsyncu na serveri (tar) na ňom nezáleží.
    c = {"index": index, "op": op, "event": event, "rsync": rng.choice(T.RSYNCS) if op.startswith("tar") else T.RSYNCS[0], "verify": rng.random() < 0.55,
         "nolang": rng.random() < 0.5, "fill": rng.choice([0, 0.3, 0.6]), "unreadable": rng.random() < 0.15, "rng": rng}
    c["name"] = "s%03d-%s-%s-%s" % (index, op, event, c["rsync"])
    return c


def arguments(c, mode, dest, source, stamp, bw, contents):
    args = [T.ENGINE] + (["-forceBundledRsync", "YES"] if c["rsync"] == "bundled" else [])
    args += ["--headless", mode, dest, source, "--json", "--control"]
    if contents:
        args.append("--contents")
    if not c["verify"]:
        args.append("--no-verify")
    if c["op"].endswith("versions"):
        args += ["--backup-dir", f"{T.VERSIONS}/2026-12-01_{stamp}"]
    if c["op"].startswith("tar"):
        args.append("--via-ssh")
    if c["op"].startswith(("relay", "pair")):
        if c["op"].startswith("relay"):
            args.append("--via-mac")
    if bw:
        args += ["--bw", str(bw)]
    return args


def descendants(pid, name):
    out = subprocess.run(["ps", "-axww", "-o", "pid=,ppid=,command="], capture_output=True, timeout=60).stdout.decode("utf-8", "replace")
    table = [(int(p[0]), int(p[1]), p[2]) for p in (l.split(None, 2) for l in out.splitlines()) if len(p) == 3]
    mine, grew = {pid}, True
    while grew:
        grew = False
        for child, parent, _ in table:
            if parent in mine and child not in mine:
                mine.add(child)
                grew = True
    return [child for child, _, command in table if child in mine and child != pid and os.path.basename(command.split()[0]) == name]


def remote_processes(folder):
    """Procesy na serveri, ktoré majú v príkaze priečinok prípadu."""
    marker = inside(folder)
    # [/] v hľadanom výraze: pgrep nenájde sám seba ani shell, ktorý ho spustil.
    pattern = "[/]" + re.escape(marker[1:])
    _, out = ssh("pgrep -af -- " + shlex.quote(pattern) + " || true")
    return [line for line in out.decode("utf-8", "replace").splitlines() if line.strip()]


def run_case(c):
    rng = c["rng"]
    k = T.Checker(c)
    op, event = c["op"], c["event"]
    family, action = op.split("-")
    name = f"k{c['index']:03d}"
    local, remote = f"{T.WORK}/{name}", f"{BASE}/{name}"
    staging_src, staging_dst, probe = local + "/predloha/Zdroj ž", local + "/predloha/cieľ", local + "/skúška"
    src_remote = family in ("pull", "tarpull", "relay", "pair")
    dst_remote = family in ("push", "tarpush", "relay", "pair")
    source = Tree(f"{remote}/S/Zdroj ž", True) if src_remote else Tree(local + "/S/Zdroj ž", False)
    dest = Tree(f"{remote}/D/Cieľ", True) if dst_remote else Tree(local + "/D/Cieľ", False)
    guard_local, guard_remote = local + "/stráž", remote + "/stráž"
    try:
        for d in (staging_src, staging_dst, probe, guard_local):
            os.makedirs(d)
        T.write(guard_local + "/strážny.txt", b"nedotknutelne", 1_600_000_000)
        ssh("mkdir -p -- {0} && printf nedotknutelne > {0}/strážny.txt".format(shlex.quote(inside(guard_remote))))
        try:
            os.symlink("x", probe + "/o")
            c["links"] = True
            os.unlink(probe + "/o")
        except OSError:
            c["links"] = False
        contents = action in ("mirror", "move") and rng.random() < 0.4 or (family == "relay" and rng.random() < 0.3)
        c["guard"] = guard_remote if src_remote else guard_local
        unreadable_case, c["unreadable"] = c["unreadable"], c["unreadable"] and not src_remote
        T.make_source(rng, staging_src, probe, c)
        src_items = T.scan(staging_src)
        prefix = "" if contents else "Zdroj ž/"
        base = staging_dst if contents else staging_dst + "/Zdroj ž"
        guard_dst = guard_remote if dst_remote else guard_local
        T.make_destination(rng, base, src_items, staging_src, guard_dst, c)

        if source.remote:
            source.upload(staging_src)
            if unreadable_case:
                q = shlex.quote(inside(source.path + "/bez práv na serveri.bin"))
                ssh(f"printf tajne > {q} && chmod 000 {q}")
        else:
            shutil.copytree(staging_src, source.path, symlinks=True, ignore=None) if not c["unreadable"] else copy_unreadable(staging_src, source.path)
        if dest.remote:
            dest.upload(staging_dst)
        else:
            os.makedirs(os.path.dirname(dest.path), exist_ok=True)
            shutil.copytree(staging_dst, dest.path, symlinks=True)
        src0, dst0 = source.scan(), dest.scan()
        wanted = {prefix + key: item for key, item in src0.items() if item.kind != "dir"}
        unreadable = {prefix + T.norm(x) for x in ("bez práv.bin", "bez práv na serveri.bin") if T.norm(x) in src0}
        outside_links = set()
        if family == "relay":
            # Cez tento počítač sa sťahuje so --safe-links: odkazy vedúce mimo kopírovaného stromu sa zámerne vynechajú.
            for key, item in wanted.items():
                if item.kind == "link":
                    inner = key[len(prefix):] if contents else key
                    if item.value.startswith("/") or os.path.normpath(os.path.join(os.path.dirname(inner), item.value)).startswith(".."):
                        outside_links.add(key)

        mode = action if action in ("mirror", "move") else "copy"
        if family == "pair":
            mode = "copy"
        source_spec = source.spec
        dest_spec = HOST_ALIAS[1 if family in ("relay", "pair") else 0] + ":" + dest.path if dest.remote else dest.path

        bw = rng.choice([1, 2, 4]) if event != "none" else 0
        changed = {}

        def act(r):
            if event == "cancel":
                r.send("cancel")
            elif event == "killssh":
                for _ in range(300):
                    pids = descendants(r.p.pid, "ssh")
                    if pids or r.p.poll() is not None:
                        break
                    time.sleep(0.02)
                for pid in pids:
                    T.kill(pid)
                r.killed = bool(pids)
            elif event == "killengine":
                T.kill(r.p.pid)
            elif event == "limit":
                for value in (rng.choice([1, 8]), rng.choice([0, 3])):
                    r.send("limit %d" % value)
                    time.sleep(rng.uniform(0.05, 0.8))
            elif event == "pause":
                for _ in range(rng.randint(1, 3)):
                    r.send("pause")
                    time.sleep(rng.uniform(0.3, 1.5))
                    r.send("pause")
                    time.sleep(rng.uniform(0.1, 0.8))
            elif event == "change":
                big = [key for key, i in src0.items() if i.kind == "file" and i.size > 1_000_000 and key.startswith("veľký")]
                if big:
                    key = rng.choice(big)
                    try:
                        with open(source.path + "/" + key, "r+b") as f:
                            f.seek(rng.randrange(0, 1_000_000))
                            f.write(rng.randbytes(5000))
                            f.seek(0, 2)
                            f.write(rng.randbytes(rng.choice([0, 7000])))
                            f.flush()
                            gone = os.fstat(f.fileno()).st_nlink == 0
                        if not gone:
                            changed[prefix + key] = T.Item("file", T.digest(source.path + "/" + key), os.path.getsize(source.path + "/" + key))
                    except OSError:
                        pass

        def start(stamp, limit, trigger=None):
            r = T.Run(c, arguments(c, mode, dest_spec, source_spec, stamp, limit, contents), trigger)
            if r.timeout:
                k.fail(7, f"jadro neskončilo do {T.ENGINE_LIMIT} s: {r.tail()}")
            # rsync tu a procesy na serveri po skončení jadra
            end = time.time() + 20
            while time.time() < end and (T.processes(local) or T.processes(BASE)):
                time.sleep(0.2)
            for pid, _, command in T.processes(local) + T.processes(BASE):
                k.fail(7, "ostal bežať rsync: " + command[:200])
                T.kill(pid)
            end = time.time() + 25
            left = remote_processes(remote)
            while left and time.time() < end:
                time.sleep(1)
                left = remote_processes(remote)
            if left:
                k.fail(7, f"na serveri ostal bežať proces: {left[0][:200]}")
                for line in left:
                    pid = line.split()[0]
                    if pid.isdigit():
                        ssh(f"kill -9 {int(pid)} 2>/dev/null || true", check=False)
            return r

        trigger = (rng.uniform(0.2, 1.8), rng.choice([0, 0, 2, 3]), act) if event != "none" else None
        first = start("1000", bw, trigger)
        fired = first.fired and (event != "killssh" or getattr(first, "killed", False))
        if T.STOP.is_set():
            return None
        interrupted = event in ("cancel", "killssh", "killengine") and fired

        def outside(when):
            if T.digest(guard_local + "/strážny.txt") != T.hashlib.sha256(b"nedotknutelne").hexdigest() or sorted(os.listdir(guard_local)) != ["strážny.txt"]:
                k.fail(5, when + ": zmenil sa miestny strážny priečinok")
            now = Tree(guard_remote, True).scan()
            if set(now) != {T.norm("strážny.txt")} or now[T.norm("strážny.txt")].value != T.hashlib.sha256(b"nedotknutelne").hexdigest():
                k.fail(5, when + ": zmenil sa strážny priečinok na serveri")

        def content(key):
            return src_items[key[len(prefix):]].path

        def check(when, r, last_interrupted):
            now, state = source.scan(), dest.scan()
            for key, item in src0.items():
                full = prefix + key
                expected = changed.get(full, item)
                if key not in now:
                    if mode != "move":
                        k.fail(2, f"{when}: zo zdroja zmizlo {key!r}")
                    elif item.kind != "dir" and not expected.same(state.get(full)):
                        have = state.get(full)
                        k.fail(1, f"{when}: zdroj zmazaný, ale v cieli nie je rovnaký obsah: {key!r} (v cieli {have and (have.kind, have.size)})")
                elif item.kind != "dir" and not expected.same(now[key]):
                    k.fail(2, f"{when}: v zdroji sa zmenil obsah {key!r}")
            if set(now) - set(src0):
                k.fail(2, f"{when}: v zdroji pribudlo {T.short(set(now) - set(src0))}")
            for key, item in wanted.items():
                have, old = state.get(key), dst0.get(key)
                if have is None or key in changed or item.same(have) or (old and old.same(have)) or have.kind == "dir":
                    continue
                prefix_of = False
                if have.kind == "file" and item.kind == "file" and have.size < item.size:
                    path = content(key)
                    if os.access(path, os.R_OK):
                        with open(path, "rb") as f:
                            prefix_of = T.hashlib.sha256(f.read(have.size)).hexdigest() == have.value
                if prefix_of and not r.ok and family != "tarpush" and family != "tarpull":
                    k.note("--partial nechal po prerušení odseknutý súbor")
                else:
                    k.fail(4, f"{when}: pod pravým menom je iný obsah: {key!r} ({have.size} B, {'začiatok zdroja' if prefix_of else 'pomiešaný'})")
            versions = {}
            for key, item in state.items():
                parts = key.split("/", 2)
                if len(parts) == 3 and parts[0] == T.VERSIONS and item.kind != "dir":
                    versions.setdefault(parts[2], []).append(item)
                    plain = re.sub(r" \(p(?:ô|o\u0302)vodn(?:ý|y\u0301)(?: \d+)?\)(?=(?:\.[^./]*)?$)", "", parts[2])
                    versions.setdefault(plain, []).append(item)
            replaced_dirs = [x for x in wanted if x in dst0 and dst0[x].kind == "dir"]
            for key, old in dst0.items():
                if old.kind == "dir" or key.startswith(T.VERSIONS + "/"):
                    continue
                have = state.get(key)
                if old.same(have) or (old.kind == "link" and have is None and key in wanted and not r.ok):
                    continue
                if op.endswith("versions"):
                    in_way = any(key == x or key.startswith(x + "/") for x in replaced_dirs)
                    if not in_way and not any(old.same(v) for v in versions.get(key, [])):
                        k.fail(4, f"{when}: starý obsah {key!r} nie je ani v cieli, ani vo verziách")
                    continue
                allowed = key in wanted and have is not None and (changed.get(key, wanted[key]).same(have) or wanted[key].same(have))
                if key in wanted and have is not None and have.kind == "file" and not r.ok and family in ("push", "pull", "relay"):
                    continue   # odseknutý súbor od --partial už hlási kontrola vyššie
                if not allowed:
                    gone_ok = mode == "mirror" and key not in wanted and (contents or key.startswith(prefix))
                    in_way = key[len(prefix):] in src0 and src0[key[len(prefix):]].kind == "dir" and have is not None and have.kind == "dir"
                    if have is None and not gone_ok and not any(key.startswith(x + "/") for x in replaced_dirs):
                        k.fail(4, f"{when}: z cieľa zmizlo {key!r}")
                    elif have is not None and not in_way and key not in wanted:
                        k.fail(4, f"{when}: zmenil sa súbor cieľa, ktorý nie je v zdroji: {key!r}")
            if r.ok:
                if unreadable:
                    k.fail(3, f"{when}: „ok“, hoci súbor bez práv sa nedal prečítať")
                missing = [x for x, i in wanted.items() if x not in unreadable and x not in changed and not i.same(state.get(x))
                           and not (i.kind == "link" and not c["links"])]
                if set(missing) & outside_links:
                    k.note("cez tento počítač sa odkazy vedúce mimo stromu vynechajú a úloha hlási „ok“")
                    missing = [x for x in missing if x not in outside_links]
                if missing:
                    have = state.get(missing[0])
                    k.fail(3, f"{when}: „ok“, ale v cieli chýba alebo je iné: {T.short(missing)} (prvé: {wanted[missing[0]].kind}, v cieli {have and (have.kind, have.size)})")
                if mode == "mirror":
                    extra = [x for x, i in state.items() if i.kind != "dir" and x not in wanted and (contents or x.startswith(prefix))]
                    if extra:
                        k.fail(3, f"{when}: „ok“ pri zrkadlení, ale v cieli ostalo navyše {T.short(extra)}")
            left = [x for x, i in state.items() if (T.is_temp(x, i) or "/.rsc-" in "/" + x) and x not in wanted and x not in dst0
                    and not x.startswith(T.VERSIONS + "/")]
            if left and not last_interrupted:
                k.fail(6, f"{when}: ostali dočasné súbory {T.short(left)}")
            elif left and when == "2. beh":
                if event == "killengine" or event == "killssh":
                    k.note("po prerušenom spojení alebo zabití jadra ostali v cieli dočasné súbory")
                else:
                    k.fail(6, f"{when}: ostali dočasné súbory {T.short(left)}")
            if dest.twins:
                k.note("v cieli na serveri je popri novom súbore aj starý s tým istým menom v inom zápise diakritiky")
            outside(when)
            return state

        second = None
        if family == "pair" or op == "tarpush-mirror":
            # Ten istý stroj pod dvomi menami, resp. zrkadlenie bez rsyncu: musí sa odmietnuť a nič nezmeniť.
            now, state = source.scan(), dest.scan()
            if first.ok:
                k.fail(3, f"{op}: úloha mala byť odmietnutá, ale hlási „ok“")
            for label, before, after in (("zdroj", src0, now), ("cieľ", dst0, state)):
                if set(before) != set(after) or any(not before[x].same(after[x]) for x in before):
                    k.fail(2 if label == "zdroj" else 4, f"{op}: odmietnutá úloha zmenila {label}")
            outside("1. beh")
        else:
            check("1. beh", first, interrupted)
            if (not first.ok or interrupted or event == "change") and not (mode == "move" and "Zdroj ž" not in source_top(source)):
                second = start("1100", 0)
                if T.STOP.is_set():
                    return None
                state = check("2. beh", second, interrupted)
                # Čo v cieli stojí v ceste (neprázdny priečinok na mieste súboru; bez rsyncu aj súbor na mieste priečinka).
                blocked = [x for x, i in wanted.items() if (x in dst0 and dst0[x].kind == "dir" and mode != "mirror")
                           or (family in ("tarpush", "tarpull") and any(x.rsplit("/", n)[0] in dst0 and dst0[x.rsplit("/", n)[0]].kind != "dir"
                                                                       for n in range(1, x.count("/") + 1)))]
                if family in ("tarpush", "tarpull"):   # aj súbor na mieste prázdneho priečinka zo zdroja
                    blocked += [key for key, i in src0.items() if i.kind == "dir" and prefix + key in dst0 and dst0[prefix + key].kind != "dir"]
                if not second.ok:
                    if not unreadable and not blocked:
                        k.fail(6, f"2. beh nedokončil úlohu (kód {second.code}): {second.tail()}")
        k.info = "%s%s, kód %s%s, %.1f s" % (event, "" if fired or event == "none" else " (nestihla sa)", first.code,
                                             "" if second is None else f"/{second.code}", first.seconds + (second.seconds if second else 0))
        if k.failures:
            k.info += "\n      jadro 1: " + first.tail() + ("" if second is None else "\n      jadro 2: " + second.tail())
            k.info += "\n      verify=%s contents=%s naplnenie=%s bezpráv=%s bw=%s" % (c["verify"], contents, c["fill"], bool(unreadable), bw)
        return k
    finally:
        T.remove_tree(local)
        try:
            remote_remove(remote)
        except ServerError as error:
            print("      priečinok prípadu na serveri ostal:", error)


def source_top(source):
    if not source.remote:
        return os.listdir(os.path.dirname(source.path)) if os.path.isdir(os.path.dirname(source.path)) else []
    _, out = ssh("ls -1 -- " + shlex.quote(inside(os.path.dirname(source.path))) + " 2>/dev/null || true")
    return out.decode("utf-8", "replace").splitlines()


def copy_unreadable(source, target):
    """Kópia miestneho stromu vrátane súboru bez práv (copytree ho neprečíta)."""
    locked = [os.path.join(d, f) for d, _, fs in os.walk(source) for f in fs
              if not os.path.islink(os.path.join(d, f)) and not os.access(os.path.join(d, f), os.R_OK)]
    for path in locked:
        os.chmod(path, 0o600)
    shutil.copytree(source, target, symlinks=True)
    for path in locked:
        os.chmod(path, 0)
        os.chmod(target + path[len(source):], 0)


if __name__ == "__main__":
    ap = C.parser()
    ap.add_argument("--host", default=None)
    ap.add_argument("--remote-base", default=None)
    ARGS = ap.parse_args()
    T.ENGINE_LIMIT = 180
    C.suite(ARGS, parameters, run_case, setup=lambda: setup(ARGS), teardown=teardown)
