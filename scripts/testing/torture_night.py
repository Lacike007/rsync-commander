#!/usr/bin/env python3
"""Nočný beh týracích testov: semienko za semienkom, prípad po prípade, so súhrnom po každom prípade.

    python3 scripts/testing/torture_night.py --hours 8 --log PRIEČINOK [--start-seed N] [--suites events,server,disk,fake] [jadro]

Sady: events (torture_events.py, interný disk), server (torture_server.py, stroj s Linuxom), disk (torture_test.py,
obrazy diskov, len macOS), fake (torture_fake.py, „server“ za falošným ssh). Každý prípad beží v samostatnom procese s časovým limitom; obrazy po štyroch prípadoch
s tou istou dvojicou súborových systémov, z odložených prázdnych obrazov. Keď niektoré pripojenie, odpojenie alebo
práca s obrazom raz neskončí v limite, obrazy sa do konca behu nepoužijú. Počas celého behu drží zámok
/tmp/rsync-commander-test.lock (ten istý ako test.sh). Súhrn: PRIEČINOK/suhrn.txt, celý výpis: PRIEČINOK/vypis.log."""
import argparse, os, plistlib, random, re, shlex, shutil, signal, subprocess, sys, tempfile, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import torture_server as S   # pre prácu s priečinkom na serveri (tie isté poistky)
import torture_test as T

LOCK = "/tmp/rsync-commander-test.lock"
PREFIX = "RSCN"
PER_CHUNK = 4
INACTIVITY = {"events": 420, "server": 600, "disk": 240, "fake": 240}   # limit jedného prípadu
# Známe, prijaté správanie: neráta sa medzi zlyhania, v súhrne je osobitne.
ACCEPTED = [r"--partial nechal po prerušení", r"po SIGKILL jadra jeho rsync beží ďalej", r"po SIGKILL alebo odpojení disku",
            r"po prerušenom spojení alebo zabití jadra ostali", r"po prerušenom behu vytlačil odseknutý súbor",
            r"odkazy vedúce mimo stromu vynechajú"]


class Night:
    def __init__(self, args):
        self.args = args
        self.log = os.path.abspath(args.log)
        os.makedirs(self.log, exist_ok=True)
        self.start = time.time()
        self.deadline = self.start + args.hours * 3600
        self.cases, self.ok, self.failed = 0, 0, 0
        self.per_suite = {}
        self.failures = {}     # kľúč -> [počet, prvé hlásenie, prípad, príkaz]
        self.known = {}        # text -> [počet, príkaz]
        self.seeds = {}        # semienko -> mená zlyhaných prípadov
        self.disk_off = None
        self.server_off = None
        self.notes = []
        self.child = None
        self.base = None

    def note(self, text):
        line = time.strftime("%H:%M:%S ") + text
        self.notes.append(line)
        print(line, flush=True)
        self.write_output(line + "\n")

    def write_output(self, text):
        with open(self.log + "/vypis.log", "a", errors="replace") as f:
            f.write(text)

    def summary(self, finished=False):
        out = ["Týranie cez noc – %s" % ("skončené" if finished else "beží"),
               "začiatok %s, uplynulo %.1f h z %.1f" % (time.strftime("%F %T", time.localtime(self.start)), (time.time() - self.start) / 3600, self.args.hours),
               "prípadov %d, v poriadku %d, zlyhaných %d, rôznych zlyhaní %d" % (self.cases, self.ok, self.failed, len(self.failures)),
               "po sadách: " + ", ".join("%s %d" % x for x in sorted(self.per_suite.items())),
               "jadro: " + self.args.engine]
        if self.disk_off:
            out.append("OBRAZY DISKOV VYPNUTÉ: " + self.disk_off)
        if self.server_off:
            out.append("SERVER VYPNUTÝ: " + self.server_off)
        out.append("\n== Zlyhania (rovnaké sú spojené) ==")
        for count, text, name, command in sorted(self.failures.values(), key=lambda x: -x[0]):
            out.append("%d× %s\n     prvý prípad: %s\n     zopakuj: %s" % (count, text, name, command))
        out.append("\n== Známe, prijaté ==")
        for text, (count, command) in self.known.items():
            out.append("%d× %s\n     napr.: %s" % (count, text, command))
        out.append("\n== Semienka so zlyhaním ==")
        for seed, names in self.seeds.items():
            out.append("%d: %s" % (seed, ", ".join(names)))
        out.append("\n== Poznámky behu ==")
        out += self.notes[-40:]
        with open(self.log + "/suhrn.tmp", "w", errors="replace") as f:
            f.write("\n".join(out) + "\n")
        os.replace(self.log + "/suhrn.tmp", self.log + "/suhrn.txt")

    # ---------- výsledky ----------

    def command(self, suite, seed, name):
        script = {"events": "torture_events.py", "server": "torture_server.py", "disk": "torture_test.py", "fake": "torture_fake.py"}[suite]
        extra = " --jobs 1" if suite == "disk" else ""
        return "python3 %s --seed %d --only %s%s %s" % (shlex.quote(os.path.join(HERE, script)), seed, name.split("-")[0], extra, shlex.quote(self.args.engine))

    def add_known(self, text, command):
        entry = self.known.setdefault(text, [0, command])
        entry[0] += 1

    def record(self, suite, seed, name, failed, lines):
        self.cases += 1
        self.per_suite[suite] = self.per_suite.get(suite, 0) + 1
        command = self.command(suite, seed, name)
        messages = [m.group(1) for m in (re.match(r"^      (\[[\w]+\] .*)$", x) for x in lines) if m]
        for line in lines:
            if line.startswith("      známe: "):
                self.add_known(line[len("      známe: "):], command)
        if not failed:
            self.ok += 1
            return
        self.failed += 1
        self.seeds.setdefault(seed, []).append(name)
        first = messages[0] if messages else "zlyhanie bez hlásenia"
        if all(any(re.search(p, m) for p in ACCEPTED) for m in messages) and messages:
            self.add_known(first, command)
            return
        # rovnaké zlyhanie = sada, operácia a udalosť z mena, invariant a text bez mien a čísel
        shape = "-".join(x for x in name.split("-")[1:-1] if x not in ("APFS", "APFSx", "ExFAT", "MSDOS"))
        text = re.sub(r"\[[^\]]{2,}\]$|'[^']*'|\"[^\"]*\"|/[^\s:]+", "…", first)
        text = re.sub(r"\d+", "N", text).split(": …")[0][:160]
        key = (suite, shape, text)
        if key in self.failures:
            self.failures[key][0] += 1
        else:
            self.failures[key] = [1, f"[{suite}] {first[:600]}", name, command]

    # ---------- jeden proces sady ----------

    def run_suite(self, suite, seed, command, env):
        """Spustí sadu; limit platí na každý prípad zvlášť (od posledného výsledku). Na nič nečaká donekonečna."""
        path = self.log + "/.sada.log"
        with open(path, "wb") as out:
            p = self.child = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT, env=env, start_new_session=True)
        position, current, block, last, results, hung = 0, None, [], time.time(), 0, False

        def flush():
            nonlocal current, results
            if current:
                self.record(suite, seed, current[0], current[1], block)
                results += 1
                self.summary()
            current = None
            block.clear()

        def read():
            nonlocal position, current, last
            with open(path, "rb") as f:
                f.seek(position)
                data = f.read()
            data = data[:data.rfind(b"\n") + 1]
            position += len(data)
            text = data.decode("utf-8", "replace")
            if text:
                self.write_output(text)
            for line in text.splitlines():
                m = re.match(r"^(ok  |FAIL) +(\S+(?: \S+)*?)(?:  .*)?$", line)
                z = re.match(r"^ZNÁME (\d+)×: (.*) \(napr\. --seed \d+ --only (\S+)\)$", line)
                if m and re.match(r"^[kesf]\d{3}-", m.group(2)):
                    flush()
                    current, last = (m.group(2), m.group(1) == "FAIL"), time.time()
                    block.append(line)
                elif z and suite == "disk":
                    flush()
                    for _ in range(int(z.group(1))):
                        self.add_known(z.group(2), self.command(suite, seed, z.group(3)))
                elif line.startswith("      "):
                    block.append(line)
                elif line.startswith("ZASEKNUTÝ DISK"):
                    self.disk_off = line

        while p.poll() is None:
            time.sleep(0.3)
            read()
            if time.time() - last > INACTIVITY[suite]:
                hung = True
                break
        if hung:
            self.note(f"{suite}: prípad neskončil do {INACTIVITY[suite]} s (semienko {seed}, {' '.join(command[-6:])})")
            self.end_child()
        code = p.poll()
        read()
        flush()
        self.child = None
        if not hung and code not in (0, 1, 9) or (code == 1 and not results):
            with open(path, errors="replace") as f:
                tail = f.read()[-600:]
            self.note(f"{suite}: sada skončila kódom {code} (semienko {seed}): {tail}")
            if suite == "server":
                self.server_off = "sada skončila chybou: " + tail.strip().splitlines()[-1][:300] if tail.strip() else f"kód {code}"
        return code, hung

    def end_child(self):
        p = self.child
        if not p or p.poll() is not None:
            return
        for sig, wait in ((signal.SIGTERM, 90), (signal.SIGKILL, 10)):
            try:
                os.killpg(p.pid, sig)
            except OSError:
                pass
            end = time.time() + wait
            while p.poll() is None and time.time() < end:
                time.sleep(0.2)
            if p.poll() is not None:
                return
        self.note(f"proces {p.pid} sa nedá ukončiť (zaseknutý v jadre systému?) – nechávam ho")

    # ---------- upratanie po zabitej sade ----------

    def own_images(self):
        """Prípojné body obrazov, ktorých súbor leží v našom pracovnom priečinku."""
        code, out, _ = T.bounded(["hdiutil", "info", "-plist"], 60)
        if code != 0:
            return []
        points = []
        for image in plistlib.loads(out).get("images", []):
            if os.path.realpath(image.get("image-path", "")).startswith(self.tmp + "/"):
                points += [e["mount-point"] for e in image.get("system-entities", []) if e.get("mount-point", "").startswith("/Volumes/" + PREFIX)]
        return points

    def sweep(self):
        """Procesy a obrazy, ktoré po sebe nechala sada (len tie z nášho pracovného priečinka)."""
        listing = subprocess.run(["ps", "-axww", "-o", "pid=,command="], capture_output=True, timeout=60).stdout.decode("utf-8", "replace")
        for line in listing.splitlines():
            pid, _, command = line.strip().partition(" ")
            # len programy, ktoré testy spúšťajú – systémové pomocné procesy obrazov sa nezabíjajú
            program = os.path.basename(command.split()[0]) if command.split() else ""
            if program not in ("rsync", "RsyncCommander", "ssh", "sh", "bash", "tar"):
                continue
            if pid.isdigit() and int(pid) != os.getpid() and (self.tmp in command or "/Volumes/" + PREFIX in command):
                T.kill(int(pid))
        if T.MAC:
            for point in self.own_images():
                code, _, _ = T.bounded(["hdiutil", "detach", "-force", point], 60)
                if code is None:
                    self.disk_off = "odpojenie neskončilo: " + point
                    self.note(self.disk_off)
        for name in os.listdir(self.tmp):
            path = self.tmp + "/" + name
            if name.startswith("rsct-tyranie-") and not (T.MAC and self.own_images()):
                T.remove_tree(path)

    # ---------- zámok a plán ----------

    def lock(self):
        waited = False
        while time.time() < self.deadline:
            try:
                os.symlink(str(os.getpid()), LOCK)
                return True
            except FileExistsError:
                try:
                    owner = int(os.readlink(LOCK))
                    os.kill(owner, 0)
                except (ValueError, ProcessLookupError):
                    try:
                        os.remove(LOCK)
                    except OSError:
                        pass
                    continue
                except (OSError, PermissionError):
                    owner = "?"
                if not waited:
                    self.note(f"iný beh testov drží zámok (PID {owner}), čakám")
                    waited = True
                time.sleep(20)
        return False

    def unlock(self):
        try:
            if os.readlink(LOCK) == str(os.getpid()):
                os.remove(LOCK)
        except OSError:
            pass

    def mac_suite_running(self):
        out = subprocess.run(["pgrep", "-fl", "test-all.sh"], capture_output=True, text=True, timeout=60).stdout
        for line in out.splitlines():
            # len samotný skript (nie shell, ktorý ho spustil) a len keď zahŕňa Mac
            m = re.match(r"^\d+ (?:\S*/)?zsh \S*test-all\.sh(.*)$", line)
            if m:
                only = re.search(r"--only[ =](\S+)", m.group(1))
                if not only or "mac" in only.group(1):
                    return True
        return False

    def server_setup(self):
        host = self.args.host
        try:
            for line in open(os.path.expanduser("~/.config/rsync-commander-dev/test-all.env")):
                if not host and line.startswith("RSC_TEST_LINUX="):
                    host = line.split("=", 1)[1].strip().strip("'\"")
        except OSError:
            pass
        if not host or not re.match(r"^[A-Za-z0-9][A-Za-z0-9._@-]*$", host):
            self.server_off = "RSC_TEST_LINUX nie je nastavené"
            return
        S.HOST = self.args.host = host
        try:
            S.BASE = self.base = S.make_base()
            self.note(f"priečinok na serveri: {host}:{self.base}")
        except (Exception, SystemExit) as error:
            self.server_off = str(error)[:300]

    def disk_chunks(self, seed):
        """Prípady jedného semienka po štvoriciach s rovnakými súborovými systémami (dva obrazy na štyri prípady)."""
        T.SEED = seed
        groups = {}
        for index in range(600):
            c = T.case_parameters(index)
            groups.setdefault((c["sfs"], c["dfs"]), []).append(index)
        order = random.Random(seed)
        while groups:
            key = order.choice(sorted(groups))
            chunk, groups[key] = groups[key][:PER_CHUNK], groups[key][PER_CHUNK:]
            if not groups[key]:
                del groups[key]
            yield chunk

    def run(self):
        engine = os.path.abspath(self.args.engine)
        if not os.access(engine, os.X_OK):
            sys.exit("jadro neexistuje: " + engine)
        suites = [s for s in self.args.suites.split(",") if s in ("events", "server", "disk", "fake") and (T.MAC or s != "disk")]
        self.tmp = os.path.realpath(tempfile.mkdtemp(prefix="rsct-noc-"))
        # Kópia jadra: prestavba počas noci beh nezmení.
        shutil.copy2(engine, self.log + "/RsyncCommander")
        self.args.engine = self.log + "/RsyncCommander"
        cache = self.tmp + "/obrazy"
        os.makedirs(cache)

        def stop(*_):
            raise KeyboardInterrupt
        for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(number, stop)
        if T.MAC:
            subprocess.Popen(["caffeinate", "-i", "-s", "-w", str(os.getpid())], stdin=subprocess.DEVNULL)
        env = dict(os.environ, TMPDIR=self.tmp)
        try:
            if not self.lock():
                self.note("zámok sa neuvoľnil, nič sa nespustilo")
                return
            if "server" in suites:
                self.server_setup()
            seed = self.args.start_seed or random.SystemRandom().randrange(1, 10**6)
            self.note(f"prvé semienko {seed}")
            while time.time() < self.deadline:
                # Jedno semienko: striedavo štyri prípady udalostí, štyri na serveri a štvorica na obrazoch.
                chunks = self.disk_chunks(seed) if "disk" in suites else iter(())
                for step in range(self.args.rounds):
                    for suite in suites:
                        if time.time() >= self.deadline:
                            break
                        cases = ",".join(str(i) for i in range(step * PER_CHUNK, (step + 1) * PER_CHUNK))
                        if suite in ("events", "fake"):
                            for index in cases.split(","):
                                self.run_suite(suite, seed, [sys.executable, os.path.join(HERE, "torture_%s.py" % suite), "--seed", str(seed),
                                                             "--cases", index, self.args.engine], env)
                                self.sweep()
                        elif suite == "server" and not self.server_off:
                            for index in cases.split(","):
                                if self.server_off or time.time() >= self.deadline:
                                    break
                                _, hung = self.run_suite(suite, seed, [sys.executable, os.path.join(HERE, "torture_server.py"), "--seed", str(seed),
                                                                       "--cases", index, "--host", self.args.host, "--remote-base", self.base,
                                                                       self.args.engine], env)
                                self.sweep()
                        elif suite == "disk" and not self.disk_off:
                            if self.mac_suite_running():
                                self.note("beží test-all.sh na Macu – obrazy teraz vynechávam")
                                continue
                            chunk = next(chunks, None)
                            if not chunk:
                                continue
                            stuck = self.tmp + "/zaseknutý-disk"
                            code, hung = self.run_suite(suite, seed, [sys.executable, os.path.join(HERE, "torture_test.py"), "--seed", str(seed),
                                                                      "--cases", ",".join(map(str, chunk)), "--jobs", "1", "--keep-cases",
                                                                      "--volume-prefix", PREFIX, "--image-size", "200m", "--image-cache", cache,
                                                                      "--stuck-file", stuck, self.args.engine], env)
                            if hung or code == 9 or os.path.exists(stuck):
                                why = open(stuck).read().strip().replace("\n", "; ")[:300] if os.path.exists(stuck) else "prípad na obraze disku neskončil v limite"
                                self.disk_off = self.disk_off or why
                                self.note("obrazy diskov sa do konca behu nepoužijú: " + why)
                            self.sweep()
                        self.summary()
                seed += 1
        except KeyboardInterrupt:
            for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
                signal.signal(number, signal.SIG_IGN)
            self.note("prerušené, upratujem")
        finally:
            for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
                signal.signal(number, signal.SIG_IGN)
            self.end_child()
            self.sweep()
            if self.base:
                try:
                    S.remote_remove(self.base)
                except Exception as error:
                    self.note(f"priečinok na serveri ostal: {self.base} ({error})")
            self.unlock()
            left = self.own_images() if T.MAC else []
            if left:
                self.note("ostali pripojené obrazy: %s (pracovný priečinok %s)" % (left, self.tmp))
            else:
                T.remove_tree(self.tmp)
            if os.path.exists(self.log + "/.sada.log"):
                os.remove(self.log + "/.sada.log")
            self.note("koniec: prípadov %d, zlyhaných %d" % (self.cases, self.failed))
            self.summary(finished=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("engine", nargs="?", default=".build/release/RsyncCommander")
    ap.add_argument("--hours", type=float, required=True)
    ap.add_argument("--log", required=True)
    ap.add_argument("--start-seed", type=int, default=None)
    ap.add_argument("--suites", default="events,server,disk,fake")
    ap.add_argument("--rounds", type=int, default=20, help="koľko kôl na jedno semienko")
    ap.add_argument("--host", default=None)
    Night(ap.parse_args()).run()


if __name__ == "__main__":
    main()
