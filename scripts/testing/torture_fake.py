#!/usr/bin/env python3
"""Týranie jadra bez obrazov diskov a bez skutočného servera: viac zdrojov naraz, vlastné parametre, prenos cez tento
počítač, odkazy mimo stromu, FIFO, nečitateľné priečinky a konflikty typov – s GNU rsyncom aj openrsync ako prijímačom.

    python3 -I scripts/testing/torture_fake.py [--seed N] [--seconds 120] [--only FILTER] [--cases 0,1,…] [jadro]

„Server“ je obyčajný priečinok za falošným ssh (ako v old_server_test.py). Cesty: local, localold (openrsync na tomto
počítači), push, pushold, pull, pullold (server openrsync, prijíma miestny openrsync), relay a relayold (--via-mac).
Na Linuxe sú len cesty s GNU rsyncom.

Všetko sa overuje nezávisle v Pythone, nikdy podľa slov jadra:
  1. presun nezmaže zo zdroja nič, čo nie je rovnaké v cieli
  2. kopírovanie a zrkadlenie zdroj nemenia
  3. „ok“ len keď v cieli nechýba nič, čo tam má byť
  4. --skip-existing / „len novšie“ nezmenia existujúcu položku cieľa (len novšie smie nahradiť starší súbor novším);
     pod pravým menom nie je cudzí obsah
  5. mimo zdroja a cieľa sa nič nezmení (strážny priečinok za odkazmi)
  7. jadro skončí v časovom limite
  8. s verziami (--backup-dir, -b) ostane každá nahradená či zmazaná položka
  9. zrkadlenie nezmaže položku cieľa, ktorá v zdroji je
 10. s openrsync na ktorejkoľvek strane sa smie len obyčajne kopírovať; iné sa odmietne a v cieli sa nič nezmení

Prípad je daný semienkom a poradovým číslom (f007 …)."""
import hashlib, json, os, random, shutil, stat, subprocess, sys, unicodedata

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import torture_common as C
import torture_test as T

LIMIT = 40
VERSIONS = "_verzie"
MODERN = os.environ.get("RSC_BUNDLED_RSYNC") or ("/usr/bin/rsync" if not T.MAC else os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "../../build/mac-rsync/rsync"))
OPENRSYNC = T.MAC and "openrsync" in subprocess.run(["/usr/bin/rsync", "--version"], capture_output=True, text=True).stdout
ROUTES = ["local", "push", "relay", "pull"] + (["localold", "pushold", "relayold", "pullold"] if OPENRSYNC else [])
MODES = ["copy", "move", "mirror"]
POLICIES = ["none", "skip", "newer", "versions"]
EXTRAS = [("", ""), ("u", "-u"), ("update", "--update"), ("ignex", "--ignore-existing"), ("aI", "-aI"), ("b", "-b"),
          ("f", "-f '- build'"), ("filter", "--filter='- build'"), ("excl", "--exclude build")]
NAMES = ["jeden", "dva slová", "úvodzovky \"a\" 'b'", "nový\nriadok", unicodedata.normalize("NFC", "é-nfc"),
         unicodedata.normalize("NFD", "ťava-nfd"), "-pomlčka", "hviezda*[1]?", " okraje ", "x.txt", "$(echo x)", "percento%20"]
LOCAL_ROOTS = ["Zdroj ž", "druhý 'zdroj'", "tretí  \"z\""]
REMOTE_ROOTS = ["prvy", "druhy", "treti"]   # cesty na serveri: openrsync iné než bezpečné právom odmieta
T0 = 1_600_000_000
SHARED = {}
UNREADABLE = set()   # súbory, ktoré scan našiel bez práva na čítanie


def setup():
    """Falošné ssh, kľúče hostiteľov a „inštalácie“ rsyncu na serveri; raz za beh."""
    if not os.path.exists(MODERN):
        sys.exit("chýba GNU rsync pre falošný server (RSC_BUNDLED_RSYNC): " + MODERN)
    os.environ["RSC_BUNDLED_RSYNC"] = os.path.abspath(MODERN)
    modern = T.WORK + "/newbin"
    os.makedirs(modern)
    os.symlink(os.path.abspath(MODERN), modern + "/rsync")
    known = T.WORK + "/known_hosts"
    subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", T.WORK + "/key"], check=True, timeout=60)
    with open(T.WORK + "/key.pub") as f, open(known, "w") as out:
        kind, body = f.read().split()[:2]
        out.write("".join(f"{h}.test {kind} {body}\n" for h in ("srv", "srva", "srvb")))
    SHARED["known"] = known
    for name, path in (("new", modern + ":/usr/bin:/bin"), ("old", "/usr/bin:/bin")):
        hop = T.WORK + "/hop-" + name
        os.makedirs(hop)
        script = f"""#!/bin/sh
g=0
while [ $# -gt 0 ]; do case "$1" in -G) g=1; shift;; -o|-p|-i|-l) shift 2;; --) shift; break;; -*) shift;; *) break;; esac; done
host="$1"; shift
[ "$1" = "--" ] && shift
if [ $g = 1 ]; then printf 'hostname %s.test\\nuser u\\nport 22\\n' "$host"; exit 0; fi
cd '{T.WORK}' && PATH='{hop}:{path}' exec /bin/sh -c "$*"
"""
        for target in (hop + "/ssh", T.WORK + "/ssh-" + name):
            with open(target, "w") as f:
                f.write(script)
            os.chmod(target, 0o755)
        SHARED[name] = T.WORK + "/ssh-" + name


def parameters(index):
    order = random.Random(f"{T.SEED}/fake")
    routes, modes = ROUTES[:], MODES[:]
    order.shuffle(routes)
    order.shuffle(modes)
    rng = random.Random(f"{T.SEED}/f/{index}")
    route = routes[index % len(routes)]
    mode = modes[(index + index // len(routes)) % len(modes)]
    policy = rng.choice(["none", "skip", "skip", "newer", "newer", "versions", "none"])
    tag, extra = rng.choice(EXTRAS) if rng.random() < 0.55 else EXTRAS[0]
    if policy == "versions" and tag == "b":
        tag, extra = EXTRAS[0]
    c = {"index": index, "route": route, "mode": mode, "policy": policy, "tag": tag, "extra": extra, "rng": rng,
         "sources": rng.choice([1, 2, 2, 2, 3]), "locked": rng.random() < 0.15, "special": rng.random() < 0.55,
         "fill": rng.choice([0.25, 0.5, 0.8]), "verify": rng.random() < 0.55}
    c["contents"] = c["sources"] == 1 and rng.random() < 0.3
    c["name"] = "f%03d-%s-%s-%s%s-%d" % (index, route, mode, policy, "-" + tag if tag else "", c["sources"])
    return c


# ---------- stromy ----------

def put(path, data, mtime=T0):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    os.utime(path, (mtime, mtime))


def scan(root):
    """{relatívna cesta v NFC: (druh, obsah, mtime, skutočná cesta)}; odkazy sa nenasledujú, FIFO sa neotvára."""
    out = {}

    def walk(folder, rel):
        try:
            names = sorted(os.listdir(folder))
        except (FileNotFoundError, NotADirectoryError):
            return
        except PermissionError:
            # rsync -a preniesol do cieľa aj práva 000: na výpis sa priečinok na chvíľu otvorí.
            mode = stat.S_IMODE(os.lstat(folder).st_mode)
            os.chmod(folder, 0o700)
            try:
                walk(folder, rel)
            finally:
                os.chmod(folder, mode)
            return
        for name in names:
            if name == ".DS_Store" or name.startswith("._"):
                continue
            path, r = folder + "/" + name, (rel + "/" + name if rel else name)
            st = os.lstat(path)
            key = T.norm(r)
            if stat.S_ISLNK(st.st_mode):
                out[key] = ("link", T.norm(os.readlink(path)), st.st_mtime, path)
            elif stat.S_ISDIR(st.st_mode):
                out[key] = ("dir", "", st.st_mtime, path)
                walk(path, r)
            elif stat.S_ISREG(st.st_mode):
                mode = stat.S_IMODE(st.st_mode)
                locked = not mode & stat.S_IRUSR
                if locked:   # rsync vie dať súboru práva nečitateľného priečinka zdroja: na čítanie sa na chvíľu otvorí
                    UNREADABLE.add(path)
                    os.chmod(path, mode | stat.S_IRUSR)
                try:
                    with open(path, "rb") as f:
                        out[key] = ("file", hashlib.sha256(f.read()).hexdigest(), st.st_mtime, path)
                finally:
                    if locked:
                        os.chmod(path, mode)
            else:
                out[key] = ("fifo", "", st.st_mtime, path)
    walk(root, "")
    return out


def same(a, b):
    return a is not None and b is not None and a[:2] == b[:2]


def make_source(rng, c, path, guard, label):
    """Jeden zdrojový priečinok. Každý obsahuje rovnaké „kostrové“ mená, aby sa cieľ medzi zdrojmi dal pomiešať."""
    os.makedirs(path)
    folders = ["", "sub", "sub/hlbšie", "iný priečinok"]
    for folder in folders[1:]:
        os.makedirs(path + "/" + folder, exist_ok=True)
    put(path + "/sub/stály", f"stály {label}".encode())
    put(path + "/sub/hlbšie/spodný", f"spodný {label}".encode())
    for name in rng.sample(NAMES, rng.randint(4, 8)):
        put(path + "/" + rng.choice(folders) + "/" + name, f"{label} {name} {rng.randrange(10**9)}".encode(), T0 + rng.randrange(1000))
    put(path + "/build/výstup", f"build {label}".encode())
    if rng.random() < 0.4:
        put(path + "/sub/build", f"build súbor {label}".encode())
    if c["special"]:
        for name, target in (("odkaz dnu", "sub/stály"), ("odkaz von", guard + "/strážny"), ("odkaz von priečinok", guard),
                             ("odkaz hore", "../../stráž/strážny"), ("odkaz zlý", "nikde")):
            if rng.random() < 0.45:
                os.symlink(target, path + "/" + rng.choice(["", "sub/"]) + name)
        if rng.random() < 0.4:
            os.mkfifo(path + "/" + rng.choice(["", "sub/"]) + "rúra")
    if c["locked"]:
        put(path + "/sub/zamknutý/tajné", f"tajné {label}".encode())


def place(rng, kind, path, item, guard, forced=False):
    """Položka v cieli na mieste položky zdroja. Vráti True, keď tým priečinok cieľa nahradil niečo iné."""
    old, new = T0 - 100_000, T0 + 100_000
    other = lambda: b"v cieli " + str(rng.randrange(10**12)).encode() + b"." * rng.randrange(40, 80)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    roll = rng.random()
    if kind == "dir":
        if forced or roll < 0.12:
            if rng.random() < 0.5:
                put(path, other(), rng.choice([old, new]))
            else:
                os.symlink(rng.choice([guard, "nikam"]), path)
            return True
        os.makedirs(path, exist_ok=True)
        return False
    if forced or roll < 0.25:
        choice = rng.choice(["dir", "full", "link", "fifo" if kind != "fifo" else "file"])
        if choice == "dir":
            os.mkdir(path)
        elif choice == "full":
            put(path + "/vnútri", other(), old)
        elif choice == "link":
            os.symlink(guard + "/strážny", path)
        elif choice == "fifo":
            os.mkfifo(path)
        else:
            put(path, other(), new)
    elif roll < 0.40 and kind == "file":
        with open(item[3], "rb") as f:
            put(path, f.read(), item[2])
    else:
        put(path, other(), rng.choice([old, new]))
    return False


def make_destination(rng, c, dest, roots, guard):
    """`roots`: [(prefix v cieli, zdrojový strom)]. Posledný zdroj dostane aspoň jeden konflikt typu."""
    os.makedirs(dest, exist_ok=True)
    for number, (prefix, tree) in enumerate(roots):
        forced = None
        if number == len(roots) - 1 and len(tree) > 1 and rng.random() < 0.75:
            forced = rng.choice(sorted(k for k in tree if k))
        blocked = []
        for rel in sorted(tree):
            item = tree[rel]
            key = (prefix + "/" + rel).strip("/")
            if not key or any(key.startswith(b + "/") for b in blocked):
                continue
            here = forced == rel or bool(forced and forced.startswith(rel + "/"))
            if not here and rng.random() > c["fill"]:
                continue
            # Cesta v zápise zdroja; na Macu niekedy v druhom zápise diakritiky (ten istý súbor).
            name = key
            if T.MAC and rng.random() < 0.15:
                name = unicodedata.normalize("NFD" if unicodedata.is_normalized("NFC", key) else "NFC", key)
            path = dest + "/" + name
            if os.path.lexists(path):
                continue
            try:
                if place(rng, item[0], path, item, guard, forced=forced == rel):
                    blocked.append(key)
            except OSError:
                pass
        base = dest + ("/" + prefix if prefix else "")
        if os.path.isdir(base) and not os.path.islink(base):
            if rng.random() < 0.6:
                put(base + "/navyše", b"len v cieli", T0 - 5)
            if rng.random() < 0.25 and c["special"]:
                os.symlink(guard, base + "/odkaz navyše")
            if rng.random() < 0.2 and c["special"]:
                os.mkfifo(base + "/rúra navyše")


# ---------- jeden prípad ----------

def command(c, dest, sources):
    route = c["route"]
    args = [T.ENGINE] + (["-forceSystemRsync", "YES"] if route in ("localold", "pullold") else [])
    if route.startswith("push"):
        dest = "srv:" + dest
    elif route.startswith("pull"):
        sources = ["srv:" + s for s in sources]
    elif route.startswith("relay"):
        dest, sources = "srvb:" + dest, ["srva:" + s for s in sources]
    args += ["--headless", c["mode"], dest, *sources, "--json"]
    if route.startswith("relay"):
        args.append("--via-mac")
    if c["contents"]:
        args.append("--contents")
    if not c["verify"]:
        args.append("--no-verify")
    if c["policy"] == "skip":
        args.append("--skip-existing")
    if c["policy"] == "newer":
        args.append("--update-only")
    if c["policy"] == "versions":
        args += ["--backup-dir", VERSIONS + "/x"]
    if c["extra"]:
        args += ["--extra-args", c["extra"]]
    return args


def run_engine(c, box, args):
    env = dict(os.environ, HOME=box + "/domov", CFFIXED_USER_HOME=box + "/domov", TMPDIR=box + "/tmp",
               RSC_SSH_TOOL=SHARED["old" if c["route"].endswith("old") else "new"], RSC_KNOWN_HOSTS=SHARED["known"],
               RSC_RELAY_ROOT=box + "/relay")
    code, out, err = T.bounded(args, LIMIT, env=env)
    text = (out + err).decode("utf-8", "replace")
    said = []
    for line in text.splitlines():
        if line.startswith("{"):
            try:
                d = json.loads(line)
            except ValueError:
                continue
            if d.get("done"):
                said.append("; ".join([d.get("text", "")] + d.get("errorLines", [])[-3:])[:500])
                try:
                    with open(d["log"], errors="replace") as f:
                        text += f.read()
                except (OSError, KeyError):
                    pass
    for pid, _, cmd in T.processes():
        if box + "/" in cmd and pid != os.getpid():
            T.kill(pid)
    return code, text, (said[-1] if said else text[-500:])


def short(keys):
    keys = sorted(keys)
    return ", ".join(repr(k) for k in keys[:4]) + (f" (+{len(keys) - 4})" if len(keys) > 4 else "")


def parents(key):
    parts = key.split("/")
    return ["/".join(parts[:i]) for i in range(1, len(parts))]


def run_case(c):
    rng = c["rng"]
    k = T.Checker(c)
    box = f"{T.WORK}/f{c['index']:03d}"
    route = c["route"]
    remote_source = route.startswith(("pull", "relay"))
    names = (REMOTE_ROOTS if remote_source else LOCAL_ROOTS)[:c["sources"]]
    guard, dest = box + "/stráž", box + "/cil"
    try:
        for d in (guard, box + "/domov", box + "/tmp", box + "/relay", box + "/z"):
            os.makedirs(d)
        put(guard + "/strážny", b"nedotknutelne")
        sources, trees, kinds = [], [], []
        for i, name in enumerate(names):
            # Zdrojom môže byť aj samotný súbor medzi priečinkami.
            single = c["sources"] > 1 and i > 0 and rng.random() < 0.15
            path = f"{box}/z/{i}/{name}"
            if single:
                put(path, f"samotný {i}".encode())
                trees.append({})
            else:
                make_source(rng, c, path, guard, str(i))
                trees.append(scan(path))
            sources.append(path)
            kinds.append("file" if single else "dir")
        roots, src_all = [], {}   # src_all: kľúč v cieli -> (položka zdroja, číslo zdroja, cesta v zdroji)
        for i, name in enumerate(names):
            prefix = "" if c["contents"] else T.norm(name)
            if kinds[i] == "file":
                item = ("file", hashlib.sha256(f"samotný {i}".encode()).hexdigest(), T0, sources[i])
                roots.append((prefix, {"": item}))
                src_all[prefix] = (item, i, "")
                continue
            roots.append((prefix, {**({"": ("dir", "", T0, sources[i])} if prefix else {}), **trees[i]}))
            if prefix:
                src_all[prefix] = (("dir", "", T0, sources[i]), i, "")
            for rel, item in trees[i].items():
                src_all[(prefix + "/" + rel).strip("/")] = (item, i, rel)
        make_destination(rng, c, dest, roots, guard)
        for i, name in enumerate(names):   # samotný súbor zdroja dostane konflikt osobitne
            key = "" if c["contents"] else T.norm(name)
            if kinds[i] == "file" and not os.path.lexists(dest + "/" + name) and rng.random() < 0.6:
                place(rng, "file", dest + "/" + name, src_all[key][0], guard)
        dst0, guard0 = scan(dest), scan(guard)
        # Zápisy mien v zdroji; keď má cieľ to isté meno v inom zápise diakritiky, hlásenie to povie.
        raw = {part for d, ds, fs in os.walk(box + "/z") for part in ds + fs}
        folded = {T.norm(x) for x in raw}
        flipped = {key for key, v in dst0.items()
                   if any(p not in raw and T.norm(p) in folded for p in v[3][len(dest) + 1:].split("/"))}
        locked = [p + "/sub/zamknutý" for p, kind in zip(sources, kinds) if c["locked"] and kind == "dir"]
        for path in locked:
            os.chmod(path, 0)
        args = command(c, dest, sources)
        try:
            code, output, said = run_engine(c, box, args)
        finally:
            for path in locked:
                if os.path.isdir(path):
                    os.chmod(path, 0o755)
        ok = code == 0
        if code is None:
            k.fail(7, f"jadro neskončilo do {LIMIT} s")
        UNREADABLE.clear()
        dst1 = scan(dest)
        if any(v[0] == "file" and v[3] in UNREADABLE for x, v in dst1.items() if x in dst0):
            k.note("rsync dá existujúcemu súboru cieľa práva 000, keď je v zdroji na jeho mieste nečitateľný priečinok")
        extra, policy, mode = c["extra"], c["policy"], c["mode"]
        refused = route.endswith("old") and (mode != "copy" or policy != "none" or extra in ("-u", "--update", "--ignore-existing", "-b"))
        if refused:
            if ok or "openrsync" not in said:
                k.fail(10, "s openrsync sa prenos mal odmietnuť s hláškou")
            changed = [x for x in set(dst0) | set(dst1) if not same(dst0.get(x), dst1.get(x))]
            if changed:
                k.fail(10, f"odmietnutý prenos zmenil cieľ: {short(changed)}")
        skip = policy == "skip" or extra == "--ignore-existing"
        newer = policy == "newer" or extra in ("-u", "--update")
        filtered = c["tag"] in ("f", "filter", "excl")
        keeps = policy == "versions" or extra == "-b"
        files = {key: v for key, v in src_all.items() if v[0][0] != "dir"}

        # 1, 2: zdroj
        for i, path in enumerate(sources):
            if kinds[i] == "file":
                now = {"": ("file", hashlib.sha256(open(path, "rb").read()).hexdigest())} if os.path.isfile(path) else {}
            else:
                now = scan(path) if os.path.isdir(path) else {}
            for key, (item, number, rel) in files.items():
                if number != i:
                    continue
                if rel not in now:
                    if mode != "move":
                        k.fail(2, f"zo zdroja zmizlo {key!r}")
                    elif not same(item, dst1.get(key)):
                        have = dst1.get(key)
                        k.fail(1, f"presun zmazal zo zdroja {key!r} ({item[0]}), v cieli {have[0] if have else 'nič'} s iným obsahom")
                elif not same(item, now[rel]):
                    k.fail(2, f"v zdroji sa zmenil obsah {key!r}")

        # 4, 8, 9: čo v cieli bolo
        versions = {}
        for key, item in dst1.items():
            if key.startswith(VERSIONS + "/") and item[0] != "dir":
                parts = key.split("/", 2)
                if len(parts) == 3:
                    versions.setdefault(parts[2], []).append(item)
                    versions.setdefault(parts[2].replace(" (pôvodný)", ""), []).append(item)
        for key, old in dst0.items():
            have = dst1.get(key)
            source = src_all.get(key)
            written = " (v cieli v inom zápise diakritiky)" if key in flipped else ""
            # Po chybe smie chýbať položka, ktorú mal nahradiť zdroj iného druhu (najprv sa uvoľní miesto).
            if mode == "mirror" and source and have is None and (ok or source[0][0] == old[0]) and not any(dst1.get(p, ("dir",))[0] != "dir" for p in parents(key)):
                k.fail(9, f"zrkadlenie zmazalo z cieľa {key!r} ({old[0]}), ktoré v zdroji je ({source[0][0]}){written}")
            if old[0] == "dir" or same(old, have):
                continue
            replaced_by_source = source is not None and have is not None and same(source[0], have)
            # Zrkadlenie smie zmazať, čo v zdroji nie je.
            mirrored_away = mode == "mirror" and source is None
            if (skip or newer) and not mirrored_away:
                is_newer_file = (newer and not skip and old[0] == "file" and source is not None and source[0][0] == "file"
                                 and source[0][2] > old[2] and replaced_by_source)
                in_way = [p for p in [key] + parents(key) if p in src_all and dst0.get(p, ("dir",))[0] != "dir"
                          and src_all[p][0][0] != dst0[p][0]]
                if not is_newer_file:
                    text = f"„{'preskočiť' if skip else 'len novšie'}“ zmenilo existujúce {key!r} ({old[0]} → {have[0] if have else 'nič'}){written}"
                    # GNU rsync -u porovnáva čas len pri bežných súboroch (tak to hovorí aj jeho manuál).
                    not_files = source is not None and not (old[0] == "file" and source[0][0] == "file")
                    if newer and not skip and (in_way or (not_files and replaced_by_source)):
                        k.note("GNU rsync pri „len novšie“ nahradí odkaz, FIFO alebo položku iného druhu")
                    else:
                        k.fail(4, text)
            if keeps:
                kept = any(same(old, v) for v in versions.get(key, [])) or (extra == "-b" and same(old, dst1.get(key + "~")))
                if not kept:
                    k.fail(8, f"s verziami sa stratilo {key!r} ({old[0]}, teraz {have[0] if have else 'nič'})")
            elif not (skip or newer) and not replaced_by_source:
                gone_ok = mode == "mirror" and source is None
                under_non_dir = any(p in src_all and src_all[p][0][0] != "dir" for p in parents(key))
                becomes_dir = source is not None and source[0][0] == "dir" and have is not None and have[0] == "dir"
                lost_link = old[0] == "link" and have is None and source is not None and not ok
                if not (gone_ok or under_non_dir or becomes_dir or lost_link):
                    k.fail(4, f"z cieľa zmizlo alebo sa zmenilo {key!r} ({old[0]} → {have[0] if have else 'nič'})")
        # nové veci pod menom zo zdroja musia mať jeho obsah
        for key, (item, _, _) in files.items():
            have = dst1.get(key)
            if have and have[0] != "dir" and not same(have, item) and not same(have, dst0.get(key)):
                k.fail(4, f"pod menom zo zdroja je cudzí obsah: {key!r} ({have[0]})")
        now = scan(guard)
        if set(now) != set(guard0) or any(not same(guard0[x], now[x]) for x in guard0):
            k.fail(5, f"zmenil sa strážny priečinok: {short(set(now) ^ set(guard0))}")

        # 3: „ok“ a chýbajúci obsah
        if ok:
            missing = []
            for key, (item, i, rel) in files.items():
                if same(item, dst1.get(key)):
                    continue
                if filtered and "build" in rel.split("/"):
                    continue
                if skip and (key in dst0 or any(dst0.get(p, ("dir",))[0] != "dir" for p in parents(key))):
                    continue
                if newer and dst0.get(key, ("",))[0] == "file" and dst0[key][2] >= item[2]:
                    continue
                # GNU rsync 3.2 pri „len novšie“ nechá aj novšiu položku iného druhu (3.5 ju nahradí)
                old = dst0.get(key)
                if newer and old and old[0] != item[0] and old[2] >= item[2] and same(old, dst1.get(key)):
                    k.note("GNU rsync pri „len novšie“ nechá novšiu položku iného druhu, súbor zo zdroja sa neprenesie")
                    continue
                # cez tento počítač sa odkazy mimo stromu neprenášajú – ale musí to povedať
                # s --contents vypíše mená bez priečinka zdroja, každé na vlastnom riadku
                if route.startswith("relay") and item[0] == "link" and (
                        rel in output.splitlines() if c["contents"] else (names[i] + "/" + rel) in output):
                    continue
                missing.append(key)
            if missing:
                have = dst1.get(missing[0])
                k.fail(3, f"„ok“, ale v cieli chýba alebo je iné: {short(missing)} (prvé: {files[missing[0]][0][0]}, v cieli {have[0] if have else 'nič'})")
        k.info = "kód %s, zdrojov %d%s%s" % (code, c["sources"], ", obsah" if c["contents"] else "", ", zamknutý" if c["locked"] else "")
        if k.failures:
            k.failures = k.failures[:8]
            k.info += "\n      jadro: " + said.replace("\n", " | ")
            k.info += "\n      voľby: " + repr(args[1:]).replace(box, "…")
        return k
    finally:
        T.remove_tree(box)


if __name__ == "__main__":
    C.suite(C.parser().parse_args(), parameters, run_case, setup=setup)
