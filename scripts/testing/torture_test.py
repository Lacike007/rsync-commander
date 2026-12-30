#!/usr/bin/env python3
"""Náhodný záťažový („týrací“) test jadra: zložité mená a obsahy, čiastočne naplnený cieľ a prerušenia.

    python3 scripts/testing/torture_test.py [--seed N] [--seconds 50] [--only FILTER] [jadro]

macOS: zdroj a cieľ sú dočasné obrazy diskov (APFS, APFS s veľkosťou písmen, ExFAT, MS-DOS) s menom RSCT…;
iné disky sa nepoužívajú. Linux: len miestny dočasný priečinok (bez roota; bez odpojenia a plného disku).

Všetko sa overuje nezávisle v Pythone súčtami SHA-256, nikdy podľa slov jadra:
  1. zdrojový súbor zmizne len pri presune a len keď je v cieli ten istý obsah
  2. kopírovanie a zrkadlenie zdroj nemenia
  3. „ok“ len keď je v cieli všetko, čo tam má byť
  4. po prerušení nie je pod pravým menom neúplný ani pomiešaný súbor; starý obsah ostane, nahradí sa celý alebo je vo verziách
  5. mimo zdroja a cieľa sa nič nezmení (strážne súbory, aj za odkazmi)
  6. druhý beh po prerušení úlohu dokončí a nenechá dočasné súbory
  7. jadro skončí v časovom limite a nenechá bežiaci rsync

Známe správanie (vypíše sa ako ZNÁME, nie ako chyba): --partial nechá po prerušení odseknutý súbor; po tvrdom zabití
(SIGKILL) ostane skrytý dočasný súbor rsyncu a po zabití jadra jeho rsync beží ďalej.

Prípad je daný semienkom a poradovým číslom (k007 …); --only filtruje podľa názvu prípadu a ignoruje časový limit.
Okamih prerušenia závisí od rýchlosti počítača, takže opakovanie nemusí trafiť presne to isté miesto."""
import argparse, atexit, hashlib, json, os, random, re, shlex, shutil, signal, stat, subprocess, sys, tempfile, threading, time, unicodedata

MAC = sys.platform == "darwin"
FILESYSTEMS = {"APFS": "APFS", "APFSx": "Case-sensitive APFS", "ExFAT": "ExFAT", "MSDOS": "MS-DOS"} if MAC else {"local": None}
OPS = ["copy", "contents", "mirror", "move", "skip", "versions"]
EVENTS = ["none", "cancel", "killengine", "killrsync", "limit", "change"] + (["detach", "full"] if MAC else [])
RSYNCS = ["brew", "bundled"] if MAC else ["system"]   # brew: predvolený výber (novší z Homebrew a pribaleného)
# Jadro sa skúša z kópie v dočasnom priečinku, kde pribalený rsync sám nenájde.
if MAC:
    os.environ.setdefault("RSC_BUNDLED_RSYNC", os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "build", "mac-rsync", "rsync"))
ENGINE_LIMIT = 60
VERSIONS = "_verzie"
OWN_TEMP = ".rsync-commander-tmp"

ap = argparse.ArgumentParser()
ap.add_argument("engine", nargs="?", default=".build/release/RsyncCommander")
ap.add_argument("--seed", type=int, default=None)
ap.add_argument("--seconds", type=float, default=50)
ap.add_argument("--only", default=None)
ap.add_argument("--jobs", type=int, default=2, choices=(1, 2))
# Voľby pre nočný beh (torture_night.py): presné prípady, znovu použité obrazy a zastavenie pri zaseknutom disku.
ap.add_argument("--cases", default=None, help="čísla prípadov oddelené čiarkou")
ap.add_argument("--image-cache", default=None, help="priečinok s prázdnymi obrazmi na opakované použitie")
ap.add_argument("--image-size", default="60m")
ap.add_argument("--volume-prefix", default="RSCT")
ap.add_argument("--keep-cases", action="store_true", help="priečinky prípadov na obrazoch sa nemažú (obraz sa zahodí celý)")
ap.add_argument("--stuck-file", default=None, help="sem sa zapíše, že obraz disku neodpovedal")
# Ako modul (torture_events.py, torture_server.py) sa príkazový riadok nečíta.
ARGS = ap.parse_args() if __name__ == "__main__" else ap.parse_args([])
SEED = ARGS.seed if ARGS.seed is not None else random.SystemRandom().randrange(1, 10**6)

WORK = None
ENGINE = None
STOP = threading.Event()
LOCK = threading.Lock()
PROCESSES = set()
ATTACHED = {}      # prípojný bod -> obraz (len to, čo sme sami pripojili)


class Stuck(Exception):
    """hdiutil/diskutil neskončil v limite: ďalšia práca s obrazmi by mohla zaseknúť počítač."""


def bounded(args, timeout=60, data=None, env=None):
    """Spustí program vo vlastnej skupine procesov s časovým limitom. Po limite zabije skupinu a na koniec čaká len
    chvíľu – proces zaseknutý v jadre systému sa zabiť nedá a druhé čakanie by stálo donekonečna.
    Vráti (kód alebo None po limite, stdout, stderr) ako bajty."""
    with tempfile.TemporaryFile() as out, tempfile.TemporaryFile() as err:
        with tempfile.TemporaryFile() as inp:
            if data is not None:
                inp.write(data)
                inp.seek(0)
            p = subprocess.Popen(args, stdin=inp if data is not None else subprocess.DEVNULL, stdout=out, stderr=err,
                                 env=env, start_new_session=True)
            end = time.time() + timeout
            while p.poll() is None and time.time() < end:
                time.sleep(0.01)
            code = p.poll()
            if code is None:
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except OSError:
                    pass
                end = time.time() + 5
                while p.poll() is None and time.time() < end:
                    time.sleep(0.05)
        out.seek(0)
        err.seek(0)
        return code, out.read(), err.read()


def note_stuck(what):
    if ARGS.stuck_file:
        with open(ARGS.stuck_file, "a") as f:
            f.write(what + "\n")


def sh(*a, timeout=60):
    code, out, err = bounded(list(a), timeout)
    if code is None:
        note_stuck(" ".join(a))
        raise Stuck("neskončil do %d s: %s" % (timeout, " ".join(a)))
    return subprocess.CompletedProcess(a, code, out.decode("utf-8", "replace"), err.decode("utf-8", "replace"))


# ---------- obrazy diskov ----------

def volume_name(role, fs, worker):
    return ARGS.volume_prefix + role + {"APFS": "A", "APFSx": "X", "ExFAT": "E", "MSDOS": "M"}[fs] + str(worker)


class Disk:
    """Jeden obraz disku (na Linuxe obyčajný priečinok); vytvorí sa až pri prvom použití a používa sa opakovane."""

    def __init__(self, role, fs, worker):
        self.fs = fs
        if not MAC:
            self.root = f"{WORK}/disk-{role}{worker}"
            os.makedirs(self.root, exist_ok=True)
            return
        self.name = volume_name(role, fs, worker)
        self.root = "/Volumes/" + self.name
        self.image = f"{WORK}/{self.name}.dmg"
        if os.path.lexists(self.root):
            raise RuntimeError(self.root + " už existuje – nič nerobím")
        cached = ARGS.image_cache and f"{ARGS.image_cache}/{self.name}-{ARGS.image_size}.dmg"
        if cached and os.path.exists(cached):
            sh("cp", "-c", cached, self.image)
        if not os.path.exists(self.image):
            made = sh("diskutil", "image", "create", "blank", "--fs", FILESYSTEMS[fs], "--size", ARGS.image_size, "--volumeName", self.name, self.image)
            if made.returncode:
                made = sh("hdiutil", "create", "-size", ARGS.image_size, "-fs", FILESYSTEMS[fs], "-volname", self.name, self.image)
            if made.returncode:
                raise RuntimeError("obraz sa nevytvoril: " + made.stderr)
            if cached:   # prázdny obraz sa odloží skôr, než sa prvýkrát pripojí
                sh("cp", "-c", self.image, cached + ".new")
                os.replace(cached + ".new", cached)
        self.attach()

    def attach(self):
        if not MAC or self.root in ATTACHED:
            return
        if os.path.lexists(self.root):
            raise RuntimeError(self.root + " už existuje – nič nerobím")
        r = sh("hdiutil", "attach", "-nobrowse", self.image)
        if r.returncode or not os.path.ismount(self.root):
            raise RuntimeError("obraz sa nepripojil: " + r.stderr + r.stdout)
        ATTACHED[self.root] = self.image

    def detach(self):
        if MAC and self.root in ATTACHED:
            for _ in range(3):
                done = sh("hdiutil", "detach", "-force", self.root).returncode == 0
                if done or not os.path.ismount(self.root):
                    ATTACHED.pop(self.root, None)
                    return
                time.sleep(1)


def cleanup():
    STOP.set()
    with LOCK:
        running = list(PROCESSES)
    for p in running:
        try:
            os.killpg(p.pid, signal.SIGKILL)
        except OSError:
            pass
    if WORK:
        # Len to, čo pracuje v našom dočasnom priečinku alebo na našich pripojených obrazoch.
        for marker in [WORK.rsplit("/", 1)[1]] + [root + "/" for root in ATTACHED]:
            for pid, _, _ in processes(marker):
                kill(pid)
    for root in list(ATTACHED):
        try:
            sh("hdiutil", "detach", "-force", root)
        except Stuck:   # jedno zaseknuté odpojenie nesmie zastaviť ostatné
            print("odpojenie neskončilo:", root)
        if not os.path.ismount(root):
            ATTACHED.pop(root, None)
    if WORK and os.path.isdir(WORK) and not ATTACHED:
        remove_tree(WORK)


# ---------- procesy ----------

def processes(marker=None):
    """(pid, ppid, príkaz) bežiacich procesov; s `marker` len rsync (a jeho sh) s ním v príkaze."""
    out = []
    for line in subprocess.run(["ps", "-axww", "-o", "pid=,ppid=,state=,command="], capture_output=True, timeout=60).stdout.decode("utf-8", "replace").splitlines():
        parts = line.split(None, 3)
        if len(parts) == 4 and not parts[2].startswith("Z"):
            if marker is None or (marker in parts[3] and "rsync" in parts[3].split()[0]):
                out.append((int(parts[0]), int(parts[1]), parts[3]))
    return out


def kill(pid, sig=signal.SIGKILL):
    try:
        os.kill(pid, sig)
    except OSError:
        pass


def rsync_children(engine_pid):
    return [pid for pid, ppid, cmd in processes() if ppid == engine_pid and "rsync" in cmd.split()[0]]


# ---------- súborový strom ----------

def remove_tree(path):
    for d, ds, _ in os.walk(path):
        for x in ds:
            try:
                p = os.path.join(d, x)
                if not os.path.islink(p):
                    os.chmod(p, 0o700)
            except OSError:
                pass
    shutil.rmtree(path, ignore_errors=True)


def norm(rel):
    return unicodedata.normalize("NFC", rel) if MAC else rel


def digest(path):
    h = hashlib.sha256()
    try:
        f = open(path, "rb")
    except PermissionError:
        mode = stat.S_IMODE(os.lstat(path).st_mode)
        os.chmod(path, 0o600)
        try:
            with open(path, "rb") as f:
                return hashlib.sha256(f.read()).hexdigest()
        finally:
            os.chmod(path, mode)
    with f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


class Item:
    def __init__(self, kind, value="", size=0, mtime=0, path=""):
        self.kind, self.value, self.size, self.mtime, self.path = kind, value, size, mtime, path

    def same(self, other):
        return other is not None and self.kind == other.kind and self.value == other.value


def scan(root, skip_top=()):
    """{relatívna cesta: Item}; odkazy sa nenasledujú."""
    out = {}

    def walk(folder, rel):
        try:
            names = os.listdir(folder)
        except (FileNotFoundError, NotADirectoryError):
            return
        except PermissionError:
            return
        for name in names:
            if name == ".DS_Store" or name.startswith("._") or (not rel and (name in skip_top or name in (".fseventsd", ".Spotlight-V100", ".Trashes"))):
                continue
            path, r = folder + "/" + name, (rel + "/" + name if rel else name)
            st = os.lstat(path)
            if stat.S_ISLNK(st.st_mode):
                out[norm(r)] = Item("link", norm(os.readlink(path)), 0, st.st_mtime, path)
            elif stat.S_ISDIR(st.st_mode):
                out[norm(r)] = Item("dir", "", 0, st.st_mtime, path)
                walk(path, r)
            else:
                out[norm(r)] = Item("file", digest(path), st.st_size, st.st_mtime, path)
    walk(root, "")
    return out


NAMES = ["súbor", "čučoriedka ľúbi ôsmy deň", unicodedata.normalize("NFC", "žltý kôň"), unicodedata.normalize("NFD", "ťažký ďateľ"),
         "emoji 🚀👨‍👩‍👧", " medzera na začiatku", "medzera na konci ", "-pomlčka", "--delete", ".skryté", "nový\nriadok", "tab\tulátor",
         "úvodzovky \"a\" 'b'", "spätné\\lomítko", "veľké-MALÉ", "Veľké-malé", unicodedata.normalize("NFC", "é-dvojča"),
         unicodedata.normalize("NFD", "é-dvojča"), "dlhé" + "a" * 200, "ž" * 120, "hviezda*otáznik?", "dvoj:bodka", "a<b>c|d",
         "#\\#303", "$(echo x)", "[zátvorky]{}", "percento%20", "bodka na konci.", "~vlnka", "@at", "=x", "normál", "data 1", "data 2"]
EXTENSIONS = ["", ".txt", ".bin", " .jpg", ".tmp~"]
TIMES = [1, 86_400 * 3 + 1, 315_532_801, 1_000_000_001, 1_700_000_000, 1_700_000_001, 4_070_908_801]


def try_create(probe, path, kind):
    """Vytvorí meno v skúšobnom priečinku cieľa; False = cieľ ho neuloží alebo sa bije s iným (veľkosť písmen, diakritika)."""
    try:
        p = probe + "/" + path
        if kind == "dir":
            os.mkdir(p)
        else:
            os.close(os.open(p, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600))
        return norm(os.path.basename(p)) in [norm(x) for x in os.listdir(os.path.dirname(p))]
    except OSError:
        return False


def write(path, data, mtime=None):
    with open(path, "wb") as f:
        f.write(data)
    if mtime is not None:
        os.utime(path, (mtime, mtime))


def make_source(rng, root, probe, case):
    """Vytvorí zdrojový strom; len to, čo vie uložiť zdroj aj cieľ."""
    folders = [""]

    def add(rel, kind):
        full = root + "/" + rel
        if os.path.lexists(full) or not try_create(probe, rel, kind):
            return None
        try:
            if kind == "dir":
                os.mkdir(full)
            else:
                os.close(os.open(full, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o644))
        except OSError:
            return None
        return full

    def pick(ext=True):
        return rng.choice(NAMES) + (rng.choice(EXTENSIONS) if ext else "")

    for _ in range(rng.randint(3, 8)):
        parent = rng.choice(folders)
        rel = (parent + "/" if parent else "") + pick(False)
        if add(rel, "dir"):
            folders.append(rel)
    deep = ""
    for i in range(rng.randint(5, 12)):
        deep = (deep + "/" if deep else "") + f"hĺbka {i}"
        if not add(deep, "dir"):
            break
        folders.append(deep)
    for i in range(rng.randint(25, 60)):
        parent = rng.choice(folders)
        full = add((parent + "/" if parent else "") + pick(), "file")
        if full:
            size = rng.choice([0, 1, rng.randint(2, 5000), rng.randint(5000, 200_000)])
            write(full, rng.randbytes(size), rng.choice(TIMES) + rng.randint(0, 3))
    for i in range(rng.randint(1, 3)):
        full = add(f"veľký {i}.bin", "file")
        if full:
            write(full, rng.randbytes(rng.randint(1_500_000, 3_500_000)), 1_600_000_000 + i)
    full = add("riedky.bin", "file")
    if full:
        with open(full, "r+b") as f:
            f.write(b"zaciatok")
            f.seek(rng.randint(500_000, 2_000_000))
            f.write(b"koniec")
    for name, target in (("odkaz dobrý", "veľký 0.bin"), ("odkaz zlý", "nikde/nič"), ("odkaz na priečinok", folders[-1] or "."),
                         ("slučka", "slučka"), ("odkaz von", case["guard"]), ("odkaz na strážny súbor", case["guard"] + "/strážny.txt")):
        if case["links"] and rng.random() < 0.6 and not os.path.lexists(root + "/" + name) and try_create(probe, name, "file"):
            try:
                os.symlink(target, root + "/" + name)
            except OSError:
                pass
    if case["unreadable"]:
        full = add("bez práv.bin", "file")
        if full:
            write(full, b"tajne " * 100, 1_650_000_000)
            os.chmod(full, 0)


def make_destination(rng, base, source, root, guard, case):
    """Čiastočne naplnený cieľ; `base` je priečinok, ktorý zodpovedá koreňu zdroja."""
    keys = sorted(source)
    replaced = []
    for key in keys:
        item = source[key]
        if any(key.startswith(x + "/") for x in replaced) or rng.random() > case["fill"]:
            continue
        path = base + item.path[len(root):]   # meno v tom istom zápise diakritiky, aký má zdroj
        try:
            os.makedirs(os.path.dirname(path), exist_ok=True)
            if os.path.lexists(path):
                continue
            roll = rng.random()
            if item.kind == "dir":
                if roll < 0.06:
                    write(path, b"tu je subor namiesto priecinka " + key.encode(), 1_500_000_000)
                    replaced.append(key)
                elif roll < 0.10 and case["links"]:
                    os.symlink(guard, path)
                    replaced.append(key)
                else:
                    os.makedirs(path, exist_ok=True)
            elif item.kind == "file":
                if roll < 0.05:
                    os.mkdir(path)
                    write(path + "/vnútri.txt", b"priecinok namiesto suboru " + key.encode(), 1_500_000_000)
                elif roll < 0.30 and os.access(item.path, os.R_OK):
                    with open(item.path, "rb") as f:
                        write(path, f.read(), item.mtime)
                elif roll < 0.55:
                    write(path, rng.randbytes(item.size) if item.size else b"x", max(400_000_000, item.mtime - 100_000))
                elif roll < 0.75:
                    write(path, rng.randbytes(item.size) if item.size else b"y", min(3_000_000_000, max(item.mtime, 400_000_000) + 100_000))
                elif roll < 0.95 or not case["links"]:
                    write(path, rng.randbytes(item.size + rng.randint(1, 9000)), 1_550_000_000)
                else:
                    os.symlink(guard + "/strážny.txt", path)
        except OSError:
            pass
    for i in range(rng.randint(0, 5)):
        parent = rng.choice([""] + [k for k in keys if source[k].kind == "dir" and os.path.isdir(base + "/" + k) and not os.path.islink(base + "/" + k)
                                    and not any(k == x or k.startswith(x + "/") for x in replaced)])
        try:
            os.makedirs(base + "/" + parent, exist_ok=True)
            write(f"{base}/{parent}/navyše {i}.dat", rng.randbytes(rng.randint(1, 20_000)), 1_520_000_000)
        except OSError:
            pass


# ---------- jeden prípad ----------

def case_parameters(index):
    rng = random.Random(f"{SEED}/{index}")
    # Operácie a udalosti idú dokola v zamiešanom poradí, aby ich krátky beh pokryl čo najviac.
    order = random.Random(SEED)
    ops, events = OPS[:], EVENTS[:]
    order.shuffle(ops)
    order.shuffle(events)
    c = {"index": index, "op": ops[index % len(ops)], "event": events[(index + index // len(events)) % len(events)],
         "sfs": rng.choice(list(FILESYSTEMS)), "dfs": rng.choice(list(FILESYSTEMS)), "rsync": rng.choice(RSYNCS),
         "verify": rng.random() < 0.55, "owntemp": rng.random() < 0.3, "unreadable": rng.random() < 0.15,
         "control": rng.random() < 0.5, "nolang": rng.random() < 0.5, "fill": rng.choice([0, 0.3, 0.6]), "rng": rng}
    c["owntemp"] = c["owntemp"] and c["op"] in ("copy", "contents", "versions")   # appka ho používa len pri zálohe (kopírovaní)
    c["name"] = "k%03d-%s-%s-%s-%s-%s" % (index, c["sfs"], c["dfs"], c["op"], c["event"], c["rsync"])
    return c


class Run:
    def __init__(self, c, args, trigger=None):
        env = {k: v for k, v in os.environ.items() if not (c["nolang"] and (k == "LANG" or k.startswith("LC_")))}
        # Denníky a nastavenia jadra idú do dočasného „domova“, nie k používateľovi.
        env["HOME"] = env["CFFIXED_USER_HOME"] = WORK + "/domov"
        self.lines, self.phases, self.code, self.timeout, self.fired = [], [], None, False, False
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env, start_new_session=True)
        with LOCK:
            PROCESSES.add(self.p)
        reader = threading.Thread(target=self.read, daemon=True)
        reader.start()
        start = time.time()
        while self.p.poll() is None:
            now = time.time() - start
            if trigger and not self.fired and (now >= trigger[0] or (trigger[1] and len(self.phases) >= trigger[1])):
                self.fired = True
                trigger[2](self)
            if now > ENGINE_LIMIT or STOP.is_set():
                self.timeout = not STOP.is_set()
                try:
                    os.killpg(self.p.pid, signal.SIGKILL)
                except OSError:
                    pass
            time.sleep(0.02)
        reader.join(5)
        self.seconds = time.time() - start
        self.code = self.p.returncode
        with LOCK:
            PROCESSES.discard(self.p)

    def read(self):
        for raw in self.p.stdout:
            line = raw.decode("utf-8", "replace").rstrip("\n")
            self.lines.append(line)
            if '"phase"' in line:
                try:
                    phase = json.loads(line).get("phase")
                    if phase and (not self.phases or self.phases[-1] != phase):
                        self.phases.append(phase)
                except ValueError:
                    pass

    def send(self, text):
        try:
            self.p.stdin.write((text + "\n").encode())
            self.p.stdin.flush()
        except OSError:
            pass

    @property
    def ok(self):
        return self.code == 0

    def tail(self):
        for line in reversed(self.lines):
            if line.startswith("{") and '"done"' in line:
                try:
                    d = json.loads(line)
                    return "; ".join([d.get("text", "")] + d.get("errorLines", [])[-3:] + d.get("differences", [])[:3])[:600]
                except ValueError:
                    pass
        return " | ".join(self.lines[-4:])[:400]


def engine_args(c, mode_dest, source, stamp, bw):
    args = [ENGINE] + (["-forceBundledRsync", "YES"] if c["rsync"] == "bundled" else [])
    mode = {"mirror": "mirror", "move": "move"}.get(c["op"], "copy")
    args += ["--headless", mode, mode_dest, source, "--json"]
    if c["op"] == "contents" or c["contents"]:
        args.append("--contents")
    if not c["verify"]:
        args.append("--no-verify")
    if c["owntemp"]:
        args.append("--own-temp-dir")
    if c["op"] == "skip":
        args.append("--skip-existing")
    if c["op"] == "versions":
        args += ["--backup-dir", f"{VERSIONS}/2026-12-01_{stamp}"]
    if c["control"]:
        args.append("--control")
    if bw:
        args += ["--bw", str(bw)]
    return args


def is_temp(key, item):
    name = key.rsplit("/", 1)[-1]
    return item.kind != "dir" and (key.startswith(OWN_TEMP + "/") or re.match(r"^\..*\.[A-Za-z0-9]{6,10}$", name, re.S) is not None)


class Checker:
    def __init__(self, c):
        self.c, self.failures, self.known = c, [], []

    def fail(self, invariant, text):
        self.failures.append(f"[{invariant}] {text}")

    def note(self, text):
        if text not in self.known:
            self.known.append(text)


def short(keys):
    keys = sorted(keys)
    return repr([k if len(k) < 60 else k[:25] + "…" + k[-25:] for k in keys[:4]]) + (f" (+{len(keys) - 4})" if len(keys) > 4 else "")


def run_case(c, disks):
    rng = c["rng"]
    k = Checker(c)
    sdisk, ddisk = disks[("Z", c["sfs"])], disks[("C", c["dfs"])]
    sdisk.attach()
    ddisk.attach()
    sbase, dbase = f"{sdisk.root}/k{c['index']:03d}", f"{ddisk.root}/k{c['index']:03d}"
    guard = f"{WORK}/stráž-{c['index']}"
    c["guard"] = guard
    source = sbase + "/Zdroj ž"
    dest = dbase + "/Cieľ"
    probe = dbase + "/skúška"
    filler = ddisk.root + "/výplň"
    try:
        for d in (source, dest, probe, guard, sbase + "/stráž", dbase + "/stráž"):
            os.makedirs(d)
        for d in (guard, sbase + "/stráž", dbase + "/stráž"):
            write(d + "/strážny.txt", b"nedotknutelne", 1_600_000_000)
            write(d + "/vnútri.txt", b"nedotknutelne tiez", 1_600_000_000)
        try:
            os.symlink("x", probe + "/o")
            os.unlink(probe + "/o")
            c["links"] = True
        except OSError:
            c["links"] = False
        c["contents"] = c["op"] in ("mirror", "move", "skip", "versions") and rng.random() < 0.4
        contents = c["op"] == "contents" or c["contents"]
        make_source(rng, source, probe, c)
        src0 = scan(source)
        base = dest if contents else dest + "/Zdroj ž"
        make_destination(rng, base, src0, source, guard, c)
        guards0 = {d: scan(d) for d in (guard, sbase + "/stráž", dbase + "/stráž")}
        tree0 = {d: sorted(os.listdir(d)) for d in (sbase, dbase)}
        dst0 = scan(dest)
        prefix = "" if contents else "Zdroj ž/"
        wanted = {prefix + key: item for key, item in src0.items() if item.kind != "dir"}
        unreadable = {key for key, item in wanted.items() if item.kind == "file" and not os.access(item.path, os.R_OK)}

        def under_conflict(key):
            """Priečinok v cieli namiesto súboru (neprázdny): bez zrkadlenia ho rsync nesmie zmazať."""
            d = dst0.get(key)
            return d is not None and d.kind == "dir" and c["op"] != "mirror"

        def kept_by_skip(key):
            """--skip-existing: čo v cieli už je (alebo stojí v ceste), ostáva."""
            if c["op"] != "skip":
                return False
            parts = key.split("/")
            return key in dst0 or any(dst0.get("/".join(parts[:i])) and dst0["/".join(parts[:i])].kind != "dir" for i in range(1, len(parts)))

        # ---- prvý beh s udalosťou ----
        event = c["event"]
        interrupted = event not in ("none", "limit", "change")
        bw = rng.choice([3, 5, 8]) if event != "none" else 0
        changed = {}
        if event == "full":
            st = os.statvfs(ddisk.root)
            keep = rng.randint(200_000, 3_000_000)
            left = st.f_bavail * st.f_frsize - keep
            try:
                with open(filler, "wb") as f:
                    while left > 0:
                        f.write(b"\0" * min(left, 1 << 20))
                        left -= 1 << 20
            except OSError:
                pass

        def act(run):
            if event == "cancel":
                run.send("cancel") if c["control"] else kill(run.p.pid, signal.SIGTERM)
            elif event == "killengine":
                kill(run.p.pid)
            elif event == "killrsync":
                for _ in range(100):
                    pids = rsync_children(run.p.pid)
                    if pids or run.p.poll() is not None:
                        break
                    time.sleep(0.02)
                for pid in pids:
                    kill(pid)
                run.killed = bool(pids)
            elif event == "detach":
                ddisk.detach()
            elif event == "limit":
                c["control"] and run.send("limit %d" % rng.choice([0, 2, 20]))
            elif event == "change":
                big = [key for key, i in src0.items() if i.kind == "file" and i.size > 1_000_000 and key.startswith("veľký")]
                if big:
                    key = rng.choice(big)
                    try:
                        with open(source + "/" + key, "r+b") as f:   # ak už súbor nie je (presunutý), nič nevznikne
                            f.seek(rng.randrange(0, 1_000_000))
                            f.write(rng.randbytes(5000))
                            f.seek(0, 2)
                            f.write(rng.randbytes(rng.choice([0, 7000])))
                        changed[prefix + key] = Item("file", digest(source + "/" + key), os.path.getsize(source + "/" + key))
                    except OSError:
                        pass

        trigger = None
        if event not in ("none", "full"):
            trigger = (rng.uniform(0.15, 2.2), rng.choice([0, 0, 2, 3]), act)
        first = Run(c, engine_args(c, dest, source, "1000", bw), trigger)
        fired = first.fired and (event != "killrsync" or getattr(first, "killed", False))
        if STOP.is_set():
            return None
        if first.timeout:
            k.fail(7, f"jadro neskončilo do {ENGINE_LIMIT} s")
        # rsync po skončení jadra
        deadline = time.time() + (20 if event == "killengine" else 3)
        orphan = processes(c["marker_s"]) + processes(c["marker_d"])
        if orphan and event == "killengine":
            k.note("po SIGKILL jadra jeho rsync beží ďalej")
        while orphan and time.time() < deadline:
            time.sleep(0.2)
            orphan = processes(c["marker_s"]) + processes(c["marker_d"])
        if orphan:
            k.fail(7, "ostal bežať rsync: " + orphan[0][2][:200])
            for pid, _, _ in orphan:
                kill(pid)
        if event == "detach" and MAC:
            if os.path.lexists(ddisk.root) and not os.path.ismount(ddisk.root):
                k.fail(5, "na mieste odpojeného disku vznikol priečinok " + ddisk.root)
                shutil.rmtree(ddisk.root, ignore_errors=True)
            ddisk.detach()
            ddisk.attach()
        if os.path.exists(filler):
            os.remove(filler)

        def outside(when):
            for d, before in guards0.items():
                now = scan(d)
                if set(now) != set(before) or any(not before[x].same(now[x]) or before[x].mtime != now[x].mtime for x in before):
                    k.fail(5, f"{when}: zmenil sa strážny priečinok {d}: {short(set(now) ^ set(before))}")
            for d, before in tree0.items():
                now = sorted(os.listdir(d))
                if now != before and not (c["op"] == "move" and d == sbase):
                    k.fail(5, f"{when}: pri priečinku prípadu pribudlo/ubudlo {short(set(now) ^ set(before))}")

        def check_source(when, after):
            now = scan(source)
            for key, item in src0.items():
                full = prefix + key
                expected = changed.get(full, item)
                if key not in now:
                    if c["op"] != "move":
                        k.fail(2, f"{when}: zo zdroja zmizlo {key!r}")
                    elif item.kind != "dir" and not expected.same(after.get(full)):
                        have = after.get(full)
                        k.fail(1, f"{when}: zdroj zmazaný, ale v cieli nie je rovnaký obsah: {key!r} ({item.kind}, v cieli {have and (have.kind, have.size)}, v zdroji {expected.size} B)")
                elif item.kind != "dir" and not expected.same(now[key]):
                    k.fail(2, f"{when}: v zdroji sa zmenil obsah {key!r}")
            extra = set(now) - set(src0)
            if extra:
                k.fail(2, f"{when}: v zdroji pribudlo {short(extra)}")

        def versions_of(state):
            found = {}
            for key, item in state.items():
                if key.startswith(VERSIONS + "/") and item.kind != "dir":
                    parts = key.split("/", 2)
                    if len(parts) == 3:
                        found.setdefault(parts[2], []).append(item)
                        # kópia, ktorú vedľa verzie rsyncu uložila appka („meno (pôvodný).pripona“)
                        plain = re.sub(r" \(p(?:ô|o\u0302)vodn(?:ý|y\u0301)(?: \d+)?\)(?=(?:\.[^./]*)?$)", "", parts[2])
                        if plain != parts[2]:
                            found.setdefault(plain, []).append(item)
            return found

        partial = not c["owntemp"] and c["op"] != "skip"

        def check_destination(when, run, state):
            versions = versions_of(state)
            broken = []
            for key, item in wanted.items():
                have = state.get(key)
                new = changed.get(key, item)
                old = dst0.get(key)
                if have is None or new.same(have) or (old and old.same(have)) or item.same(have):
                    continue
                if key in changed:
                    continue   # súbor sa menil počas kopírovania: kontroluje sa len pri „ok“ s overením
                if have.kind == "dir" and new.kind != "dir":
                    continue
                broken.append((key, have, new))
            for key, have, new in broken:
                prefix_of = False
                if have.kind == "file" and new.kind == "file" and have.size < new.size:
                    with open(have.path, "rb") as a, open(src0_path(key), "rb") as b:
                        prefix_of = a.read() == b.read(have.size)
                text = f"{when}: pod pravým menom je iný obsah: {key!r} ({have.size} B, zdroj {new.size} B, {'začiatok zdroja' if prefix_of else 'pomiešaný'})"
                if prefix_of and partial and not run.ok:
                    k.note("--partial nechal po prerušení odseknutý súbor" + (" (starý obsah sa stratil)" if key in dst0 and c["op"] != "versions" else ""))
                else:
                    k.fail(4, text)
            # starý obsah cieľa: ostal, nahradil sa celý, alebo je vo verziách
            replaced_dirs = [x for x, i in wanted.items() if x in dst0 and dst0[x].kind == "dir"]
            for key, old in dst0.items():
                if old.kind == "dir" or key.startswith(VERSIONS + "/"):
                    continue
                have = state.get(key)
                if old.same(have):
                    continue
                # odkaz v cieli na mieste súboru zo zdroja rsync najprv zmaže; po neúspešnom behu tam ešte nemusí nič byť
                if old.kind == "link" and have is None and key in wanted and not run.ok:
                    continue
                kept = any(old.same(v) for v in versions.get(key, []))
                allowed_new = key in wanted and have is not None and (changed.get(key, wanted[key]).same(have) or wanted[key].same(have))
                if c["op"] == "skip":
                    k.fail(4, f"{when}: --skip-existing zmenil alebo zmazal existujúce {key!r} (teraz {have and have.kind})")
                elif c["op"] == "versions":
                    in_way = any(key == x or key.startswith(x + "/") for x in replaced_dirs)
                    if not kept and not in_way:
                        k.fail(4, f"{when}: starý obsah {key!r} nie je ani v cieli, ani vo verziách")
                elif not allowed_new:
                    gone_ok = c["op"] == "mirror" and key not in wanted and (contents or key.startswith(prefix))
                    # súbor stojaci v ceste priečinku zo zdroja smie nahradiť priečinok
                    in_way = key[len(prefix):] in src0 and src0[key[len(prefix):]].kind == "dir" and have is not None and have.kind == "dir"
                    if have is None and not gone_ok:
                        under = any(key.startswith(x + "/") for x in replaced_dirs)
                        if not under:
                            k.fail(4, f"{when}: z cieľa zmizlo {key!r}")
                    elif have is not None and not in_way and key not in wanted:
                        k.fail(4, f"{when}: zmenil sa súbor cieľa, ktorý nie je v zdroji: {key!r}")

        def src0_path(key):
            return src0[key[len(prefix):]].path

        def check_complete(when, state):
            missing = []
            for key, item in wanted.items():
                if key in unreadable or kept_by_skip(key):
                    continue
                if item.kind == "link" and c["owntemp"] and not c["links"]:
                    continue
                if key in changed:
                    have = state.get(key)
                    if c["verify"] and c["op"] != "move" and have and not changed[key].same(have) and not item.same(have):
                        # --skip-existing: overenie toleruje odlišné existujúce súbory a úlohu neoznačí za overenú.
                        if c["op"] == "skip":
                            k.note("pri --skip-existing overenie nezachytí súbor, ktorý sa zmenil počas kopírovania (úloha sa neoznačí za overenú)")
                            continue
                        k.fail(3, f"{when}: „ok“ s overením, ale zmenený súbor {key!r} je v cieli pomiešaný")
                    continue
                if not item.same(state.get(key)):
                    missing.append(key)
            if missing:
                have = state.get(missing[0])
                k.fail(3, f"{when}: „ok“, ale v cieli chýba alebo je iné: {short(missing)} (prvé: {wanted[missing[0]].kind}, v cieli {have and (have.kind, have.size)})")
            if c["op"] == "mirror":
                extra = [x for x, i in state.items() if i.kind != "dir" and x not in wanted and (contents or x.startswith(prefix)) and not x.startswith(OWN_TEMP)]
                if extra:
                    k.fail(3, f"{when}: „ok“ pri zrkadlení, ale v cieli ostalo navyše {short(extra)}")

        def temporaries(state):
            return [x for x, i in state.items() if is_temp(x, i) and x not in wanted and x not in dst0 and not x.startswith(VERSIONS + "/")]

        state = scan(dest)
        label = "1. beh"
        check_source(label, state)
        check_destination(label, first, state)
        outside(label)
        if first.ok and not (event == "detach" and fired):
            check_complete(label, state)
        elif first.ok:
            check_complete(label + " (po odpojení)", state)
        hard = event in ("killengine", "killrsync", "detach") and fired
        left = temporaries(state)
        if first.ok and left and not hard:
            k.fail(6, f"{label}: po „ok“ ostali dočasné súbory {short(left)}")
        if unreadable and first.ok:
            k.fail(3, f"{label}: „ok“, hoci súbor bez práv sa nedal prečítať")

        # ---- druhý beh: musí dokončiť ----
        second = None
        if not first.ok or interrupted or event == "change":
            move_done = c["op"] == "move" and not os.path.isdir(source)
            if not move_done:
                second = Run(c, engine_args(c, dest, source, "1100", 0))
                if STOP.is_set():
                    return None
                if second.timeout:
                    k.fail(7, "2. beh neskončil v limite")
                state = scan(dest)
                check_source("2. beh", state)
                check_destination("2. beh", second, state)
                outside("2. beh")
                # --skip-existing: v ceste stojí niečo iné než súbor (odkaz, priečinok) – overenie to právom hlási ako chýbajúce
                blocked = [x for x, i in wanted.items() if (under_conflict(x) and dst0.get(x + "/vnútri.txt"))
                           or (c["op"] == "skip" and kept_by_skip(x) and (x not in dst0 or dst0[x].kind != i.kind))]
                if second.ok:
                    check_complete("2. beh", state)
                elif not unreadable and not blocked:
                    k.fail(6, f"2. beh nedokončil úlohu (kód {second.code}): {second.tail()}")
                else:
                    lost = [x for x, i in wanted.items() if x not in unreadable and x not in blocked and not kept_by_skip(x) and x not in changed
                            and not i.same(state.get(x)) and not (i.kind == "link" and not c["links"])]
                    if lost:
                        k.fail(6, f"2. beh hlási chybu a neskopíroval ani ostatné: {short(lost)}: {second.tail()}")
                left = temporaries(state)
                if left:
                    if hard and not c["owntemp"]:
                        k.note("po SIGKILL alebo odpojení disku ostal v cieli skrytý dočasný súbor rsyncu")
                    else:
                        k.fail(6, f"po 2. behu ostali dočasné súbory {short(left)}")
            else:
                for key, item in wanted.items():
                    if not changed.get(key, item).same(state.get(key)) and not kept_by_skip(key):
                        k.fail(6, f"presun vyprázdnil zdroj, ale v cieli chýba {key!r}")
                        break
        if processes(c["marker_s"]) + processes(c["marker_d"]):
            k.fail(7, "na konci beží rsync")
        k.info = "udalosť %s%s, kód %s%s, %.1f s" % (event, "" if fired or event in ("none", "full") else " (nestihla sa)", first.code,
                                                    "" if second is None else f"/{second.code}", first.seconds + (second.seconds if second else 0))
        if k.failures:
            k.info += "\n      jadro 1: " + first.tail() + ("" if second is None else "\n      jadro 2: " + second.tail())
            k.info += "\n      verify=%s owntemp=%s contents=%s control=%s bezjazyka=%s naplnenie=%s bezpráv=%s bw=%s" % (
                c["verify"], c["owntemp"], contents, c["control"], c["nolang"], c["fill"], bool(unreadable), bw)
        return k
    finally:
        for d in (sbase, dbase, guard):
            if os.path.isdir(d) and not (ARGS.keep_cases and MAC and d != guard):
                remove_tree(d)
        if os.path.exists(filler):
            os.remove(filler)


# ---------- hlavný program ----------

def main():
    global WORK, ENGINE
    if not os.access(ARGS.engine, os.X_OK):
        sys.exit("jadro neexistuje: " + ARGS.engine)
    WORK = os.path.realpath(tempfile.mkdtemp(prefix="rsct-tyranie-"))
    atexit.register(cleanup)

    def stop(*_):
        raise KeyboardInterrupt
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    os.makedirs(WORK + "/domov")
    ENGINE = WORK + "/RsyncCommander"
    shutil.copy2(os.path.abspath(ARGS.engine), ENGINE)
    if MAC:
        taken = [volume_name(r, f, w) for r in "ZC" for f in FILESYSTEMS for w in range(ARGS.jobs)]
        taken = [n for n in taken if os.path.lexists("/Volumes/" + n)]
        if taken:
            sys.exit("zväzky už existujú, nič nerobím: " + ", ".join(taken))
    print(f"semienko {SEED}", flush=True)

    start = time.time()
    if ARGS.cases:
        queue = [int(x) for x in ARGS.cases.split(",")]
    elif ARGS.only:
        queue = [i for i in range(600) if ARGS.only in case_parameters(i)["name"]]
    else:
        queue = list(range(600))
    results = []

    def worker(number):
        class Lazy(dict):
            def __missing__(self, key):
                self[key] = Disk(key[0], key[1], number)
                return self[key]
        disks = Lazy()
        longest = 6.0
        while not STOP.is_set():
            with LOCK:
                if not queue or (not ARGS.only and not ARGS.cases and time.time() - start > ARGS.seconds - min(longest, 12)):
                    break
                index = queue.pop(0)
            c = case_parameters(index)
            c["marker_s"] = (disks_root("Z", c["sfs"], number)) + f"/k{index:03d}/"
            c["marker_d"] = (disks_root("C", c["dfs"], number)) + f"/k{index:03d}/"
            began = time.time()
            try:
                k = run_case(c, disks)
            except Stuck as error:
                print("ZASEKNUTÝ DISK: %s" % error, flush=True)
                STOP.set()
                break
            except Exception as error:
                if STOP.is_set():
                    break
                import traceback
                k = Checker(c)
                k.fail("test", f"výnimka v teste: {error!r}\n{traceback.format_exc()}")
                k.info = ""
            if k is None:
                break
            longest = max(longest, time.time() - began)
            with LOCK:
                results.append((c, k))
                print(("FAIL " if k.failures else "ok   ") + c["name"] + "  " + k.info, flush=True)
                for failure in k.failures:
                    print("      " + failure)
                if k.failures:
                    print("      zopakuj: python3 %s --seed %d --only %s %s" % (
                        shlex.quote(sys.argv[0]), SEED, c["name"].split("-")[0], shlex.quote(ARGS.engine)), flush=True)

    threads = [threading.Thread(target=worker, args=(n,), daemon=True) for n in range(ARGS.jobs)]
    try:
        for t in threads:
            t.start()
        while any(t.is_alive() for t in threads):
            time.sleep(0.1)
    except KeyboardInterrupt:
        signal.signal(signal.SIGINT, signal.SIG_IGN)
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        STOP.set()
        with LOCK:
            running = list(PROCESSES)
        for p in running:
            kill(p.pid)
        for t in threads:
            t.join(20)
        print("prerušené, upratujem")
        sys.exit(130)

    failed = [c for c, k in results if k.failures]
    known = {}
    for c, k in results:
        for text in k.known:
            known.setdefault(text, []).append(c["name"])
    for text, names in known.items():
        print(f"ZNÁME {len(names)}×: {text} (napr. --seed {SEED} --only {names[0].split('-')[0]})")
    print("spolu: semienko %d, prípadov %d, zlyhaní %d, %.0f s" % (SEED, len(results), len(failed), time.time() - start))
    if ARGS.stuck_file and os.path.exists(ARGS.stuck_file):
        sys.exit(9)
    sys.exit(1 if failed or not results else 0)


def disks_root(role, fs, worker):
    return "/Volumes/" + volume_name(role, fs, worker) if MAC else f"{WORK}/disk-{role}{worker}"


if __name__ == "__main__":
    main()
