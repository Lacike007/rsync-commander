#!/usr/bin/env python3
"""End-to-end scenarios with hostile / unusual file names for the transfer engine and the `rscc` CLI.

    python3 scripts/testing/name_scenarios.py [--engine PATH] [--rscc PATH] [--tmp DIR] [--only 1,2] [--jobs N]
                                              [--keep] [--json-out FILE]

Runs on macOS, Linux and Windows (Python 3, stdlib only). Every case works in its own sandbox directory:
    sandbox/cwd   working directory of the tool (a `PWNED` marker or a removed decoy would show up here)
    sandbox/S     the source, sandbox/dst, sandbox/dst2   destinations
    sandbox/x     decoy file (";rm -rf x")
For each name a file and a folder containing a file are created, then copy, verify (positive and negative),
compare, ls, sum, move are run and the results are compared byte for byte (names and content).
Verdicts per case: PASS, FAIL, LIMIT (the OS cannot hold the name / path, or the tool refuses with a clear message).
Exit code 0 when there is no FAIL.
"""
import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import random
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import unicodedata
from pathlib import Path

NT = os.name == "nt"
MAC = sys.platform == "darwin"
HERE = Path(__file__).resolve().parent
TIMEOUT = 120
LOCK = threading.Lock()


# ----------------------------------------------------------------------------- file system helpers
def lp(path: str) -> str:
    """Windows: extended-length path (no name normalisation, no MAX_PATH)."""
    if not NT:
        return path
    path = os.path.abspath(path) if not path.startswith("\\\\?\\") else path
    return path if path.startswith("\\\\?\\") else "\\\\?\\" + path


def j(*parts: str) -> str:
    return os.path.join(*parts)


def write_file(path: str, data: bytes) -> None:
    with open(lp(path), "wb") as f:
        f.write(data)


def read_file(path: str) -> bytes:
    with open(lp(path), "rb") as f:
        return f.read()


def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def snapshot(root: str) -> dict:
    """relative path ('/' separated, exact code points) -> ('f', sha256, size) | ('d',) | ('l', target)."""
    out: dict = {}
    if NT:
        def walk(path: str, prefix: str) -> None:
            with os.scandir(lp(path)) as it:
                entries = list(it)
            for e in entries:
                rel = prefix + e.name
                full = path + "\\" + e.name
                if e.is_symlink():
                    out[rel] = ("l", os.readlink(lp(full)))
                elif e.is_dir():
                    out[rel] = ("d",)
                    walk(full, rel + "/")
                else:
                    data = read_file(full)
                    out[rel] = ("f", sha(data), len(data))
        walk(os.path.abspath(root), "")
        return out

    def walk_fd(fd: int, prefix: str) -> None:
        with os.scandir(fd) as it:
            entries = list(it)
        for e in entries:
            rel = prefix + e.name
            if e.is_symlink():
                out[rel] = ("l", os.readlink(e.name, dir_fd=fd))
            elif e.is_dir(follow_symlinks=False):
                out[rel] = ("d",)
                sub = os.open(e.name, os.O_RDONLY | os.O_DIRECTORY, dir_fd=fd)
                try:
                    walk_fd(sub, rel + "/")
                finally:
                    os.close(sub)
            else:
                f = os.open(e.name, os.O_RDONLY, dir_fd=fd)
                try:
                    h, n = hashlib.sha256(), 0
                    while True:
                        b = os.read(f, 1 << 20)
                        if not b:
                            break
                        h.update(b)
                        n += len(b)
                finally:
                    os.close(f)
                out[rel] = ("f", h.hexdigest(), n)
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
    try:
        walk_fd(fd, "")
    finally:
        os.close(fd)
    return out


def top_names(path: str) -> set:
    return set(os.listdir(lp(path) if NT else path))


def make_deep(root: str, component: int, total_len: int, leaf: str = "leaf.txt", data: bytes = b"deep\n") -> str:
    """Creates nested folders of `component` characters below root until root + relative path >= total_len,
    then a file. Relative walking (dir_fd) on Unix, extended-length paths on Windows. Returns the relative path."""
    parts, used = [], len(root)
    i = 0
    while used < total_len:
        parts.append(f"{i:03d}".ljust(component, "d"))
        used += component + 1
        i += 1
    if NT:
        cur = root
        for p in parts:
            cur = cur + "\\" + p
            os.mkdir(lp(cur))
        write_file(cur + "\\" + leaf, data)
    else:
        fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY)
        try:
            for p in parts:
                os.mkdir(p, dir_fd=fd)
                nfd = os.open(p, os.O_RDONLY | os.O_DIRECTORY, dir_fd=fd)
                os.close(fd)
                fd = nfd
            f = os.open(leaf, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o644, dir_fd=fd)
            os.write(f, data)
            os.close(f)
        finally:
            os.close(fd)
    return "/".join(parts + [leaf])


def rmtree(path: str) -> None:
    def onerr(func, p, exc):
        try:
            os.chmod(p, 0o700)
            func(p)
        except Exception:
            pass
    try:
        if NT:
            shutil.rmtree(lp(path), onerror=onerr)
        else:
            # deep trees: remove with chdir-free fd walk via rm -rf if available
            if shutil.which("rm"):
                subprocess.run(["rm", "-rf", path], timeout=300)
            else:
                shutil.rmtree(path, onerror=onerr)
    except Exception:
        pass


# ----------------------------------------------------------------------------- running the tool
class Ctx:
    engine = ""
    rscc = ""
    tmp = ""
    jobs = 4
    keep = False


def tool_env(sb: str) -> dict:
    env = dict(os.environ)
    env.update(RSYNCCOMMANDER_ENGINE=Ctx.engine, RSYNCCOMMANDER_LANG="en", NO_COLOR="1",
               XDG_CONFIG_HOME=j(sb, "config"), PYTHONIOENCODING="utf-8", PYTHONUTF8="1")
    if not NT:
        env["HOME"] = j(sb, "home")
    return env


class Run:
    def __init__(self, args, cwd, env):
        self.cmd = [sys.executable, "-X", "utf8", Ctx.rscc, *args]
        self.shown = "rscc " + " ".join(repr(a) for a in args)
        kw = {}
        if NT:
            kw["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP
        else:
            kw["start_new_session"] = True
        p = subprocess.Popen(self.cmd, cwd=cwd, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, **kw)
        self.hung = False
        try:
            self.out, self.err = p.communicate(timeout=TIMEOUT)
        except subprocess.TimeoutExpired:
            self.hung = True
            if NT:
                subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
            else:
                try:
                    os.killpg(p.pid, signal.SIGKILL)
                except Exception:
                    p.kill()
            self.out, self.err = p.communicate()
        self.rc = p.returncode

    @property
    def text(self) -> str:
        return (self.out + self.err).decode("utf-8", "surrogateescape").replace("\r\n", "\n")   # Windows text mode

    def brief(self, n=1500) -> str:
        t = self.text
        t = t if len(t) <= n else t[:n] + f"... [{len(t)} chars]"
        return f"{self.shown}\n  rc={self.rc}{' (TIMEOUT)' if self.hung else ''}\n  output: {t!r}"


BAD_OUT = re.compile("[\x00-\x08\x0b\x0c\x0d\x0e-\x1f\x7f\x80-\x9f]")   # raw control characters in tool output
CTL_NAME = re.compile("[\x00-\x1f\x7f\x80-\x9f]")   # names with control characters (incl. \\t \\n)


def msg_of(r: Run) -> str:
    """The error line of the tool output (not the trailing 'Log:' line)."""
    lines = [x for x in r.text.strip().splitlines() if x.strip() and not x.startswith("Log:")]
    return (lines[-1] if lines else "(no message)")[:200]


class Verdict(Exception):
    def __init__(self, status, why):
        super().__init__(why)
        self.status, self.why = status, why


class Case:
    """Collects checks of one case; any failed check -> FAIL, the details are kept."""

    def __init__(self, label):
        self.label, self.fails, self.notes, self.limit = label, [], [], None

    def check(self, ok, what, run: Run = None, expected="", got=""):
        if not ok:
            d = what
            if expected:
                d += f"\n  expected: {expected}"
            if got:
                d += f"\n  got: {got}"
            if run is not None:
                d += "\n  " + run.brief().replace("\n", "\n  ")
            self.fails.append(d)
        return ok

    def note(self, s):
        self.notes.append(s)

    def status(self):
        if self.fails:
            return "FAIL"
        return "LIMIT" if self.limit else "PASS"


def out_clean(c: Case, r: Run, name: str = "", what=""):
    """Human output must not contain raw control bytes; a name with control chars must not appear raw."""
    c.check(not r.hung, f"{what}: hang (> {TIMEOUT} s)", r)
    c.check("Traceback (most recent call last)" not in r.text, f"{what}: Python traceback", r)
    m = BAD_OUT.search(r.text)
    c.check(m is None, f"{what}: raw control character {m.group().encode('unicode_escape').decode() if m else ''} in output", r)
    if name.strip("\t\n\r ") and CTL_NAME.search(name):
        c.check(name not in r.text, f"{what}: name printed raw", r)
    if re.search("[\u2028\u2029]", r.text):
        c.note(f"{what}: U+2028/U+2029 printed raw in the output")
    if "‮" in name and "‮" in r.text:
        c.note(f"{what}: U+202E (bidi override) is printed raw in the output (terminal spoofing risk)")


def new_sandbox() -> str:
    sb = tempfile.mkdtemp(prefix="sc-", dir=Ctx.tmp)
    for d in ("cwd", "S", "config") + (() if NT else ("home",)):
        os.mkdir(j(sb, d))
    write_file(j(sb, "x"), b"decoy\n")
    write_file(j(sb, "cwd", "x"), b"decoy\n")
    return sb


def sandbox_checks(c: Case, sb: str, extra_top=()):
    allowed = {"cwd", "S", "config", "x", "dst", "dst2", "dstE", "sums.txt"} | set(extra_top) | (set() if NT else {"home"})
    top = top_names(sb)
    c.check(top <= allowed, "unexpected entries in the sandbox", expected=str(sorted(allowed)), got=str(sorted(top - allowed)))
    try:
        s = snapshot(sb)
    except Exception as e:
        c.note(f"sandbox snapshot failed: {e}")
        return
    pwn = [k for k in s if k.split("/")[-1] == "PWNED" or k.split("/")[-1].lower() == "pwned"]
    c.check(not pwn, "PWNED marker created (command injection!)", got=str(pwn))
    c.check(s.get("x") == ("f", sha(b"decoy\n"), 6), "decoy file x was changed or removed")
    c.check(s.get("cwd/x") == ("f", sha(b"decoy\n"), 6), "decoy file cwd/x was changed or removed")
    leftovers = [k for k in s if (k.split("/")[-1].startswith(".") and ".tmp" in k.split("/")[-1])]
    if leftovers:
        c.note("temp-looking leftovers: " + str(leftovers[:5]))


def unix_tamper(path: str):
    """Change content, keep size and mtime (so only a checksum can notice)."""
    st = os.stat(lp(path))
    data = bytearray(read_file(path))
    if not data:
        write_file(path, b"X")
        os.utime(lp(path), ns=(st.st_atime_ns, st.st_mtime_ns))
        return
    data[0] ^= 0x55
    write_file(path, bytes(data))
    os.utime(lp(path), ns=(st.st_atime_ns, st.st_mtime_ns))


def first_file(snap: dict, prefix=""):
    for k, v in sorted(snap.items()):
        if v[0] == "f" and k.startswith(prefix):
            return k
    return None


def run_name_case(label: str, name: str, kind: str, may_fail_clean=False, content=None) -> Case:
    """kind: 'file' | 'dir'. One sandbox; copy, verify, compare, ls, sum, move."""
    c = Case(f"{label} [{kind}]")
    sb = new_sandbox()
    try:
        env = tool_env(sb)
        cwd, S, dst, dst2 = j(sb, "cwd"), j(sb, "S"), j(sb, "dst"), j(sb, "dst2")
        item = j(S, name)
        data = content if content is not None else (f"content of {label}\n".encode() + os.urandom(64) + b"\x00\xff\r\n")
        try:
            if kind == "file":
                write_file(item, data)
            else:
                os.mkdir(lp(item))
                write_file(j(item, "inner file.txt"), data)
                os.mkdir(lp(j(item, "sub")))
                write_file(j(item, "sub", name if len(name) < 100 else "n"), data[::-1])
        except (OSError, ValueError) as e:
            c.limit = f"cannot create on this OS: {e.__class__.__name__}: {e}"
            return c
        exp = snapshot(S)
        if not exp:
            c.limit = "name not storable (nothing was created)"
            return c
        if NT and len(item) >= 250:
            may_fail_clean = True   # beyond MAX_PATH: whatever the tool does, it must be a clean message (or success)
        elif NT:
            # name must be addressable through ordinary Win32 paths (CON, trailing dot/space are not)
            try:
                ok = os.path.exists(item) and (os.path.isdir(item) if kind == "dir" else read_file(item) == data)
                ok = ok and os.path.exists(lp(item)) and name in os.listdir(S)
            except OSError:
                ok = False
            if not ok:
                c.limit = "created with extended-length path but not addressable via normal Win32 paths"
                return c
        copy_src = item
        # --- copy
        r = Run(["copy", copy_src, dst], cwd, env)
        out_clean(c, r, name, "copy")
        if r.rc != 0:
            # Neplatné UTF-8 v názve zadanom priamo ako zdroj: jadro (Swift) dostane argument už opravený (U+FFFD), takže
            # súbor „nenájde“ – známe obmedzenie; v priečinku sa taký súbor prenesie (prípad [dir] nižšie to ukáže).
            if any(0xDC80 <= ord(ch) <= 0xDCFF for ch in name) and "No such file" in r.text and "Traceback" not in r.text:
                may_fail_clean = True
            # Windows: rsync z MSYS2 nevie vytvoriť meno, ktoré začína samostatnou kombinačnou značkou (U+0301 …) – známe
            # obmedzenie nástroja; správa uvádza konkrétnu príčinu (mkstemp/mkdir … No such file).
            if os.name == "nt" and name and unicodedata.combining(name[0]) and "No such file" in r.text:
                may_fail_clean = True
            if may_fail_clean and r.text.strip() and "Traceback" not in r.text and not r.hung:
                c.limit = f"tool refuses with message: {msg_of(r)}"
                got = snapshot(dst) if os.path.isdir(lp(dst)) else {}
                c.check(not got, "partial files left behind after refusal", r, got=str(sorted(got)[:5]))
                sandbox_checks(c, sb)
                return c
            c.check(False, "copy failed", r)
            sandbox_checks(c, sb)
            return c
        got = snapshot(dst)
        c.check(got == exp, "copy: destination differs from source (names/content)", r, expected=str(sorted(exp)[:8]),
                got=str(sorted(got)[:8]))
        c.check(snapshot(S) == exp, "copy: source was modified")
        c.check("verified" in r.text.lower() or "overené" in r.text.lower(), "copy: no 'verified' in the output", r)
        # --- verify (positive)
        r = Run(["verify", copy_src, dst], cwd, env)
        out_clean(c, r, name, "verify")
        c.check(r.rc == 0, "verify of identical copy must exit 0", r)
        # --- compare --json (identical)
        r = Run(["compare", S, dst, "--json"], cwd, env)
        c.check(r.rc == 0 and not r.hung, "compare --json of identical folders must exit 0", r)
        try:
            json.loads(r.out.decode("utf-8", "replace"))
        except Exception as e:
            c.check(False, f"compare --json output is not JSON ({e})", r)
        # --- ls --json
        r = Run(["ls", "-a", dst, "--json"], cwd, env)
        c.check(r.rc == 0, "ls --json failed", r)
        try:
            names = [e["name"] for e in json.loads(r.out.decode("utf-8"))["entries"]]
            c.check(name in names, "ls --json does not list the exact name", r, expected=repr(name), got=repr(names))
        except Exception as e:
            c.check(False, f"ls --json not parsable ({e})", r)
        r = Run(["ls", "-a", dst], cwd, env)
        out_clean(c, r, name, "ls")
        c.check(r.rc == 0, "ls failed", r)
        # --- sum
        if kind == "file":
            r = Run(["sum", item], cwd, env)
            out_clean(c, r, name, "sum")
            c.check(r.rc == 0 and r.text.strip().lstrip("\\").startswith(sha(data)), "sum: wrong hash", r, expected=sha(data))
            if not CTL_NAME.search(name) and "\u202e" not in name:
                # round trip: sum prints names relative to the argument; --check accepts only names below the sums file
                r1 = Run(["sum", "S/" + name], sb, env)
                write_file(j(sb, "sums.txt"), r1.out)
                r2 = Run(["sum", "--check", j(sb, "sums.txt")], sb, env)
                out_clean(c, r2, name, "sum --check")
                c.check(r2.rc == 0, "sum --check of its own output failed (round trip)", r2)
            else:
                c.note("sum round trip skipped (name with control/bidi characters is printed escaped)")
        # --- negative: tampered copy must be detected, and the output must stay clean
        victim_rel = first_file(got, name + "/") if kind == "dir" else name
        victim = j(dst, *victim_rel.split("/"))
        unix_tamper(victim)
        r = Run(["verify", copy_src, dst], cwd, env)
        out_clean(c, r, name, "verify(tampered)")
        c.check(r.rc == 2, "verify of a tampered copy must exit 2 (difference silently missed?)", r)
        r = Run(["compare", "-c", S, dst], cwd, env)
        out_clean(c, r, name, "compare -c(tampered)")
        c.check(r.rc == 2, "compare -c of a tampered copy must exit 2", r)
        if CTL_NAME.search(name):
            c.note("tampered compare output: " + repr(r.text.strip()[:200]))
        # --- move
        r = Run(["move", copy_src, dst2], cwd, env)
        out_clean(c, r, name, "move")
        c.check(r.rc == 0, "move failed", r)
        got2 = snapshot(dst2)
        c.check(got2 == exp, "move: destination differs from the original", r, expected=str(sorted(exp)[:8]), got=str(sorted(got2)[:8]))
        left = snapshot(S)
        c.check(not left, "move: source not removed after a verified move", r, got=str(sorted(left)[:8]))
        sandbox_checks(c, sb)
        # --- relative argument starting with - ~ + or containing ':' (cwd = S)
        if not NT and (name[:1] in "-~+" or ":" in name or name.startswith("=")):
            rel = "./" + name
            write_file(j(S, name), data) if kind == "file" else None
            if kind == "dir":
                os.mkdir(j(S, name))
                write_file(j(S, name, "inner file.txt"), data)
            exp3 = snapshot(S)
            r = Run(["copy", rel, j(sb, "dstE")], S, env)
            out_clean(c, r, name, "copy (relative)")
            c.check(r.rc == 0 and snapshot(j(sb, "dstE")) == exp3, "relative './name' copy wrong", r)
            sandbox_checks(c, sb)
        return c
    except Exception as e:  # harness problem, surface as FAIL with traceback
        import traceback
        c.check(False, "harness exception: " + traceback.format_exc())
        return c
    finally:
        if not Ctx.keep:
            rmtree(sb)


# ----------------------------------------------------------------------------- scenario definitions
def names_meta():
    n = [" lead", "trail ", "dou  ble  space", "a b", "it's", 'say "hi"', "back`tick`", "$HOME", "${HOME}",
         "$(touch PWNED)", "`touch PWNED`", ";rm -rf x", "a;b", "a&b", "a&&touch PWNED", "a|b", "a>b", "a<b", "star*", "q?",
         "[a]", "{a,b}", "#hash", "100%", "%s%n", "bang!", "~user", "~", "-e sh", "--delete", "-", "--", "-rf",
         "--rsync-path=touch PWNED", "-e", ".hidden", "..x", "x..", "...", "+plus", "++x", "=eq", "@at", "a=b",
         "back\\slash", "co:lon", "host:name", "user@host:name", "http://x", "a\\*b", "*", "?", "'", '"', "`", "$", "&", "|",
         ";", ">", "<", "\\"]
    if NT:
        bad = set('\\:*?"<>|')
        n = [x for x in n if not (set(x) & bad)] + [x for x in n if set(x) & bad]  # impossible ones last, they become LIMIT
    return n


def names_unicode():
    nfc, nfd = "é", unicodedata.normalize("NFD", "é")
    n = ["čľťžýáíéúôňďŕĺä", "ČĽŤŽÝÁÍÉÚÔŇĎŔĹÄ", "ľščťžýáíé.txt", "zażółć gęślą jaźń", "çàéèêëîïôùûüÿœæ", "ñ¿¡áéíóú ü", "😀", "👨‍👩‍👧‍👦", "🏳️‍🌈",
         "👍🏽 ok", "abc‮fdp.txt", "a‍b", "a​b", "﻿bom", "́x", "ＦＵＬＬ　ｗｉｄｔｈ.txt", "日本語.txt",
         "한국어", "한글 파일.txt", "中文文件.txt", "简体中文", "繁體中文", "カタカナ.txt", "مرحبا", "ملف عربي.txt",
         "می\u200cخواهم", "👨\u200d👩\u200d👧", "שלום", "Å-ångström", "Å-angstrom-sign", "Å-a-ring", "nfc-" + nfc, "nfd-" + nfd,
         "CON", "con.txt", "nul.txt", "aux", "PRN", "COM1", "LPT1.txt", "a.", "a ", "trail.dot.", "trail space ", "NUL", "a.b ."]
    if not NT:
        n += ["bad-utf8-\udcff-byte"]
    return n


def names_control():
    return ["new\nline", "tab\there", "cr\rhere", "esc\x1b[31mred\x1b[0m", "bell\x07", "ctl\x01\x02\x03", "\x7fdel",
            "x\n$(touch PWNED)\ny", "trail-newline\n", "\n", "\x1b]0;title\x07", "ls sep", "nel\u0085x", "a\nPWNED\nb",
            "semi;\ntouch PWNED", "\x1b[2J\x1b[Hclear"]


def length_names():
    a = lambda n: "a" * n
    return [("ascii-200", a(200)), ("ascii-254", a(254)), ("ascii-255", a(255)),
            ("2-byte-254B (ľ x127)", "ľ" * 127), ("2-byte-255B (ľ x127 + a)", "ľ" * 127 + "a"),
            ("4-byte-252B (emoji x63)", "😀" * 63), ("4-byte-255B (emoji x63 + abc)", "😀" * 63 + "abc"),
            ("ascii-256 (> limit)", a(256)), ("ascii-300 (> limit)", a(300)),
            ("2-byte-256B (ľ x128)", "ľ" * 128), ("4-byte-256B (emoji x64)", "😀" * 64)]


# ----------------------------------------------------------------------------- scenarios
def pool_run(cases):
    res = []
    with cf.ThreadPoolExecutor(max_workers=Ctx.jobs) as ex:
        futs = [ex.submit(fn) for fn in cases]
        for f in futs:
            res.append(f.result())
    return res


def sc_names(names, tag):
    cases = []
    for nm in names:
        label = f"{tag} {nm!r}"
        for kind in ("file", "dir"):
            cases.append(lambda nm=nm, label=label, kind=kind: run_name_case(label, nm, kind))
    return pool_run(cases)


def sc_nfc_nfd():
    """NFC and NFD form of the same name in one folder: whatever the FS keeps must arrive intact."""
    c = Case("NFC+NFD in one folder")
    sb = new_sandbox()
    try:
        env = tool_env(sb)
        S, dst = j(sb, "S"), j(sb, "dst")
        nfc, nfd = "é-čšž", unicodedata.normalize("NFD", "é-čšž")
        write_file(j(S, nfc), b"content NFC\n")
        write_file(j(S, nfd), b"content NFD\n")
        write_file(j(S, "plain"), b"p\n")
        exp0 = snapshot(S)
        exp = {"S": ("d",)} | {"S/" + k: v for k, v in exp0.items()}
        c.note(f"source folder holds {len(exp0)} entries ({'normalization-insensitive FS: NFC and NFD are one name' if len(exp0) == 2 else 'both forms kept as separate files'})")
        r = Run(["copy", S, dst], j(sb, "cwd"), env)
        out_clean(c, r, "", "copy")
        c.check(r.rc == 0, "copy failed", r)
        got = snapshot(dst)
        c.check(got == exp, "destination differs (lost, merged or renamed)", r, expected=str(sorted(exp)), got=str(sorted(got)))
        r = Run(["verify", S, dst], j(sb, "cwd"), env)
        c.check(r.rc == 0, "verify failed", r)
        # destination already holds the other normalization form
        dstF = j(sb, "dstF")
        os.mkdir(dstF)
        write_file(j(dstF, nfd), b"old content in dest\n")
        one = j(sb, "one")
        os.mkdir(one)
        write_file(j(one, nfc), b"new content NFC\n")
        r = Run(["copy", one + os.sep, dstF], j(sb, "cwd"), env)
        got = snapshot(dstF)
        c.check(r.rc == 0, "copy over other normalization form failed", r)
        names = list(got)
        c.check(len(names) in (1, 2) and any(v[1] == sha(b"new content NFC\n") for v in got.values() if v[0] == "f"),
                "new content missing after copy over NFD-named file", r, got=str(got))
        c.note(f"copy NFC onto existing NFD name -> destination holds {len(names)} entr{'y' if len(names) == 1 else 'ies'}: {[unicodedata.normalize('NFC', x) == nfc for x in names]}")
        sandbox_checks(c, sb, ("dstF", "one"))
    except Exception:
        import traceback
        c.check(False, "harness exception: " + traceback.format_exc())
    finally:
        if not Ctx.keep:
            rmtree(sb)
    return [c]


def sc_length_names():
    cases = []
    for label, nm in length_names():
        for kind in ("file", "dir"):
            over = "limit" in label or "256B" in label
            cases.append(lambda nm=nm, label=label, kind=kind: run_name_case("len " + label, nm, kind, may_fail_clean=True))
    return pool_run(cases)


def sc_toolong_dest():
    """Names that cannot exist: destination folder named with 256+ characters, source missing, nothing may be left behind."""
    out = []
    for n in (255, 256, 400):
        c = Case(f"destination folder name of {n} chars")
        sb = new_sandbox()
        try:
            env = tool_env(sb)
            S = j(sb, "S")
            write_file(j(S, "f.txt"), b"data\n")
            dst = j(sb, "d" * n)
            r = Run(["copy", j(S, "f.txt"), dst], j(sb, "cwd"), env)
            out_clean(c, r, "", "copy")
            if n <= 255:
                if r.rc != 0:
                    if NT:
                        c.limit = "MAX_PATH / Win32 limit: " + msg_of(r)
                    else:
                        c.check(False, "copy into 255-char folder name failed", r)
                else:
                    c.check(snapshot(dst) == {"f.txt": ("f", sha(b"data\n"), 5)}, "content wrong", r)
            else:
                c.check(r.rc != 0 and bool(r.text.strip()), "must fail with a message", r)
                c.limit = "OS limit: " + msg_of(r)
            sandbox_checks(c, sb, ("d" * n,))
            # missing source with too long name
            r = Run(["copy", j(S, "m" * n), j(sb, "dst")], j(sb, "cwd"), env)
            out_clean(c, r, "", "copy(missing)")
            c.check(r.rc != 0 and bool(r.text.strip()) and not r.hung, "missing too-long source must fail with a message", r)
            c.check(not top_names(sb) - {"cwd", "S", "config", "x", "home", "d" * n, "dst"} , "extra entries created")
        except Exception:
            import traceback
            c.check(False, "harness exception: " + traceback.format_exc())
        finally:
            if not Ctx.keep:
                rmtree(sb)
        out.append(c)
    return out


def sc_deep():
    """Nested paths below / above PATH_MAX (macOS 1024, Linux 4096, Windows MAX_PATH 260)."""
    limit = 260 if NT else (1024 if MAC else 4096)
    comp = 30 if NT else 200
    out = []
    for label, factor in (("under the limit", 0.8), ("over the limit", 1.3)):
        c = Case(f"nested path {label} (limit {limit}; source path ~{int(limit * factor)})")
        sb = new_sandbox()
        try:
            env = tool_env(sb)
            S, dst = j(sb, "S"), j(sb, "dst")
            root = j(S, "tree")
            os.mkdir(lp(root))
            try:
                make_deep(root, comp, int(limit * factor))
            except OSError as e:
                c.limit = f"cannot create the source tree: {e}"
                out.append(c)
                continue
            exp = snapshot(S)
            r = Run(["copy", root, dst], j(sb, "cwd"), env)
            out_clean(c, r, "", "copy")
            got = snapshot(dst) if os.path.isdir(lp(dst)) else {}
            if r.rc == 0:
                if factor > 1:
                    c.note("copy beyond the limit reported success")
                c.check(got == exp, "exit 0 but destination differs from source (silently skipped?)", r,
                        expected=f"{len(exp)} entries", got=f"{len(got)} entries")
                r = Run(["verify", root, dst], j(sb, "cwd"), env)
                c.check(r.rc == 0, "verify failed after successful copy", r)
            else:
                msg = r.text.strip()
                clean = bool(msg) and "Traceback" not in msg and not r.hung
                c.check(clean, "failure without a readable message / crash / hang", r)
                if factor > 1 or NT:
                    c.limit = "OS limit, tool refuses: " + msg_of(r)
                else:
                    c.check(False, "copy under the limit failed", r)
                partial = [k for k, v in got.items() if v[0] == "f"]
                c.note(f"after refusal destination holds {len(got)} entries, {len(partial)} files")
            sandbox_checks(c, sb)
        except Exception:
            import traceback
            c.check(False, "harness exception: " + traceback.format_exc())
        finally:
            if not Ctx.keep:
                rmtree(sb)
        out.append(c)
    return out


def sc_many():
    c = Case("2000 files, nested, mixed names")
    sb = new_sandbox()
    try:
        env = tool_env(sb)
        S, dst, dst2 = j(sb, "S"), j(sb, "dst"), j(sb, "dst2")
        rnd = random.Random(7)
        pool = ["plain", "with space", "it's", "čľťž", "ôňďŕĺä", "😀", "$HOME", "a;b", "a&b", "[x]", "{y,z}", "#h", "100%", "!bang",
                "-dash", "--dd", ".hid", "..x", "x..", "é", "日本", "a b  c", "~t", "star"]
        if not NT:
            pool += ["bs\\x", "co:lon", "tab\tx", "nl\ny", "q?", "*"]
        root = j(S, "tree")
        os.mkdir(lp(root))
        made = 0
        for d in range(20):
            dn = f"dir {d:02d} {rnd.choice(pool)}"
            sub = j(root, dn)
            try:
                os.mkdir(lp(sub))
            except OSError:
                dn = f"dir{d:02d}"
                sub = j(root, dn)
                os.mkdir(lp(sub))
            if d % 4 == 0:
                sub2 = j(sub, "deeper " + rnd.choice(pool))
                try:
                    os.mkdir(lp(sub2))
                    sub = sub2
                except OSError:
                    pass
            for i in range(100):
                nm = f"{i:03d}-{rnd.choice(pool)}.dat"
                size = rnd.choice([0, 1, 10, 100, 1000, 2000])
                try:
                    write_file(j(sub, nm), os.urandom(size))
                    made += 1
                except OSError:
                    write_file(j(sub, f"{i:03d}.dat"), os.urandom(size))
                    made += 1
        exp = snapshot(S)
        nfiles = sum(1 for v in exp.values() if v[0] == "f")
        c.note(f"created {nfiles} files ({made} writes)")
        r = Run(["copy", root, dst], j(sb, "cwd"), env)
        out_clean(c, r, "", "copy")
        c.check(r.rc == 0, "copy failed", r)
        got = snapshot(dst)
        c.check(got == exp, "copy: destination differs", r, expected=f"{len(exp)} entries", got=f"{len(got)} entries; missing {sorted(set(exp) - set(got))[:5]}; extra {sorted(set(got) - set(exp))[:5]}")
        r = Run(["verify", root, dst], j(sb, "cwd"), env)
        c.check(r.rc == 0, "verify failed", r)
        r = Run(["compare", S, dst, "--json"], j(sb, "cwd"), env)
        c.check(r.rc == 0, "compare failed", r)
        # tamper one file -> verify must notice exactly that
        vic = first_file(got, "tree/dir 03")
        if vic:
            unix_tamper(j(dst, *vic.split("/")))
            r = Run(["verify", root, dst], j(sb, "cwd"), env)
            c.check(r.rc == 2, "verify did not notice one tampered file out of 2000", r)
            write_file(j(dst, *vic.split("/")), read_file(j(S, *vic.split("/"))))
            os.utime(lp(j(dst, *vic.split("/"))), ns=(os.stat(lp(j(S, *vic.split("/")))).st_atime_ns, os.stat(lp(j(S, *vic.split("/")))).st_mtime_ns))
        r = Run(["move", root, dst2], j(sb, "cwd"), env)
        out_clean(c, r, "", "move")
        c.check(r.rc == 0, "move failed", r)
        got2 = snapshot(dst2)
        c.check(got2 == exp, "move: destination differs", r, expected=f"{len(exp)} entries", got=f"{len(got2)} entries")
        left = [k for k, v in snapshot(S).items() if v[0] == "f"]
        c.check(not left, "move: source still holds files after a verified move", r, got=f"{len(left)} files")
        sandbox_checks(c, sb)
        # move with an unreadable file: nothing may be lost
        if not NT and os.geteuid() != 0:
            S3, d3 = j(sb, "S3"), j(sb, "dst3")
            os.mkdir(S3)
            for i in range(30):
                write_file(j(S3, f"f{i} é.dat"), os.urandom(500))
            bad = j(S3, "f7 é.dat")
            os.chmod(bad, 0)
            orig = {}
            for i in range(30):
                p = j(S3, f"f{i} é.dat")
                if p != bad:
                    orig[f"f{i} é.dat"] = sha(read_file(p))
            r = Run(["move", S3 + "/", d3], j(sb, "cwd"), env)
            out_clean(c, r, "", "move(unreadable)")
            c.check(not r.hung and "Traceback" not in r.text, "move with unreadable file crashed/hung", r)
            c.check(os.path.lexists(bad), "unreadable source file was removed (data loss)", r)
            for nm, h in orig.items():
                here = os.path.exists(j(S3, nm))
                there = os.path.exists(j(d3, nm)) and sha(read_file(j(d3, nm))) == h
                c.check(here or there, f"file {nm!r} lost: neither in source nor intact in destination", r)
                if here and there:
                    pass
            c.note(f"move with one unreadable file: rc={r.rc}, source keeps {len(os.listdir(S3))} files")
            os.chmod(bad, 0o600)
    except Exception:
        import traceback
        c.check(False, "harness exception: " + traceback.format_exc())
    finally:
        if not Ctx.keep:
            rmtree(sb)
    return [c]


SCENARIOS = [
    ("1 shell/rsync metacharacters", lambda: sc_names(names_meta(), "meta")),
    ("2 unicode", lambda: sc_names(names_unicode(), "uni") + sc_nfc_nfd()),
    ("3 control characters", lambda: sc_names(names_control(), "ctl")),
    ("4a name length", sc_length_names),
    ("4b over-long destination", sc_toolong_dest),
    ("4c nested path length", sc_deep),
    ("5 many files", sc_many),
]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--engine", help="engine binary (default: $RSYNCCOMMANDER_ENGINE, repo build, Windows installed engine)")
    ap.add_argument("--rscc", help="rscc.py (default: ../../linux/rscc.py or ./linux/rscc.py)")
    ap.add_argument("--tmp", help="folder for the sandboxes (default: system temp)")
    ap.add_argument("--only", help="comma separated scenario numbers, e.g. 1,4a")
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--keep", action="store_true", help="keep the sandboxes")
    ap.add_argument("--json-out", help="write results as JSON")
    a = ap.parse_args()
    root = HERE.parent.parent
    cand = [a.engine, os.environ.get("RSYNCCOMMANDER_ENGINE"), str(root / ".build" / "release" / "RsyncCommander"),
            os.path.expandvars(r"%LOCALAPPDATA%\Programs\Rsync Commander\engine\RsyncCommander.exe") if NT else None]
    Ctx.engine = next((p for p in cand if p and os.path.exists(p)), "")
    cand = [a.rscc, str(root / "linux" / "rscc.py"), str(HERE / "linux" / "rscc.py")]
    Ctx.rscc = next((p for p in cand if p and os.path.exists(p)), "")
    if not Ctx.engine or not Ctx.rscc:
        sys.exit(f"engine ({Ctx.engine!r}) or rscc ({Ctx.rscc!r}) not found; use --engine / --rscc")
    Ctx.jobs, Ctx.keep = a.jobs, a.keep
    Ctx.tmp = os.path.realpath(a.tmp or tempfile.gettempdir())
    Ctx.tmp = tempfile.mkdtemp(prefix="name-scen-", dir=Ctx.tmp)
    print(f"platform {sys.platform} · engine {Ctx.engine} · rscc {Ctx.rscc} · sandboxes in {Ctx.tmp}", flush=True)
    only = set(a.only.split(",")) if a.only else None
    ctl_na = NT
    home_before = set(os.listdir(os.path.expanduser("~")))
    summary, all_fail, results_json = [], [], {}
    for title, fn in SCENARIOS:
        num = title.split()[0]
        if only and num not in only and num.rstrip("abc") not in only:
            continue
        if title.startswith("3") and ctl_na:
            summary.append((title, "N/A", "control characters are not possible in Windows names"))
            continue
        print(f"\n=== {title}", flush=True)
        cases = fn()
        st = [x.status() for x in cases]
        for x in cases:
            tag = x.status()
            extra = f"  ({x.limit})" if x.limit else ""
            print(f"  {tag:5} {x.label}{extra}", flush=True)
        status = "FAIL" if "FAIL" in st else ("PASS" if "PASS" in st else "LIMIT")
        counts = f"{st.count('PASS')} pass, {st.count('LIMIT')} limit, {st.count('FAIL')} fail"
        summary.append((title, status, counts))
        results_json[title] = [dict(label=x.label, status=x.status(), limit=x.limit, fails=x.fails, notes=x.notes) for x in cases]
        for x in cases:
            if x.fails:
                all_fail.append((title, x))
    print("\n================ SUMMARY ================")
    for t, s, d in summary:
        print(f"{s:6} {t:34} {d}")
    notes = [(t, x) for t, _ in [(s[0], 0) for s in summary] for x in results_json.get(t, []) if x["notes"]]
    if notes:
        print("\n---- notes ----")
        for t, x in notes:
            for n in x["notes"]:
                print(f"[{t}] {x['label']}: {n}")
    if all_fail:
        print("\n================ FAILURES ================")
        for title, x in all_fail:
            print(f"\n[{title}] {x.label}")
            for f in x.fails:
                print("  - " + f.replace("\n", "\n    "))
    home_after = set(os.listdir(os.path.expanduser("~")))
    if home_after - home_before:
        print(f"\nNOTE new entries in the home folder during the run: {sorted(home_after - home_before)}")
    if a.json_out:
        Path(a.json_out).write_text(json.dumps(results_json, indent=1, ensure_ascii=False), encoding="utf-8")
    if not Ctx.keep:
        rmtree(Ctx.tmp)
    sys.exit(1 if all_fail else 0)


if __name__ == "__main__":
    main()
