#!/usr/bin/env python3
"""Týranie udalosťami na internom disku (bez obrazov diskov): pozastavenie, zmeny limitu, zrušenie v každej fáze, zdroj
sa mení, dve úlohy do jedného cieľa, opakované verzie s upratovaním, snímky s --link-dest, nečitateľné položky,
stovky neotvoriteľných alebo miznúcich súborov pri presune.

    python3 scripts/testing/torture_events.py [--seed N] [--seconds 50] [--only FILTER] [jadro]

Obsahy sa overujú v Pythone súčtami SHA-256. Invarianty (čísla v hláseniach) sú ako v torture_test.py:
1 nič sa nestratí (presun maže len to, čo prišlo celé), 2 zdroj sa pri kopírovaní nemení, 3 žiadne falošné „ok“,
4 cieľ nie je pomiešaný a staré obsahy ostanú, 6 ďalší beh dokončí a nenechá zvyšky, 7 nič neostane bežať,
8 pozastavenie naozaj zastaví."""
import os, random, re, signal, subprocess, sys, threading, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import torture_common as C
import torture_test as T

KINDS = ["pause", "limits", "cancelphase", "change", "twojobs", "retention", "snapshots", "unreadable", "vanish", "unopenable"]
OPS = ["copy", "move", "mirror", "versions"]


def parameters(index):
    order = random.Random(f"{T.SEED}/druhy")
    kinds = KINDS[:]
    order.shuffle(kinds)
    rng = random.Random(f"{T.SEED}/e/{index}")
    kind = kinds[index % len(kinds)]
    op = OPS[(index // len(kinds) + kinds.index(kind)) % len(OPS)]
    if kind in ("vanish", "unopenable"):
        op = "move"
    elif kind == "retention":
        op = "versions"
    elif kind in ("snapshots", "twojobs"):
        op = "copy"
    elif kind == "change" and op == "mirror":
        op = "move"
    c = {"index": index, "kind": kind, "op": op, "rsync": rng.choice(T.RSYNCS), "verify": rng.random() < 0.55,
         "nolang": rng.random() < 0.5, "rng": rng}
    c["name"] = "e%03d-%s-%s-%s" % (index, kind, op, c["rsync"])
    return c


def arguments(c, op, dest, sources, stamp=None, bw=0, contents=True, extra=()):
    args = [T.ENGINE] + (["-forceBundledRsync", "YES"] if c["rsync"] == "bundled" else [])
    args += ["--headless", op if op in ("mirror", "move") else "copy", dest] + list(sources) + ["--json", "--control"]
    if contents:
        args.append("--contents")
    if not c["verify"]:
        args.append("--no-verify")
    if op == "versions":
        args += ["--backup-dir", f"{T.VERSIONS}/{stamp}"]
    if bw:
        args += ["--bw", str(bw)]
    return args + list(extra)


def tree(rng, root, count, sizes=(0, 200_000), big=2, label=""):
    """Strom s nepríjemnými menami; každé meno je jedinečné (číslo na začiatku prípony)."""
    folders = [""]
    os.makedirs(root, exist_ok=True)
    for i in range(rng.randint(2, 6)):
        rel = os.path.join(rng.choice(folders), f"{label}{rng.choice(T.NAMES)[:40]} d{i}")
        os.makedirs(root + "/" + rel, exist_ok=True)
        folders.append(rel)
    names = []
    for i in range(count + big):
        name = f"{label}{rng.choice(T.NAMES)[:60]} {i}.bin" if i < count else f"{label}veľký {i - count}.bin"
        rel = os.path.join(rng.choice(folders) if i < count else "", name)
        size = rng.randint(*sizes) if i < count else rng.randint(1_500_000, 3_000_000)
        T.write(root + "/" + rel, rng.randbytes(size), 1_600_000_000 + i)
        names.append(rel)
    return names


def files(state):
    """Len súbory a odkazy, bez verzií."""
    return {k: i for k, i in state.items() if i.kind != "dir" and not k.startswith(T.VERSIONS + "/")}


def hashes(state):
    return {i.value for i in state.values() if i.kind == "file"}


def versions_of(state):
    found = {}
    for key, item in state.items():
        parts = key.split("/", 2)
        if len(parts) == 3 and parts[0] == T.VERSIONS and item.kind == "file":
            found.setdefault(parts[2], set()).add(item.value)
            plain = re.sub(r" \(p(?:ô|o\u0302)vodn(?:ý|y\u0301)(?: \d+)?\)(?=(?:\.[^./]*)?$)", "", parts[2])
            found.setdefault(plain, set()).add(item.value)
    return found


def still_running(c, k, run_marker):
    end = time.time() + 5
    left = T.processes(run_marker)
    while left and time.time() < end:
        time.sleep(0.2)
        left = T.processes(run_marker)
    if left:
        k.fail(7, "ostal bežať rsync: " + left[0][2][:200])
        for pid, _, _ in left:
            T.kill(pid)


def run(c, k, args, trigger=None):
    r = T.Run(c, args, trigger)
    if r.timeout:
        k.fail(7, f"jadro neskončilo do {T.ENGINE_LIMIT} s: {r.tail()}")
    return r


def in_background(function):
    """Spúšťač pre T.Run: postupnosť akcií beží vo vlákne, kým jadro žije."""
    def act(r):
        r.helper = threading.Thread(target=function, args=(r,), daemon=True)
        r.helper.start()
    return act


def join(r):
    helper = getattr(r, "helper", None)
    if helper:
        helper.join(30)


def wait(r, seconds):
    end = time.time() + seconds
    while time.time() < end and r.p.poll() is None and not T.STOP.is_set():
        time.sleep(0.02)
    return r.p.poll() is None


# ---------- spoločná kontrola jedného zdroja a cieľa ----------

def check_basic(k, c, when, r, src, dst, src0, dst0, interrupted):
    """src0/dst0 = stavy pred prvým behom; src a dst sa čítajú teraz."""
    now, state = T.scan(src), T.scan(dst)
    wanted = files(src0)
    for key, item in wanted.items():
        if key not in now:
            if c["op"] != "move":
                k.fail(2, f"{when}: zo zdroja zmizlo {key!r}")
            elif not item.same(state.get(key)):
                k.fail(1, f"{when}: zdroj zmazaný, ale v cieli nie je rovnaký obsah: {key!r}")
        elif not item.same(now[key]):
            k.fail(2, f"{when}: v zdroji sa zmenil obsah {key!r}")
        have = state.get(key)
        old = dst0.get(key)
        if have and not item.same(have) and not (old and old.same(have)):
            partial = have.kind == "file" and have.size < item.size and interrupted
            if partial:
                k.note("--partial nechal po prerušení odseknutý súbor")
            else:
                k.fail(4, f"{when}: pod pravým menom je iný obsah: {key!r}")
    versions = versions_of(state)
    for key, old in files(dst0).items():
        have = state.get(key)
        if old.same(have):
            continue
        if c["op"] == "versions":
            if old.value not in versions.get(key, set()):
                k.fail(4, f"{when}: starý obsah {key!r} nie je ani v cieli, ani vo verziách")
        elif key not in wanted and not (c["op"] == "mirror"):
            k.fail(4, f"{when}: zmenil sa alebo zmizol súbor cieľa, ktorý nie je v zdroji: {key!r}")
        elif key in wanted and have is None:
            k.fail(4, f"{when}: z cieľa zmizlo {key!r}")
    if r.ok:
        missing = [x for x, i in wanted.items() if not i.same(state.get(x))]
        if missing:
            k.fail(3, f"{when}: „ok“, ale v cieli chýba alebo je iné: {T.short(missing)}")
        if c["op"] == "mirror":
            extra = [x for x in files(state) if x not in wanted]
            if extra:
                k.fail(3, f"{when}: „ok“ pri zrkadlení, ale v cieli ostalo navyše {T.short(extra)}")
        left = [x for x, i in files(state).items() if T.is_temp(x, i) and x not in wanted and x not in dst0]
        if left and not interrupted:
            k.fail(6, f"{when}: po „ok“ ostali dočasné súbory {T.short(left)}")


def source_and_destination(c, base, count=30):
    rng = c["rng"]
    src, dst = base + "/zdroj", base + "/cieľ"
    names = tree(rng, src, count, sizes=(0, 300_000), big=rng.randint(2, 4))
    os.makedirs(dst)
    # Cieľ: časť súborov chýba, časť je rovnaká, časť stará, a niečo navyše.
    for i, rel in enumerate(names):
        roll = rng.random()
        if roll < 0.55:
            os.makedirs(os.path.dirname(dst + "/" + rel), exist_ok=True)
            if roll < 0.15:
                with open(src + "/" + rel, "rb") as f:
                    T.write(dst + "/" + rel, f.read(), 1_600_000_000 + i)
            else:
                T.write(dst + "/" + rel, b"stary obsah %d " % i + rng.randbytes(rng.randint(1, 50_000)), 1_500_000_000 + i)
    for i in range(3):
        T.write(dst + f"/navyše {i}.dat", rng.randbytes(1000 + i), 1_520_000_000)
    return src, dst


# ---------- jednotlivé druhy ----------

def case_pause(c, k, base, marker):
    rng = c["rng"]
    src, dst = source_and_destination(c, base)
    src0, dst0 = T.scan(src), T.scan(dst)
    cancel = rng.random() < 0.3
    by_signal = rng.random() < 0.3
    seen = {"pauses": 0}

    def size():
        total = 0
        for d, _, fs in os.walk(dst):
            for f in fs:
                try:
                    total += os.lstat(os.path.join(d, f)).st_size
                except OSError:
                    pass
        return total

    def toggle(r):
        r.p.send_signal(signal.SIGUSR1) if by_signal else r.send("pause")

    def states(r):
        out = subprocess.run(["ps", "-axww", "-o", "ppid=,state=,command="], capture_output=True, timeout=60).stdout.decode("utf-8", "replace")
        return [p[1] for p in (l.split(None, 2) for l in out.splitlines()) if len(p) == 3 and p[0] == str(r.p.pid) and "rsync" in p[2].split()[0]]

    def sequence(r):
        for _ in range(rng.randint(1, 4)):
            if not wait(r, rng.uniform(0.05, 0.9)):
                return
            toggle(r)
            if not wait(r, 0.8):
                return
            before, state = size(), states(r)
            if not wait(r, 0.8):
                return
            after = size()
            paused = any('"state":"paused"' in l for l in r.lines)
            if paused and state:
                seen["pauses"] += 1
                if any(not s.startswith("T") for s in state):
                    k.fail(8, f"po pozastavení rsync nestojí (stav {state})")
                if after - before > 200_000:
                    k.fail(8, f"počas pozastavenia pribudlo v cieli {after - before} B")
            if cancel:
                r.send("cancel")
                if wait(r, 15):
                    k.fail(8, "zrušenie pozastaveného prenosu ho neukončilo do 15 s")
                return
            toggle(r)

    r = run(c, k, arguments(c, c["op"], dst, [src], "2026-12-01_1000", bw=rng.choice([2, 4, 6])), (rng.uniform(0.2, 1.0), 0, in_background(sequence)))
    join(r)
    still_running(c, k, marker)
    check_basic(k, c, "1. beh", r, src, dst, src0, dst0, cancel)
    info = f"pozastavení {seen['pauses']}{', zrušenie počas pauzy' if cancel else ''}{', signál' if by_signal else ''}, kód {r.code}"
    finish(c, k, r, src, dst, src0, dst0)
    return info


def finish(c, k, first, src, dst, src0, dst0):
    """Po neúspešnom behu musí ďalší úlohu dokončiť."""
    if first.ok or T.STOP.is_set() or (c["op"] == "move" and not os.path.isdir(src)):
        return
    second = run(c, k, arguments(c, c["op"], dst, [src], "2026-12-01_1100"))
    check_basic(k, c, "2. beh", second, src, dst, src0, dst0, True)
    if not second.ok:
        k.fail(6, f"2. beh nedokončil úlohu (kód {second.code}): {second.tail()}")


def case_limits(c, k, base, marker):
    rng = c["rng"]
    src, dst = source_and_destination(c, base)
    src0, dst0 = T.scan(src), T.scan(dst)
    sent = []

    def sequence(r):
        for _ in range(rng.randint(2, 7)):
            if not wait(r, rng.choice([0.01, 0.1, 0.5, 1.2])):
                return
            sent.append(rng.choice([0, 1, 3, 8, 20]))
            r.send("limit %d" % sent[-1])
        r.send("limit 0")

    r = run(c, k, arguments(c, c["op"], dst, [src], "2026-12-01_1000", bw=rng.choice([2, 4])), (rng.uniform(0.1, 1.0), 0, in_background(sequence)))
    join(r)
    still_running(c, k, marker)
    check_basic(k, c, "1. beh", r, src, dst, src0, dst0, False)
    if not r.ok:
        k.fail(3, f"zmena limitu zhodila prenos (kód {r.code}, limity {sent}): {r.tail()}")
    return f"limity {sent}, kód {r.code}"


def case_cancelphase(c, k, base, marker):
    rng = c["rng"]
    c["verify"] = True
    src, dst = source_and_destination(c, base, count=60)
    src0, dst0 = T.scan(src), T.scan(dst)
    # Poradie fáz dáva operácia; číslo prejde všetky (aj tie, čo sa nemusia stihnúť).
    phase = 1 + c["index"] // len(KINDS) % 4 if rng.random() < 0.5 else rng.randint(1, 4)
    delay = rng.choice([0, 0, 0.05, 0.3, 1.0])
    how = rng.choice(["cancel", "sigterm", "sigint"])

    def sequence(r):
        wait(r, delay)
        if how == "cancel":
            r.send("cancel")
        else:
            r.p.send_signal(signal.SIGTERM if how == "sigterm" else signal.SIGINT)

    r = run(c, k, arguments(c, c["op"], dst, [src], "2026-12-01_1000", bw=rng.choice([4, 8, 0])), (1e9, phase, in_background(sequence)))
    join(r)
    still_running(c, k, marker)
    where = r.phases[phase - 1] if r.fired and len(r.phases) >= phase else "nestihlo sa"
    check_basic(k, c, "1. beh", r, src, dst, src0, dst0, r.fired)
    info = f"{how} vo fáze {phase} ({where}), fázy {r.phases}, kód {r.code}"
    finish(c, k, r, src, dst, src0, dst0)
    return info


def case_change(c, k, base, marker):
    rng = c["rng"]
    src, dst = source_and_destination(c, base, count=40)
    src0, dst0 = T.scan(src), T.scan(dst)
    live = {key: item.value for key, item in files(src0).items()}   # cesta -> posledný obsah, ktorý v zdroji má byť
    touched, late, done = set(), [], []

    def mutate(r):
        n = 0
        while r.p.poll() is None and n < 40:
            n += 1
            what = rng.choice(["modify", "append", "add", "delete", "rename", "dir"])
            key = rng.choice(sorted(live)) if live else None
            path = key and src + "/" + key
            try:
                if what == "add":
                    new = f"nový {n}.bin"
                    if os.path.isdir(src):
                        T.write(src + "/" + new, rng.randbytes(rng.randint(1, 5000)))
                        live[new] = T.digest(src + "/" + new)
                        touched.add(new)
                elif key is None:
                    pass
                elif what in ("modify", "append"):
                    with open(path, "r+b") as f:
                        if what == "modify":
                            f.seek(rng.randrange(0, max(1, os.fstat(f.fileno()).st_size)))
                        else:
                            f.seek(0, 2)
                        f.write(rng.randbytes(3000))
                        f.flush()
                        gone = os.fstat(f.fileno()).st_nlink == 0
                    if not gone:
                        live[key] = T.digest(path)
                        touched.add(key)
                elif what == "delete":
                    os.remove(path)
                    del live[key]
                    touched.add(key)
                elif what == "rename":
                    new = f"premenovaný {n}.bin"
                    os.rename(path, src + "/" + new)
                    live[new] = live.pop(key)
                    touched.update((key, new))
                else:   # súbor sa zmení na priečinok
                    os.remove(path)
                    del live[key]
                    touched.add(key)
                    os.mkdir(path)
                    T.write(path + "/vnútri nové.txt", b"nove %d" % n)
                    live[key + "/vnútri nové.txt"] = T.digest(path + "/vnútri nové.txt")
                    touched.add(key + "/vnútri nové.txt")
                done.append(what)
            except FileNotFoundError:
                pass   # medzitým ho presun odniesol
            except OSError as error:
                late.append(repr(error))
            time.sleep(rng.uniform(0.01, 0.15))

    r = run(c, k, arguments(c, c["op"], dst, [src], "2026-12-01_1000", bw=rng.choice([2, 4, 8])), (rng.uniform(0.05, 0.6), 0, in_background(mutate)))
    join(r)
    still_running(c, k, marker)
    now, state = T.scan(src), T.scan(dst)
    everywhere = hashes(now) | hashes(state)
    if c["op"] == "move":
        lost = [x for x, value in live.items() if value not in everywhere]
        if lost:
            k.fail(1, f"zmenený zdroj: obsah nie je ani v zdroji, ani v cieli: {T.short(lost)}")
    else:
        for key, value in live.items():
            if key not in now or (now[key].kind == "file" and now[key].value != value):
                k.fail(2, f"jadro zmenilo zdroj: {key!r}")
    for key, item in files(src0).items():
        if key in touched:
            continue
        if r.ok and not item.same(state.get(key)):
            k.fail(3, f"„ok“, ale nemenený súbor {key!r} v cieli chýba alebo je iný")
        if c["op"] == "move" and key not in now and not item.same(state.get(key)):
            k.fail(1, f"zdroj zmazaný, ale v cieli nie je rovnaký obsah: {key!r}")
    if c["op"] == "versions":
        versions = versions_of(state)
        for key, old in files(dst0).items():
            if not old.same(state.get(key)) and old.value not in versions.get(key, set()):
                k.fail(4, f"starý obsah {key!r} nie je ani v cieli, ani vo verziách")
    return f"zmien v zdroji {len(done)}, kód {r.code}" + (f", chyby mutácie {late[:1]}" if late else "")


def case_twojobs(c, k, base, marker):
    rng = c["rng"]
    variant = rng.choice(["rovnaký zdroj", "dva zdroje so spoločnými menami", "dva presuny", "presun a kopírovanie", "dve zálohy s verziami"])
    a, b, dst = base + "/a", base + "/b", base + "/cieľ"
    tree(rng, a, 30, big=2, label="A " if "presun" in variant else "")
    if variant == "rovnaký zdroj":
        b = a
    elif "presun" in variant:
        tree(rng, b, 30, big=2, label="B ")
    else:   # rovnaké cesty, iný obsah
        os.makedirs(b)
        for d, ds, fs in os.walk(a):
            rel = os.path.relpath(d, a)
            for x in ds:
                os.makedirs(os.path.join(b, rel, x), exist_ok=True)
            for f in fs:
                if rng.random() < 0.7:
                    T.write(os.path.join(b, rel, f), rng.randbytes(rng.randint(1, 100_000)), 1_610_000_000)
    os.makedirs(dst)
    a0, b0 = T.scan(a), T.scan(b)
    if variant == "dve zálohy s verziami":
        for key in list(files(a0))[:10]:
            os.makedirs(os.path.dirname(dst + "/" + key), exist_ok=True)
            T.write(dst + "/" + key, b"povodny " + key.encode("utf-8", "replace"), 1_500_000_000)
    dst0 = T.scan(dst)
    opa = "move" if variant in ("dva presuny", "presun a kopírovanie") else "versions" if "verzi" in variant else "copy"
    opb = "move" if variant == "dva presuny" else "versions" if "verzi" in variant else "copy"
    results = {}

    def one(name, op, source, stamp, delay):
        time.sleep(delay)
        results[name] = run(c, k, arguments(c, op, dst, [source], stamp, bw=rng.choice([3, 6])))

    threads = [threading.Thread(target=one, args=("a", opa, a, "2026-12-01_1000", 0)),
               threading.Thread(target=one, args=("b", opb, b, "2026-12-01_1001", rng.choice([0, 0.1, 0.7])))]
    for t in threads:
        t.start()
    for t in threads:
        t.join(T.ENGINE_LIMIT + 30)
    if len(results) != 2:
        k.fail(7, "jedna z dvoch úloh neskončila")
        return variant
    still_running(c, k, marker)
    state, anow, bnow = T.scan(dst), T.scan(a), T.scan(b)
    for key, have in files(state).items():
        allowed = [s.get(key) for s in (a0, b0, dst0)]
        if not any(x and x.same(have) for x in allowed) and not T.is_temp(key, have):
            k.fail(4, f"dve úlohy ({variant}): pomiešaný alebo cudzí obsah {key!r}")
    everywhere = hashes(state) | hashes(anow) | hashes(bnow)
    for name, op, source, before, now in (("a", opa, a, a0, anow), ("b", opb, b, b0, bnow)):
        r = results[name]
        for key, item in files(before).items():
            if item.kind == "file" and item.value not in everywhere:
                k.fail(1, f"dve úlohy ({variant}): obsah {key!r} zo zdroja {name} nikde neostal")
            if op != "move" and not item.same(now.get(key)):
                k.fail(2, f"dve úlohy ({variant}): zmenil sa zdroj {name}: {key!r}")
            if r.ok:
                have = state.get(key)
                others = [s.get(key) for s in (a0, b0)]
                if not have or not any(x and x.same(have) for x in others):
                    k.fail(3, f"dve úlohy ({variant}): {name} hlási „ok“, ale {key!r} v cieli nie je")
    if opa == "versions":
        versions = versions_of(state)
        for key, old in files(dst0).items():
            if not old.same(state.get(key)) and old.value not in versions.get(key, set()):
                k.fail(4, f"dve zálohy: pôvodný obsah {key!r} nie je ani v cieli, ani vo verziách")
    if results["a"].ok and results["b"].ok:
        left = [x for x, i in files(state).items() if T.is_temp(x, i) and x not in a0 and x not in b0]
        if left:
            k.fail(6, f"dve úlohy: po „ok“ ostali dočasné súbory {T.short(left)}")
    return f"{variant}, kódy {results['a'].code}/{results['b'].code}"


def case_retention(c, k, base, marker):
    rng = c["rng"]
    src, dst = base + "/zdroj", base + "/cieľ"
    names = tree(rng, src, 8, sizes=(100, 400_000), big=1)
    os.makedirs(dst)
    keep = rng.choice([1, 2, 3])
    old = {}            # kľúč -> obsahy, ktoré boli aktuálne a nahradili sa (od najstaršieho)
    dirty = False       # po prerušení mohol odseknutý súbor obsadiť miesto medzi verziami
    rounds, interrupted = rng.randint(4, 8), 0
    for number in range(rounds):
        for rel in rng.sample(names, rng.randint(1, max(1, len(names) // 2))):
            T.write(src + "/" + rel, b"verzia %d " % number + rng.randbytes(rng.randint(1, 500_000)), 1_600_100_000 + 1000 * number)
        src0 = files(T.scan(src))
        before = files(T.scan(dst))
        stamp = f"2026-12-{number + 1:02d}_1000"
        trigger = None
        how = rng.choice(["nič", "nič", "cancel", "kill"]) if number else "nič"
        if how != "nič":
            act = (lambda r: r.send("cancel")) if how == "cancel" else (lambda r: T.kill(r.p.pid))
            trigger = (rng.uniform(0.05, 0.8), 0, act)
        r = run(c, k, arguments(c, "versions", dst, [src], stamp, bw=2 if how != "nič" else 0), trigger)
        still_running(c, k, marker) if how != "kill" else time.sleep(0.5)
        end = time.time() + 30
        while how == "kill" and T.processes(marker) and time.time() < end:
            time.sleep(0.2)   # po SIGKILL jadra jeho rsync dobehne sám
        state = T.scan(dst)
        for key, item in before.items():
            if not item.same(state.get(key)) and key in src0:
                old.setdefault(key, []).append(item.value)
        interrupted += not r.ok
        dirty = dirty or not r.ok
        if files(T.scan(src)).keys() != src0.keys():
            k.fail(2, f"beh {number}: zdroj sa zmenil")
        if r.ok:
            for key, item in src0.items():
                if not item.same(state.get(key)):
                    k.fail(3, f"beh {number}: „ok“, ale záloha {key!r} nesedí")
            code, out, err = T.bounded([T.ENGINE, "--tidy-versions", dst, str(keep), stamp], 60,
                                       env=dict(os.environ, HOME=T.WORK + "/domov", CFFIXED_USER_HOME=T.WORK + "/domov"))
            if code != 0:
                k.fail(3 if code is not None else 7, f"beh {number}: upratovanie verzií skončilo {code}: {(out + err)[-200:]!r}")
            state = T.scan(dst)
            for key, item in src0.items():
                if not item.same(state.get(key)):
                    k.fail(4, f"beh {number}: upratovanie verzií poškodilo aktuálnu zálohu {key!r}")
        versions = versions_of(state)
        for key, history in old.items():
            current = state.get(key)
            # najnovších `keep` starých obsahov (bez toho, ktorý je zhodný s aktuálnym)
            newest = [v for v in dict.fromkeys(reversed(history)) if not (current and current.value == v)][:keep]
            missing = [v for v in newest if v not in versions.get(key, set())]
            if missing and dirty and len(versions.get(key, set())) >= 1:
                k.note("po prerušenom behu vytlačil odseknutý súbor staršiu celú verziu")
            elif missing:
                k.fail(4, f"beh {number} (ponechať {keep}): chýba {len(missing)} z {len(newest)} najnovších verzií súboru {key!r}")
    state = files(T.scan(dst))
    if not r.ok:
        last = run(c, k, arguments(c, "versions", dst, [src], "2026-12-20_1000"))
        if not last.ok:
            k.fail(6, f"záverečná záloha neprešla: {last.tail()}")
        state = files(T.scan(dst))
    for key, item in files(T.scan(src)).items():
        if not item.same(state.get(key)):
            k.fail(3, f"na konci nie je celá aktuálna záloha: {key!r}")
    return f"behov {rounds}, prerušených {interrupted}, ponechať {keep}"


def case_snapshots(c, k, base, marker):
    rng = c["rng"]
    src, dst = base + "/zdroj", base + "/cieľ"
    names = tree(rng, src, 15, big=1)
    os.makedirs(dst)
    good = {}          # meno snímky -> stav hneď po úspešnom behu
    previous, rounds = None, rng.randint(3, 6)
    for number in range(rounds):
        for rel in rng.sample(names, rng.randint(1, 4)):
            T.write(src + "/" + rel, b"snimka %d " % number + rng.randbytes(rng.randint(1, 200_000)), 1_600_100_000 + 1000 * number)
        stamp = f"2026-12-{number + 1:02d}_1000"
        how = rng.choice(["nič", "nič", "cancel", "kill"]) if number else "nič"
        trigger = None
        if how != "nič":
            act = (lambda r: r.send("cancel")) if how == "cancel" else (lambda r: T.kill(r.p.pid))
            trigger = (rng.uniform(0.02, 0.6), 0, act)
        extra = ["--link-dest", "../" + previous] if previous else []
        r = run(c, k, arguments(c, "copy", f"{dst}/{stamp}", [src], bw=2 if how != "nič" else 0, extra=extra), trigger)
        end = time.time() + 30
        while T.processes(marker) and time.time() < end:
            time.sleep(0.2)
        still_running(c, k, marker)
        for name, before in good.items():
            now = T.scan(f"{dst}/{name}")
            if set(now) != set(before) or any(not before[x].same(now[x]) or (before[x].kind == "file" and before[x].mtime != now[x].mtime) for x in before):
                k.fail(4, f"beh {number} zmenil staršiu celú snímku {name}: {T.short([x for x in before if x not in now or not before[x].same(now[x]) or before[x].mtime != now[x].mtime])}")
        if r.ok:
            state = T.scan(f"{dst}/{stamp}")
            for key, item in files(T.scan(src)).items():
                if not item.same(state.get(key)):
                    k.fail(3, f"beh {number}: „ok“, ale snímka nemá správny {key!r}")
            good[stamp] = state
            previous = stamp
        elif how == "nič":
            k.fail(6, f"beh {number} bez prerušenia zlyhal: {r.tail()}")
    if not good:
        k.fail(3, "neostala ani jedna celá snímka")
    return f"behov {rounds}, celých snímok {len(good)}"


def case_unreadable(c, k, base, marker):
    rng = c["rng"]
    src, dst = source_and_destination(c, base)
    folder = src + "/zamknutý priečinok"
    os.makedirs(folder)
    for i in range(5):
        T.write(f"{folder}/tajný {i}.bin", rng.randbytes(1000 + i), 1_600_000_000)
    if rng.random() < 0.6:   # v cieli už sú staré kópie zamknutého obsahu
        os.makedirs(dst + "/zamknutý priečinok", exist_ok=True)
        for i in range(3):
            T.write(f"{dst}/zamknutý priečinok/tajný {i}.bin", b"stara kopia %d" % i, 1_500_000_000)
        T.write(dst + "/zamknutý priečinok/len v cieli.txt", b"len tu", 1_500_000_000)
    src0, dst0 = T.scan(src), T.scan(dst)
    what = rng.choice(["priečinok", "súbory", "oboje", "v cieli", "koreň podpriečinka bez x"])
    locked = []

    def lock(path, mode=0):
        locked.append((path, os.lstat(path).st_mode & 0o7777))
        os.chmod(path, mode)

    hidden = set()
    try:
        if what in ("priečinok", "oboje"):
            lock(folder)
            hidden |= {x for x in files(src0) if x.startswith("zamknutý priečinok/")}
        if what == "koreň podpriečinka bez x":
            lock(folder, 0o600)
            hidden |= {x for x in files(src0) if x.startswith("zamknutý priečinok/")}
        if what in ("súbory", "oboje"):
            candidates = sorted(x for x, i in files(src0).items() if not x.startswith("zamknutý"))
            for key in rng.sample(candidates, rng.randint(1, 8)):
                lock(src0[key].path)
                hidden.add(key)
        if what == "v cieli":
            folders = sorted(x for x, i in dst0.items() if i.kind == "dir")
            if folders:
                lock(dst + "/" + rng.choice(folders), rng.choice([0, 0o500]))
        r = run(c, k, arguments(c, c["op"], dst, [src], "2026-12-01_1000"))
        still_running(c, k, marker)
    finally:
        for path, mode in reversed(locked):
            try:
                os.chmod(path, mode)
            except OSError:
                pass
        # rsync -a preniesol práva aj do cieľa: bez ich vrátenia by sa obsah zdal stratený.
        for d, ds, _ in os.walk(dst):
            for x in ds:
                p = os.path.join(d, x)
                if not os.path.islink(p):
                    try:
                        os.chmod(p, os.lstat(p).st_mode & 0o7777 | 0o700)
                    except OSError:
                        pass
    if hidden and r.ok:
        k.fail(3, f"„ok“, hoci sa zo zdroja nedalo čítať ({what})")
    check_basic_hidden(k, c, r, src, dst, src0, dst0, hidden, what)
    return f"zamknuté: {what}, kód {r.code}"


def check_basic_hidden(k, c, r, src, dst, src0, dst0, hidden, what):
    now, state = T.scan(src), T.scan(dst)
    for key, item in files(src0).items():
        if key not in now:
            if c["op"] != "move" or not item.same(state.get(key)):
                k.fail(1, f"{what}: zdroj zmizol a v cieli nie je: {key!r}")
        elif not item.same(now[key]):
            k.fail(2, f"{what}: zmenil sa zdroj {key!r}")
    versions = versions_of(state)
    for key, old in files(dst0).items():
        have = state.get(key)
        new = src0.get(key)
        if old.same(have) or (new and new.same(have)):
            continue
        if c["op"] == "versions" and old.value in versions.get(key, set()):
            continue
        # Výnimka len vtedy, keď bol ten priečinok naozaj zamknutý (inak sa v ňom zrkadlí ako všade).
        locked_folder = what in ("priečinok", "oboje", "koreň podpriečinka bez x") and key.startswith("zamknutý priečinok/")
        if c["op"] == "mirror" and key not in src0 and not locked_folder:
            continue
        k.fail(4, f"{what}: starý obsah cieľa zmizol alebo sa pomiešal: {key!r} (teraz {have and have.kind})")
    if r.ok:
        missing = [x for x, i in files(src0).items() if x not in hidden and not i.same(state.get(x))]
        if missing:
            k.fail(3, f"{what}: „ok“, ale chýba {T.short(missing)}")


def many(c, base, holding):
    rng = c["rng"]
    src, dst = base + "/zdroj", base + "/cieľ"
    os.makedirs(src + "/veľa")
    os.makedirs(dst)
    os.makedirs(holding)
    for i in range(2):
        T.write(f"{src}/0 veľký {i}.bin", rng.randbytes(3_000_000), 1_600_000_000 + i)
    names = []
    for i in range(rng.randint(600, 800)):
        rel = f"veľa/{rng.choice(T.NAMES)[:30]} {i:04d}.bin"
        T.write(src + "/" + rel, b"%d " % i + rng.randbytes(rng.randint(1, 2000)), 1_600_000_000 + i)
        names.append(rel)
    return src, dst, names


def case_vanish(c, k, base, marker):
    rng = c["rng"]
    holding = base + "/odložené"
    src, dst, names = many(c, base, holding)
    src0 = files(T.scan(src))
    gone = rng.sample(names, rng.randint(500, len(names) - 20))

    def take(r):
        for i, rel in enumerate(gone):
            try:
                os.rename(src + "/" + rel, f"{holding}/{i}")   # súbor „zmizne“, ale dá sa spočítať
            except OSError:
                pass

    r = run(c, k, arguments(c, "move", dst, [src], bw=rng.choice([3, 6])), (rng.uniform(0.1, 1.2), 0, in_background(take)))
    join(r)
    still_running(c, k, marker)
    everywhere = hashes(T.scan(src)) | hashes(T.scan(dst)) | hashes(T.scan(holding))
    lost = [x for x, i in src0.items() if i.value not in everywhere]
    if lost:
        k.fail(1, f"miznúce súbory: {len(lost)} obsahov sa stratilo: {T.short(lost)}")
    state, held = T.scan(dst), hashes(T.scan(holding))
    wrong = [x for x, i in src0.items() if not i.same(state.get(x)) and i.value not in held and i.value not in hashes(T.scan(src))]
    if wrong:
        k.fail(1, f"miznúce súbory: presunuté nie sú pod svojím menom: {T.short(wrong)}")
    return f"zmizlo {len(held)} z {len(src0)}, kód {r.code}"


def case_unopenable(c, k, base, marker):
    rng = c["rng"]
    src, dst, names = many(c, base, base + "/odložené")
    src0 = files(T.scan(src))
    locked = rng.sample(names, rng.randint(500, len(names) - 20))
    try:
        for rel in locked:
            os.chmod(src + "/" + rel, 0)
        r = run(c, k, arguments(c, "move", dst, [src]))
        still_running(c, k, marker)
        state = T.scan(dst)
        missing = [x for x in locked if not os.path.lexists(src + "/" + x) and not src0[T.norm(x)].same(state.get(T.norm(x)))]
    finally:
        for rel in locked:
            if os.path.lexists(src + "/" + rel):
                os.chmod(src + "/" + rel, 0o644)
    if missing:
        k.fail(1, f"neotvoriteľné súbory zmizli zo zdroja bez kópie: {T.short(missing)}")
    if r.ok:
        k.fail(3, f"„ok“, hoci {len(locked)} súborov sa nedalo otvoriť")
    now = T.scan(src)
    lost = [x for x, i in src0.items() if not i.same(now.get(x)) and not i.same(state.get(x))]
    if lost:
        k.fail(1, f"neotvoriteľné súbory: stratené {T.short(lost)}")
    closed = {T.norm(x) for x in locked}
    undelivered = [x for x, i in src0.items() if x not in closed and not i.same(state.get(x))]
    if undelivered:
        k.fail(6, f"jeden alebo viac neotvoriteľných súborov zastavilo aj čitateľné: {len(undelivered)}: {r.tail()}")
    return f"neotvoriteľných {len(locked)} z {len(src0)}, kód {r.code}"


def run_case(c):
    k = T.Checker(c)
    base = f"{T.WORK}/e{c['index']:03d}"
    os.makedirs(base)
    try:
        info = globals()["case_" + c["kind"]](c, k, base, base + "/")
        k.info = info or ""
        if T.STOP.is_set():
            return None
        return k
    finally:
        for d, ds, fs in os.walk(base):
            for x in ds + fs:
                p = os.path.join(d, x)
                if not os.path.islink(p):
                    try:
                        os.chmod(p, 0o700)
                    except OSError:
                        pass
        T.remove_tree(base)


if __name__ == "__main__":
    T.ENGINE_LIMIT = 120
    C.suite(C.parser().parse_args(), parameters, run_case)
