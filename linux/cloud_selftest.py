#!/usr/bin/env python3
"""Test cloudu cez rclone (rsc_cloud.py, `rscc cloud`, `rscc cloud-serve`, odmietnutie v rscc mcp) bez siete.

Hlavná časť používa FALOŠNÝ rclone (skript, ktorý zapisuje argumenty a prostredie a vracia pripravené odpovede): skladanie argumentov,
čistenie prostredia, tajomstvo nikdy v argumentoch ani v logu, nepriateľské mená v lsjson, kontrola názvov zdrojov, zrušenie,
výsledky overenia, práva konfiguračného súboru, protokol cloud-serve.

Voliteľná časť (len keď existuje SKUTOČNÝ rclone; cesta v premennej RSC_TEST_RCLONE, inak sa hľadá `rclone` na zvyčajných miestach)
robí celý okruh proti vlastnému S3 serveru rclone (`rclone serve s3` na 127.0.0.1 s testovacími kľúčmi v dočasnom priečinku).
Nič sa nesťahuje ani neinštaluje; bez rclone sa táto časť preskočí a vypíše sa „skip“.

    python3 linux/cloud_selftest.py
"""
from __future__ import annotations

import selftest_tmp  # noqa: F401 – prvý: vlastný dočasný priečinok, na konci sa zmaže
import contextlib
import signal
import io
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from selftest_util import command_lines, pid_alive, pid_gone, run_script_fakes  # noqa: E402
import rsc_cloud as rc  # noqa: E402
import rsc_paths as _rsc_paths_t  # noqa: E402
_guarded: list[int] = []
_real_guard = rc.start_guard
rc.start_guard = lambda group: _guarded.append(group) or _real_guard(group)
# Stroj môže mať používateľa so skutočnou súkromnou skupinou (Linux, umask 002): tam sa 775 správne prijme. Tieto testy kontrolujú pravidlo
# bez nej; prijatie súkromnej skupiny má vlastné testy v toolupdates_selftest (s vloženým obsahom passwd/group).
_rsc_paths_t._private_group = lambda *args, **kwargs: False

failed = 0
base = Path(tempfile.mkdtemp(prefix="rsc-cloud-"))
os.chmod(base, 0o700)


def check(ok: bool, what: str) -> None:
    global failed
    failed += 0 if ok else 1
    print(("ok    " if ok else "FAIL  ") + what)


FAKE = r'''#!__PY__
import base64, http.server, json, os, shlex, subprocess, sys, time
D = os.environ["FAKE_DIR"]
argv = sys.argv[1:]
def canned(name):
    p = os.path.join(D, name + ".json")
    return json.load(open(p)) if os.path.exists(p) else {}
# každé spustenie má vlastný súbor: vo Windowse si súbežné zápisy na koniec spoločného súboru prepisujú riadky
os.makedirs(os.path.join(D, "log"), exist_ok=True)
log_path = os.path.join(D, "log", "%020d-%d" % (time.time_ns(), os.getpid()))
with open(log_path + ".tmp", "w") as log:
    env = {k: v for k, v in os.environ.items() if k.upper().startswith(("RCLONE_", "RSC_", "LD_", "DYLD_", "GODEBUG"))}
    log.write(json.dumps({"argv": argv, "env": env, "cwd": os.getcwd(), "path": os.environ.get("PATH")}) + "\n")
os.replace(log_path + ".tmp", log_path + ".json")
VALUED = {"--config", "--contimeout", "--timeout", "--retries", "--low-level-retries", "--password-command", "--rc-addr", "--rc-user",
          "--stats", "--stats-log-level", "--files-from-raw", "--combined"}
cmds, i = [], 0
while i < len(argv):
    a = argv[i]
    if a == "--":
        break
    if a.startswith("--"):
        i += 2 if a in VALUED else 1
        continue
    cmds.append(a); i += 1
def opt(name):
    return argv[argv.index(name) + 1] if name in argv else None
rest = argv[argv.index("--") + 1:] if "--" in argv else []
cfg = opt("--config")
cmd = cmds[0] if cmds else ""
state = canned("state")
def finish(spec, default_out=""):
    rc = spec.get("rc", 0)
    for line in spec.get("err", []):
        sys.stderr.write(line + "\n")
    sys.stderr.flush()
    sys.stdout.write(spec.get("out", default_out)); sys.stdout.flush()
    sys.exit(rc)
if cmd == "version":
    print("rclone v" + canned("version").get("v", "1.68.2")); sys.exit(0)
remotes_path = os.path.join(D, "remotes.json")
def remotes():
    return json.load(open(remotes_path)) if os.path.exists(remotes_path) else {}
def encrypted():
    return os.path.exists(cfg) and b"RCLONE_ENCRYPT_V0:" in open(cfg, "rb").read()
if cmds[:3] == ["config", "encryption", "set"]:
    pc = opt("--password-command")
    out = subprocess.run(shlex.split(pc), capture_output=True, text=True).stdout.strip()
    if not out:
        sys.stderr.write("no password\n"); sys.exit(1)
    open(os.path.join(D, "pass"), "w").write(out)
    open(cfg, "w").write("# Encrypted rclone configuration File\n\nRCLONE_ENCRYPT_V0:\nzzz\n")
    sys.exit(0)
# všetko ostatné vyžaduje správne heslo
if encrypted() and os.environ.get("RCLONE_CONFIG_PASS") != open(os.path.join(D, "pass")).read():
    sys.stderr.write("Failed to load config file: bad password\n"); sys.exit(1)
if cmd == "listremotes":
    if canned("listremotes").get("touch"):   # niekto medzitým zmenil konfiguráciu (pridal úložisko)
        open(cfg, "a").write("\n# zmena\n")
    for n, t in remotes().items():
        print(f"{n}: {t}")
    for line in canned("listremotes").get("extra", []):
        print(line)
    sys.exit(0)
if cmds[:2] == ["config", "create"]:
    sys.stderr.write("fake: config create must never be used (secrets would be on argv)\n"); sys.exit(99)
if cmds[:2] == ["config", "delete"]:
    time.sleep(canned("delete").get("sleep", 0))
    r = remotes(); r.pop(cmds[2], None); json.dump(r, open(remotes_path, "w")); sys.exit(0)
if cmd == "rcd":
    import socketserver
    addr = opt("--rc-addr")
    user, pw = os.environ.get("RCLONE_RC_USER", ""), os.environ.get("RCLONE_RC_PASS", "")
    spec = canned("rcd")
    if spec.get("mode") == "die":   # ohlási cudzí port a skončí (obsadí ho niekto iný)
        sys.stderr.write("NOTICE: Serving remote control on http://127.0.0.1:%d/\n" % spec["decoy"]); sys.stderr.flush(); os._exit(0)
    class H(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_POST(self):
            body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
            want = "Basic " + base64.b64encode(f"{user}:{pw}".encode()).decode()
            if not user or self.headers.get("Authorization") != want:
                self.send_response(401); self.send_header("Content-Length", "0"); self.end_headers(); return
            if self.path in ("/config/create", "/config/update"):
                data = json.loads(body)
                open(os.path.join(D, "rc_body.jsonl"), "a").write(json.dumps(data) + "\n")
                opt = data.get("opt", {})
                if opt.get("nonInteractive"):
                    spec = canned("oauth")
                    questions = spec.get("questions", [])
                    def reply(payload):
                        raw = json.dumps(payload).encode()
                        self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(raw)))
                        self.end_headers(); self.wfile.write(raw)
                    ask0 = {"Name": "config_is_local", "Help": "Use web browser?", "Default": True, "DefaultStr": "true", "Type": "bool", "Exclusive": True,
                            "Examples": [{"Value": "true", "Help": "Yes"}, {"Value": "false", "Help": "No"}]}
                    if self.path == "/config/create":
                        r = remotes(); r[data["name"]] = data["type"]; json.dump(r, open(remotes_path, "w"))   # ako skutočný rclone: už v 1. kroku
                        return reply({"State": "s0", "Option": ask0, "Error": "", "Result": ""})
                    step = int(opt["state"][1:])
                    open(os.path.join(D, "answers.jsonl"), "a").write(json.dumps({"step": step, "result": opt.get("result")}) + "\n")
                    if step == 0:
                        sys.stderr.write("2026/01/01 ERROR : Failed to open browser automatically (exec: \"open\": executable file not found in $PATH) - please go to the following link: http://127.0.0.1:53682/auth?state=abc\n")
                        sys.stderr.write("2026/01/01 NOTICE: Also see http://evil.example.com/steal and https://127.0.0.1.evil.example/x\n")
                        sys.stderr.flush()
                        time.sleep(spec.get("sleep", 0))
                    if spec.get("fail_at") == step:
                        return reply({"State": "", "Option": None, "Error": spec.get("error", "access_denied token=SECRET123"), "Result": ""})
                    if step < len(questions):
                        return reply({"State": "s%d" % (step + 1), "Option": questions[step], "Error": "", "Result": ""})
                    return reply({"State": "", "Option": None, "Error": "", "Result": ""})
                r = remotes(); r[data["name"]] = data["type"]; json.dump(r, open(remotes_path, "w"))
            self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", "2"); self.end_headers(); self.wfile.write(b"{}")
    if addr.startswith("unix://"):
        path = addr[len("unix://"):]
        info = os.stat(os.path.dirname(path))
        json.dump({"dir_mode": info.st_mode & 0o777, "dir_uid": info.st_uid, "path": path}, open(os.path.join(D, "rcd_info.json"), "w"))
        class S(socketserver.ThreadingMixIn, socketserver.UnixStreamServer): pass
        S(path, H).serve_forever()
    host, port = addr.rsplit(":", 1)
    server = http.server.ThreadingHTTPServer((host, int(port)), H)
    sys.stderr.write("NOTICE: Serving remote control on http://%s:%d/\n" % (host, server.server_address[1])); sys.stderr.flush()
    server.serve_forever()
if cmd == "lsjson":
    spec = canned("lsjson_stat") if "--stat" in argv else canned("lsjson")
    finish(spec, "[]")
if cmd == "about":
    finish(canned("about"), "{}")
if cmds[:2] == ["backend", "features"]:
    finish(canned("features"), json.dumps({"Hashes": ["md5"]}))
if cmd in ("copy", "copyto"):
    spec = canned("copy")
    for n in range(spec.get("ticks", 1)):
        sys.stderr.write(json.dumps({"level": "notice", "msg": "stats", "stats": {"bytes": 100 * (n + 1), "totalBytes": 1000, "speed": 50.5,
                          "eta": 9, "transfers": 1, "totalTransfers": 2, "transferring": [{"name": "we\x1b[31mird.txt"}]}}) + "\n")
        sys.stderr.flush()
        time.sleep(spec.get("tick", 0))
    for line in spec.get("err", []):
        sys.stderr.write(line + "\n")
    sys.exit(spec.get("rc", 0))
if cmd == "size":
    spec = canned("size")
    open(os.path.join(D, "size_argv.json"), "w").write(json.dumps(argv))
    finish(spec, json.dumps({"count": 1, "bytes": 100, "sizeless": 0}))
if cmd == "check":
    spec = canned("check")
    if "--files-from-raw" in argv:
        open(os.path.join(D, "files_from.txt"), "w").write(open(opt("--files-from-raw")).read())
    finish(spec, "= file.txt\n")
if cmd in ("mkdir", "moveto", "deletefile", "purge"):
    finish(canned("op_" + cmd))
sys.stderr.write("unknown fake command\n"); sys.exit(1)
'''


class Keys:
    def __init__(self, fail_set: bool = False) -> None:
        self.data: dict = {}
        self.fail_set = fail_set

    def get(self, account):
        return self.data.get(account)

    def set(self, account, password):
        if self.fail_set:
            return False
        self.data[account] = password
        return True


RCLONE = "rclone.exe" if sys.platform == "win32" else "rclone"
run_script_fakes(base)


def make_fake(name: str) -> tuple[str, Path]:
    folder = base / name
    (folder / "bin").mkdir(parents=True)
    os.chmod(folder, 0o700)
    os.chmod(folder / "bin", 0o700)
    script = folder / "bin" / RCLONE
    script.write_text(FAKE.replace("__PY__", sys.executable))
    os.chmod(script, 0o755)
    (folder / "fake").mkdir()
    return str(script), folder


def log_of(folder: Path) -> list[dict]:
    return [json.loads(path.read_text()) for path in sorted((folder / "fake" / "log").glob("*.json"))]


def canned(folder: Path, name: str, data: dict) -> None:
    (folder / "fake" / (name + ".json")).write_text(json.dumps(data))


def new_cloud(name: str, **kwargs):
    script, folder = make_fake(name)
    os.environ["FAKE_DIR"] = str(folder / "fake")
    cloud = rc.Cloud(folder / "cloud", kwargs.pop("keys", Keys()), script, test_override=True)
    return cloud, folder


# --- čistá logika -------------------------------------------------------------------------------------------------------
check(all(rc.valid_name(n) for n in ("ab", "my-s3", "Drive_1", "a" * 32)), "mená zdrojov: povolené")
check(not any(rc.valid_name(n) for n in ("a", "", "-ab", "a:b", "a b", "a/b", "a" * 33, "é1", "a\n", None, 5, "..", "a.b")),
      "mená zdrojov: jednopísmenové (disk vo Windowse), s pomlčkou na začiatku, dvojbodkou, medzerou, lomkou, dlhé či cudzie sa odmietnu")
check(rc.remote_spec("my-s3", "a/b/") == "my-s3:a/b" and rc.remote_spec("my-s3", "") == "my-s3:" and rc.remote_spec("my-s3", "/x") == "my-s3:x",
      "remote_spec skladá MENO:cesta bez úvodnej lomky")
for bad in ("../x", "a/../b", "a\nb", "a\0b", "a\x1bb", "x" * 5000, "\u202eevil"):
    try:
        rc.clean_path(bad)
        check(False, f"clean_path odmietne {bad[:12]!r}")
    except rc.CloudError:
        check(True, f"clean_path odmietne {bad[:12]!r}")
try:
    rc.remote_spec("-oProxy", "x")
    check(False, "remote_spec odmietne meno začínajúce pomlčkou")
except rc.CloudError:
    check(True, "remote_spec odmietne meno začínajúce pomlčkou")
for bad in ("rel/path", "-x", "", "a\nb", "x\0"):
    try:
        rc.local_arg(bad)
        check(False, f"local_arg odmietne {bad!r}")
    except rc.CloudError:
        check(True, f"local_arg odmietne {bad!r}")
# Vo Windowse je absolútna len cesta s diskom (C:\\…); cesta bez disku („/tmp/x“) a sieťová sa odmietajú.
drive = "C:" if sys.platform == "win32" else ""
plain, dotted = os.path.normpath(drive + "/tmp/-x:y"), drive + "/a/../b"
check(rc.local_arg(plain) == plain and rc.local_arg(dotted) == os.path.normpath(drive + "/b"), "local_arg: absolútna cesta ostane (aj s „-“ a „:“ vo vnútri)")
if sys.platform == "win32":
    for bad in ("/tmp/x", "\\x", "\\\\server\\share\\x", "//server/share/x", "C:x"):
        try:
            rc.local_arg(bad)
            check(False, f"local_arg vo Windowse odmietne {bad!r}")
        except rc.CloudError:
            check(True, f"local_arg vo Windowse odmietne {bad!r}")

hostile = json.dumps([
    {"Name": "ok.txt", "Size": 5, "IsDir": False, "ModTime": "2026-01-01T00:00:00Z"},
    {"Name": "a/b", "IsDir": False}, {"Name": "..", "IsDir": True}, {"Name": ".", "IsDir": True}, {"Name": "x\ny"}, {"Name": "esc\x1b[2J"},
    {"Name": "bidi\u202egpj.exe"}, {"Name": ""}, {"Name": 5}, "junk", {"Name": "dir", "IsDir": True, "Size": 7}, {"Name": "x" * 2000},
    {"Name": "neg", "Size": -3, "ModTime": "bad\x1b"}, {"Name": "bool", "Size": True, "IsDir": "yes"}])
entries, skipped, truncated = rc.parse_lsjson(hostile)
names = [e["name"] for e in entries]
check(names == ["ok.txt", "dir", "neg", "bool"] and skipped == 10 and not truncated, f"lsjson: nepriateľské mená sa zahodia ({names}, {skipped})")
check(entries[1]["dir"] and entries[1]["size"] == -1 and entries[2]["size"] == -1 and entries[2]["mtime"] == "" and not entries[3]["dir"],
      "lsjson: veľkosť priečinka -1, zlá veľkosť/čas sa neprevezmú, IsDir len pravdivé true")
for bad in ("not json", "{}", "[1,2", ""):
    try:
        rc.parse_lsjson(bad)
        check(False, f"lsjson odmietne {bad!r}")
    except rc.CloudError:
        check(True, f"lsjson odmietne {bad!r}")
check(rc.parse_lsjson(json.dumps([{"Name": f"f{n}"} for n in range(5)]), limit=3)[2] is True, "lsjson: výpis nad limit sa označí ako skrátený")
check(rc.parse_stats_line('{"stats":{"bytes":5,"totalBytes":10,"speed":2.5,"eta":null,"transfers":1,"totalTransfers":2}}')["total"] == 10
      and rc.parse_stats_line("garbage") is None and rc.parse_stats_line('{"msg":"x"}') is None, "štatistiky z JSON logu sa čítajú obranne")
check(rc.parse_stats_line('{"stats":{"bytes":-5,"totalBytes":"x","transferring":[{"name":"a\\u001b[0mb"}]}}')["bytes"] == 0
      and "\x1b" not in rc.parse_stats_line('{"stats":{"transferring":[{"name":"a\\u001b[0mb"}]}}')["current"], "štatistiky: záporné čísla a riadiace znaky v mene sa vyčistia")
check(rc.parse_combined("= a\n= b\n* c\n+ d\n! e\n- f\nrandom") == {"equal": 2, "missing": 1, "differ": 1, "errors": 1, "extra": 1},
      "combined výpis check sa spočíta")
check("hunter2" not in rc.clean_text("password=hunter2 access_token: abc123 Bearer xyz") and "abc123" not in rc.clean_text('"access_token":"abc123"'),
      "clean_text zakryje tajomstvá")
check(rc.clean_text("a\x1b[31mb\nc") == "a [31mb c", "clean_text: riadiace znaky na medzeru")
check(rc.parse_version("rclone v1.68.2\n- os/version: x") == (1, 68, 2) and rc.parse_version("junk") == (), "verzia rclone")

# --- prostredie -------------------------------------------------------------------------------------------------------
os.environ.update({"RCLONE_CONFIG": "/evil/rclone.conf", "RCLONE_NO_CHECK_CERTIFICATE": "true", "RCLONE_CONFIG_PASS": "user-own",
                   "LD_PRELOAD": "/evil.so", "DYLD_INSERT_LIBRARIES": "/evil.dylib", "GODEBUG": "x=1", "HARMLESS_VAR": "1"})
env = rc.child_env({"MINE": "1"})
check(not any(k.upper().startswith(("RCLONE_", "LD_", "DYLD_")) for k in env) and "GODEBUG" not in env and env.get("HARMLESS_VAR") == "1" and env["MINE"] == "1",
      "child_env: RCLONE_*, LD_*, DYLD_* a GODEBUG sa zahodia, ostatné ostane")
for _name in ("LD_PRELOAD", "DYLD_INSERT_LIBRARIES"):
    del os.environ[_name]   # bez ochrany SIP (stroje GitHubu) by neexistujúca knižnica zhodila aj lsof a sleep v ďalších skúškach

# --- nájdenie rclone -----------------------------------------------------------------------------------------------------
# Skutočný rclone nainštalovaný na tomto počítači (napr. /opt/homebrew/bin) nesmie ovplyvniť hľadanie: do konca testov s napodobeninou
# sa berú len programy z priečinka testov; pred časťou so skutočným rclone sa pravidlo vráti.
real_usable = rc._usable
rc._usable = lambda candidate, *rest, **named: (os.path.abspath(str(candidate)).startswith(os.path.abspath(str(base)) + os.sep)
                                                and real_usable(candidate, *rest, **named))
script, folder = make_fake("find")
check(rc.find_rclone(str(folder / "bin")) == script, "find_rclone: nájde program v absolútnej položke PATH")
check(rc.find_rclone("relative/bin:") != "relative/bin/rclone", "find_rclone: relatívna položka PATH sa preskočí")
if sys.platform != "win32":
    open_dir = base / "open-bin"
    open_dir.mkdir()
    shutil.copy(script, open_dir / "rclone")
    os.chmod(open_dir, 0o777)
    check(rc.find_rclone(str(open_dir)) in (None, ) or not rc.find_rclone(str(open_dir)).startswith(str(open_dir)),
          "find_rclone: priečinok zapisovateľný pre všetkých sa preskočí")
else:
    print("preskočené: rclone v priečinku zapisovateľnom pre všetkých (Windows nemá POSIX práva súborov) (len POSIX)")
cloud, folder = new_cloud("version")
canned(folder, "version", {"v": "1.50.0"})
try:
    cloud.check_version()
    check(False, "príliš starý rclone sa odmietne")
except rc.CloudError as problem:
    check("1.50.0" in str(problem), "príliš starý rclone sa odmietne s verziou v texte")
info = cloud.info()
check(info["found"] and info["too_old"] and info["version"] == "1.50.0", "info: starý rclone je označený")
canned(folder, "version", {"v": "1.68.2"})
check(cloud.check_version() == (1, 68, 2), "dosť nový rclone prejde")
missing = rc.Cloud(base / "none", Keys(), None)
saved_path = os.environ.get("PATH", "")
os.environ["PATH"] = str(base / "empty-path")
try:
    check(missing.info()["found"] is False or rc.find_rclone() is not None, "bez rclone info hlási nenájdený")
finally:
    os.environ["PATH"] = saved_path

# --- konfigurácia, heslo, práva ---------------------------------------------------------------------------------------
cloud, folder = new_cloud("config")
keys = cloud.keystore
cloud.ensure_config()
check(cloud.config_state() == "encrypted", "konfigurácia je zašifrovaná")
if sys.platform != "win32":
    check(stat.S_IMODE(os.stat(cloud.config).st_mode) == 0o600 and stat.S_IMODE(os.stat(cloud.dir).st_mode) == 0o700, "konfigurácia 0600 v priečinku 0700")
else:
    print("preskočené: práva 0600/0700 konfigurácie (Windows nemá POSIX práva súborov) (len POSIX)")
password = keys.data.get(rc.ACCOUNT)
check(bool(password) and len(password) >= 40, "náhodné heslo je v kľúčenke")
logged = log_of(folder)
check(all(password not in json.dumps(entry["argv"]) for entry in logged), "heslo ku konfigurácii nie je v žiadnom argumente")
setup = [e for e in logged if "encryption" in e["argv"]][0]
check(setup["env"].get("RSC_CLOUD_PW") == password and "--password-command" in setup["argv"], "heslo sa nastavuje cez --password-command a prostredie potomka")
check((folder / "fake" / "pass").read_text() == password, "rclone dostal presne to heslo")
if sys.platform != "win32":
    os.chmod(cloud.config, 0o644)
    cloud.fix_permissions()
    check(stat.S_IMODE(os.stat(cloud.config).st_mode) == 0o600, "fix_permissions vráti 0600")
    os.chmod(cloud.dir, 0o755)
    cloud._ready = False
    cloud.ensure_config()
    check(stat.S_IMODE(os.stat(cloud.dir).st_mode) == 0o700, "priečinok s konfiguráciou sa vráti na 0700")
    link_parent = base / "linkcase"
    link_parent.mkdir()
    (link_parent / "real").mkdir()
    os.symlink(link_parent / "real", link_parent / "cloud")
    try:
        rc.private_dir(link_parent / "cloud")
        check(False, "priečinok, ktorý je odkaz, sa odmietne")
    except rc.CloudError:
        check(True, "priečinok, ktorý je odkaz, sa odmietne")
else:
    print("preskočené: oprava práv a priečinok, ktorý je odkaz (Windows nemá POSIX práva súborov) (len POSIX)")
bad_keys = Keys(fail_set=True)
cloud2, folder2 = new_cloud("nokeys", keys=bad_keys)
try:
    cloud2.ensure_config()
    check(False, "bez kľúčenky sa cloud nepoužije")
except rc.CloudError:
    check(not cloud2.config.exists() or cloud2.config_state() != "plain", "bez kľúčenky sa cloud nepoužije a neostane nešifrovaný súbor")
cloud3, folder3 = new_cloud("lostkey")
cloud3.ensure_config()
cloud3.keystore.data.clear()
cloud3._password = None
cloud3._ready = False
try:
    cloud3.remotes()
    check(False, "stratené heslo nevytvorí potichu nové")
except rc.CloudError as problem:
    check(str(cloud3.config) in str(problem) and not cloud3.keystore.data, "stratené heslo: chyba s cestou, nové heslo sa nevytvorí")
# šifrovanie zlyhá (rclone nevytvorí šifrovaný súbor) -> nepoužije sa
cloud4, folder4 = new_cloud("noenc")
(folder4 / "bin" / RCLONE).write_text((folder4 / "bin" / RCLONE).read_text().replace("RCLONE_ENCRYPT_V0:", "PLAIN:"))
try:
    cloud4.ensure_config()
    check(False, "nešifrovaná konfigurácia sa nepoužije")
except rc.CloudError:
    check(not cloud4.config.exists(), "ak sa šifrovanie nepodarí, cloud sa nepoužije a súbor sa zmaže")

# --- zoznamy a argumenty ---------------------------------------------------------------------------------------------------
cloud, folder = new_cloud("ops")
(folder / "fake" / "remotes.json").write_text(json.dumps({"mys3": "s3", "od": "onedrive", "bad name": "s3", "-evil": "s3", "x": "s3"}))
canned(folder, "listremotes", {"extra": ["weird\x1b[31m: s3", "ok_remote:   drive", "no colon here", "evil/x: s3"]})
remotes = cloud.remotes()
check(sorted(r["name"] for r in remotes) == ["mys3", "od", "ok_remote"] and {r["name"]: r["service"] for r in remotes}["od"] == "onedrive"
      and {r["name"]: r["service"] for r in remotes}["ok_remote"] == "drive", f"listremotes: len platné mená ({[r['name'] for r in remotes]})")
canned(folder, "lsjson", {"out": hostile})
listing = cloud.list_dir("mys3", "a/b")
check([e["name"] for e in listing["entries"]] == ["ok.txt", "dir", "neg", "bool"] and listing["skipped"] == 10, "list_dir zahodí nepriateľské mená")
last = log_of(folder)[-1]["argv"]
check(last[-3:] == ["--no-mimetype", "--", "mys3:a/b"] or last[-2:] == ["--", "mys3:a/b"], f"lsjson: „--“ pred cestou ({last[-4:]})")
try:
    cloud.list_dir("mys3", "../etc")
    check(False, "cesta s .. sa odmietne")
except rc.CloudError:
    check(True, "cesta s .. sa odmietne")
try:
    cloud.list_dir("a:b", "x")
    check(False, "zlé meno zdroja sa odmietne")
except rc.CloudError:
    check(True, "zlé meno zdroja sa odmietne")
canned(folder, "lsjson", {"rc": 1, "err": ["ERROR : something password=hunter2 failed\x1b[31m"]})
try:
    cloud.list_dir("mys3", "")
    check(False, "chyba rclone sa prejaví")
except rc.CloudError as problem:
    check("hunter2" not in str(problem) and "\x1b" not in str(problem), f"chyba rclone: bez tajomstva a riadiacich znakov ({problem})")
canned(folder, "lsjson", {"out": "[]"})
cloud.mkdir("mys3", "bucket/new")
try:
    cloud.mkdir("mys3", "")
    check(False, "mkdir v koreni sa odmietne")
except rc.CloudError:
    check(True, "mkdir v koreni sa odmietne")
for refused in (lambda: cloud.delete("mys3", "", True), lambda: cloud.rename("mys3", "", "x")):
    try:
        refused()
        check(False, "zmazanie/premenovanie koreňa sa odmietne")
    except rc.CloudError:
        check(True, "zmazanie/premenovanie koreňa sa odmietne")
try:
    cloud.rename("mys3", "a/b.txt", "x/y")
    check(False, "nové meno s lomkou sa odmietne")
except rc.CloudError:
    check(True, "nové meno s lomkou sa odmietne")
canned(folder, "lsjson", {"out": json.dumps([{"Name": "exists.txt", "IsDir": False, "Size": 1}])})
try:
    cloud.rename("mys3", "a/b.txt", "exists.txt")
    check(False, "premenovanie na existujúce meno sa odmietne")
except rc.CloudError:
    check(not any(e["argv"] and "moveto" in e["argv"] for e in log_of(folder)), "premenovanie na existujúce meno sa odmietne bez spustenia moveto")
canned(folder, "lsjson", {"out": "[]"})
cloud.rename("mys3", "a/b.txt", "c.txt")
move = [e["argv"] for e in log_of(folder) if "moveto" in e["argv"]][-1]
check(move[-3:] == ["--", "mys3:a/b.txt", "mys3:a/c.txt"], f"moveto: {move[-3:]}")
cloud.delete("mys3", "a/b.txt", False)
cloud.delete("mys3", "a/dir", True)
cmds = [e["argv"] for e in log_of(folder)]
check(any("deletefile" in a and a[-2:] == ["--", "mys3:a/b.txt"] for a in cmds) and any("purge" in a and a[-2:] == ["--", "mys3:a/dir"] for a in cmds),
      "mazanie: deletefile pre súbor, purge pre priečinok, „--“ pred cestou")
canned(folder, "about", {"out": json.dumps({"total": 100, "used": 40, "free": 60, "other": "x"})})
check(cloud.about("mys3") == {"total": 100, "used": 40, "free": 60}, "about")
canned(folder, "about", {"rc": 1, "err": ["NOTICE: Failed to about: about command not supported by this backend: doesn't support about"]})
check(cloud.about("mys3") is None, "about: služba bez podpory = None")

all_argv = [e["argv"] for e in log_of(folder)]
check(all("--no-check-certificate" not in a and "--auto-confirm" not in a for a in all_argv), "žiaden príkaz nemá --no-check-certificate ani --auto-confirm")
check(all("--ask-password=false" in a and "--config" in a for a in all_argv if "version" not in a), "každý príkaz má --config a --ask-password=false")
# premenné RSC_* z prostredia testu (napr. RSC_TOOLS_DIR vo Windowse) potomok len zdedil
inherited = {k for k in os.environ if k.upper().startswith("RSC_")} - {"RSC_CLOUD_PW"}
check(all(set(e["env"]) - inherited <= {"RCLONE_CONFIG_PASS", "RSC_CLOUD_PW", "RCLONE_RC_PASS", "RCLONE_RC_USER"} for e in log_of(folder)),
      f"potomok dostal z RCLONE_* len naše premenné ({sorted({k for e in log_of(folder) for k in e['env']})})")
check(all(e["cwd"] == "/" for e in log_of(folder)) if sys.platform != "win32" else True, "potomok beží v neutrálnom priečinku")

# --- zakladanie zdrojov ---------------------------------------------------------------------------------------------------
cloud, folder = new_cloud("add")
cloud.add_s3("mys3", "Minio", "AKIAEXAMPLE", "SecretKey/with+chars=", "http://127.0.0.1:9000", "eu-1")
entries_log = log_of(folder)
check(not any("SecretKey" in json.dumps(e["argv"]) or "AKIAEXAMPLE" in json.dumps(e["argv"]) for e in entries_log), "S3: kľúče nie sú v žiadnom argumente")
body = json.loads((folder / "fake" / "rc_body.jsonl").read_text().splitlines()[0])
check(body["name"] == "mys3" and body["type"] == "s3" and body["parameters"]["secret_access_key"] == "SecretKey/with+chars="
      and body["parameters"]["provider"] == "Minio" and body["opt"]["obscure"] is False, "S3: tajný kľúč ide v tele JSON do rcd")
rcd = [e for e in entries_log if "rcd" in e["argv"]][0]
rc_argv = json.dumps(rcd["argv"])
check(rcd["env"].get("RCLONE_RC_PASS") and rcd["env"]["RCLONE_RC_PASS"] not in rc_argv and rcd["env"].get("RCLONE_RC_USER") not in rc_argv
      and "--rc-addr" in rcd["argv"] and "--rc-pass" not in rc_argv
      and (rcd["argv"][rcd["argv"].index("--rc-addr") + 1] == "127.0.0.1:0" if sys.platform == "win32"
           else rcd["argv"][rcd["argv"].index("--rc-addr") + 1].startswith("unix://")),
      "rcd: unix socket, na Windowse port na 127.0.0.1 vybraný rclone; prihlásenie len v prostredí potomka")
if sys.platform == "win32":
    print("preskočené: práva a vlastník socketu rcd (Windows nemá unix socket ani práva 0700; rcd počúva na 127.0.0.1)")
else:
    info = json.loads((folder / "fake" / "rcd_info.json").read_text())
    check(info["dir_mode"] == 0o700 and info["dir_uid"] == os.getuid() and not os.path.exists(info["path"]) and not os.path.exists(os.path.dirname(info["path"])),
          "rcd: socket je v súkromnom priečinku 0700, po skončení sa priečinok zmaže")
check(cloud.exists("mys3"), "S3 zdroj sa objaví v zozname")
for kwargs in ({"provider": "Evil"}, {"access_key": "a b"}, {"secret_key": "x\ny"}, {"endpoint": "http://a b"}, {"endpoint": "file:///etc"}, {"region": "x;y"}):
    args = {"name": "t3", "provider": "Minio", "access_key": "AK", "secret_key": "SK", "endpoint": "", "region": ""}
    args.update(kwargs)
    try:
        cloud.add_s3(args["name"], args["provider"], args["access_key"], args["secret_key"], args["endpoint"], args["region"])
        check(False, f"S3 odmietne {kwargs}")
    except rc.CloudError:
        check(True, f"S3 odmietne {kwargs}")
try:
    cloud.add_s3("mys3", "Minio", "AK", "SK")
    check(False, "existujúce meno sa neprepíše")
except rc.CloudError:
    check(True, "existujúce meno sa neprepíše")
urls: list[str] = []
(folder / "fake" / "rc_body.jsonl").write_text("")
cloud.add_oauth("od", "onedrive", on_url=urls.append)
bodies = [json.loads(l) for l in (folder / "fake" / "rc_body.jsonl").read_text().splitlines()]
check(urls == ["http://127.0.0.1:53682/auth?state=abc"], f"OAuth: odkaz na prihlásenie sa zachytí a cudzí odkazy v logu rclone sa ignorujú ({urls})")
check(bodies[0]["type"] == "onedrive" and bodies[0]["opt"].get("nonInteractive") is True and bodies[1]["opt"]["continue"] is True
      and bodies[1]["opt"]["state"] == "s0" and bodies[1]["opt"]["result"] == "true", "OAuth: neinteraktívny stavový automat, `config_is_local` sa odpovie samo")
check(not any("config" in e["argv"] and "create" in e["argv"] for e in log_of(folder)), "OAuth: žiadny `rclone config create` (nič cez argumenty)")
rcd_path = [e for e in log_of(folder) if "rcd" in e["argv"]][-1]["path"]
check(rcd_path == "/nonexistent-rsc" or sys.platform == "win32", "OAuth: rcd nemá PATH, takže rclone sám prehliadač neotvorí (otvára ho volajúci)")
check(rc.local_auth_url("http://127.0.0.1:53682/auth?state=abc") and rc.local_auth_url("http://localhost:53682/auth?x") and not rc.local_auth_url("http://localhost:53682/")
      and not any(rc.local_auth_url(u) for u in ("http://127.0.0.1.evil.example/x", "https://evil.example/", "http://127.0.0.1:53682", "file:///etc/passwd",
                                                   "http://127.0.0.1:1/a\nb", "javascript:alert(1)", "http://user@127.0.0.1/x", 5, None)),
      "local_auth_url: len localhost/127.0.0.1")
# client_id a client_secret idú cez rcd, nie cez argumenty
cloud.add_oauth("gd", "drive", client_id="123-abc.apps.googleusercontent.com", client_secret="GOCSPX-abc_DEF")
body = [json.loads(l) for l in (folder / "fake" / "rc_body.jsonl").read_text().splitlines() if '"gd"' in l][0]
all_args = json.dumps([e["argv"] for e in log_of(folder)])
check(body["parameters"]["client_id"] == "123-abc.apps.googleusercontent.com" and body["parameters"]["client_secret"] == "GOCSPX-abc_DEF"
      and body["parameters"]["scope"] == "drive" and "GOCSPX" not in all_args and "123-abc" not in all_args,
      "Google Drive: client_id a client_secret idú v tele pre rcd, v argumentoch nie sú")
for bad in ("a b", "x;rm", "a\nb", "$(x)", "x" * 400):
    try:
        cloud.add_oauth("gd2", "drive", client_id=bad)
        check(False, f"client_id {bad[:8]!r} sa odmietne")
    except rc.CloudError:
        check(True, f"client_id {bad[:8]!r} sa odmietne")
# spoločný kľúč rclone: na jedinú otázku `config_shared_client_id` sa pri Drive bez client_id odpovie „true“ samo
SHARED = {"Name": "config_shared_client_id", "Help": "Continue using the shared client_id anyway?", "Default": False, "DefaultStr": "false",
          "Type": "bool", "Exclusive": True, "Examples": [{"Value": "true", "Help": "Yes"}, {"Value": "false", "Help": "No"}]}
OTHER = {"Name": "config_change_team_drive", "Help": "Shared Drive?", "Default": False, "DefaultStr": "false", "Type": "bool",
         "Exclusive": True, "Examples": SHARED["Examples"]}


def oauth_run(name: str, service: str, spec: dict, **kwargs) -> tuple[list, list, str]:
    """Jedno pridanie proti falošnému rcd: (otázky do okna, odpovede poslané rclone, text chyby)."""
    canned(folder, "oauth", spec)
    (folder / "fake" / "answers.jsonl").write_text("")
    seen: list[str] = []
    error = ""
    try:
        cloud.add_oauth(name, service, ask=lambda q: (seen.append(q["name"]), "false")[1], **kwargs)
    except rc.CloudError as problem:
        error = str(problem)
    return seen, [json.loads(l)["result"] for l in (folder / "fake" / "answers.jsonl").read_text().splitlines()], error


HINT = "vlastným kľúčom"
seen, sent, error = oauth_run("sk1", "drive", {"questions": [SHARED, OTHER]})
check(seen == ["config_change_team_drive"] and sent == ["true", "true", "false"] and not error and cloud.exists("sk1"),
      f"Drive bez client_id: otázka o spoločnom kľúči sa zodpovie „true“ sama, iná ide do okna ({seen}, {sent}, {error})")
seen, sent, error = oauth_run("sk2", "drive", {"questions": [OTHER]})
check(seen == ["config_change_team_drive"] and sent == ["true", "false"] and not error, "Drive: rclone bez otázky o spoločnom kľúči funguje tiež")
seen, sent, error = oauth_run("sk3", "drive", {"questions": [SHARED]}, client_id="123-abc", client_secret="GOCSPX-x")
check(seen == ["config_shared_client_id"] and sent == ["true", "false"], f"Drive s vlastným client_id: na otázku sa samo neodpovedá ({seen}, {sent})")
seen, sent, error = oauth_run("sk4", "onedrive", {"questions": [SHARED]})
check(seen == ["config_shared_client_id"] and sent == ["true", "false"], "iná služba: na otázku sa samo neodpovedá")
seen, sent, error = oauth_run("sk5", "drive", {"fail_at": 0})
check(HINT in error and "SECRET123" not in error and not cloud.exists("sk5"), f"Drive so spoločným kľúčom: chyba prihlásenia ukáže na vlastný kľúč ({error})")
for n, said in enumerate(("failed to start auth webserver: listen tcp 127.0.0.1:53682: bind: address already in use",
                          "oauth2: cannot fetch token: Post \"https://oauth2.googleapis.com/token\": dial tcp: lookup oauth2.googleapis.com: no such host",
                          "context deadline exceeded while awaiting auth error", "net/http: timeout awaiting response headers: failed to get token",
                          "failed to get token: x509: certificate signed by unknown authority", "boom")):
    seen, sent, error = oauth_run(f"nk{n}", "drive", {"fail_at": 0, "error": said})
    check(error and HINT not in error, f"spoločný kľúč: chyba, ktorá nie je odmietnutím, ho neobviňuje ({error})")
    if n == 0:
        check("53682" in error and "iný program" in error, f"obsadený port má zrozumiteľnú vetu ({error})")
seen, sent, error = oauth_run("sk6", "drive", {"fail_at": 0}, client_id="123-abc", client_secret="GOCSPX-x")
check(error and HINT not in error, f"Drive s vlastným kľúčom: chyba bez dodatku o spoločnom kľúči ({error})")
seen, sent, error = oauth_run("sk7", "dropbox", {"fail_at": 0})
check(error and HINT not in error, "Dropbox: chyba bez dodatku o spoločnom kľúči")
canned(folder, "oauth", {})
# krátky zoznam úložísk pre ponuku priečinkov: po výpise, pridaní a odstránení; len meno a typ
cloud.add_s3("menu1", "Minio", "AKIAMENU", "SECRETMENU")
cache = Path(cloud.dir) / rc.STORAGES_CACHE
check("menu1" in [r["name"] for r in rc.cached_storages(cloud.dir)] and b"SECRETMENU" not in cache.read_bytes() and b"AKIAMENU" not in cache.read_bytes(),
      "zoznam pre ponuku: po pridaní obsahuje nové úložisko a žiadne tajomstvo")
check(sys.platform == "win32" or stat.S_IMODE(cache.stat().st_mode) == 0o600, "zoznam pre ponuku: práva 0600")
cloud.remove("menu1")
check("menu1" not in [r["name"] for r in rc.cached_storages(cloud.dir)], "zoznam pre ponuku: po odstránení zmizne")
calls_before = len(log_of(folder))
rc.cached_storages(cloud.dir)
check(len(log_of(folder)) == calls_before, "zoznam pre ponuku: čítanie nespúšťa rclone")
cache.write_text(json.dumps([{"name": "gone", "type": "s3"}, {"name": "../x", "type": "s3"}, 5, {"name": "ok_x", "type": 7}]))
check(rc.cached_storages(cloud.dir) == [{"name": "gone", "type": "s3", "service": "s3"}], "zoznam pre ponuku: nepriateľské položky sa zahodia")
canned(folder, "lsjson", {"rc": 1, "err": ["didn't find section in config file"]})
try:
    cloud.list_dir("gone", "")
    check(False, "odstránené úložisko hlási chybu")
except rc.CloudError as problem:
    check("neexistuje" in str(problem) and "gone" not in [r["name"] for r in rc.cached_storages(cloud.dir)],
          f"odstránené úložisko: jasná chyba a zmizne zo zoznamu ({problem})")
canned(folder, "lsjson", {})
for text in ("{zle", "\xff"):
    cache.write_bytes(text.encode("latin-1"))
    check(rc.cached_storages(cloud.dir) == [], "zoznam pre ponuku: poškodený súbor je prázdny zoznam")
cloud.remotes()
# ďalšie otázky (výber disku)
canned(folder, "oauth", {"questions": [
    {"Name": "config_type", "Help": "Type of connection\x1b[31m", "Default": "onedrive", "DefaultStr": "onedrive", "Type": "string", "Exclusive": True,
     "Examples": [{"Value": "onedrive", "Help": "OneDrive Personal or Business"}, {"Value": "sharepoint", "Help": "Sharepoint site"}]},
    {"Name": "config_driveid", "Help": "Select drive", "Type": "string", "Exclusive": False, "DefaultStr": "", "Examples": []}]})
asked: list[dict] = []
(folder / "fake" / "answers.jsonl").write_text("")
cloud.add_oauth("od2", "onedrive", ask=lambda q: (asked.append(q), {"config_type": "sharepoint", "config_driveid": "b!abc123"}[q["name"]])[1])
answers = [json.loads(l) for l in (folder / "fake" / "answers.jsonl").read_text().splitlines()]
check([q["name"] for q in asked] == ["config_type", "config_driveid"] and asked[0]["exclusive"] and [o["value"] for o in asked[0]["options"]] == ["onedrive", "sharepoint"]
      and "\x1b" not in asked[0]["text"] and asked[0]["default"] == "onedrive", f"OAuth: otázky rclone sa predložia očistené ({[q['name'] for q in asked]})")
check([a["result"] for a in answers] == ["true", "sharepoint", "b!abc123"] and cloud.exists("od2"), f"OAuth: odpovede sa vrátia do stavového automatu ({answers})")
try:
    cloud.add_oauth("od3", "onedrive", ask=lambda q: "evil-not-in-list")
    check(False, "odpoveď mimo výberu sa odmietne")
except rc.CloudError:
    check(not cloud.exists("od3"), "OAuth: odpoveď mimo výberu (exclusive) sa odmietne a zdroj nezostane")
try:
    cloud.add_oauth("od4", "onedrive", ask=lambda q: None)
    check(False, "zrušenie otázky zruší prihlásenie")
except rc.Cancelled:
    check(not cloud.exists("od4"), "OAuth: zrušenie na otázke nezanechá polovičný zdroj")
try:
    cloud.add_oauth("od5", "onedrive", ask=lambda q: "x\ny")
    check(False, "odpoveď s riadiacim znakom sa odmietne")
except rc.CloudError:
    check(not cloud.exists("od5"), "OAuth: odpoveď s riadiacim znakom sa odmietne")
check(cloud.add_oauth("od6", "onedrive") is None and cloud.exists("od6"), "OAuth: bez `ask` sa berie predvolená odpoveď")
canned(folder, "oauth", {"fail_at": 0})
try:
    cloud.add_oauth("dbx", "dropbox")
    check(False, "chyba rclone pri prihlásení sa prejaví")
except rc.CloudError as problem:
    check("SECRET123" not in str(problem) and not cloud.exists("dbx"), f"OAuth: chyba rclone: bez tajomstva a zdroj nezostane ({problem})")
# zrušenie počas čakania na prehliadač
canned(folder, "oauth", {"sleep": 30})
cancel = threading.Event()
box: dict = {}


def oauth_worker() -> None:
    try:
        cloud.add_oauth("slow", "dropbox", on_url=urls.append, cancel=cancel)
        box["r"] = "done"
    except rc.Cancelled:
        box["r"] = "cancelled"
    except rc.CloudError as problem:
        box["r"] = f"error {problem}"


runner = threading.Thread(target=oauth_worker)
began = time.monotonic()
runner.start()
time.sleep(1.5)
check(cloud.exists("slow"), "OAuth: počas čakania je zdroj už zapísaný (ako pri skutočnom rclone)")
cancel.set()
runner.join(20)
check(box.get("r") == "cancelled" and time.monotonic() - began < 15 and not cloud.exists("slow"), f"OAuth: zrušenie preruší čakanie a zmaže polovičný zdroj ({box})")
time.sleep(0.3)
canned(folder, "oauth", {})
try:
    cloud.add_oauth("xx", "s3")
    check(False, "S3 nejde cez OAuth")
except rc.CloudError:
    check(True, "S3 nejde cez OAuth")
cloud.add_login("pd", "protondrive", "me@proton.example", "pw-with space", "123456")
body = json.loads((folder / "fake" / "rc_body.jsonl").read_text().splitlines()[-1])
check(body["type"] == "protondrive" and body["opt"]["obscure"] is True and body["parameters"]["2fa"] == "123456"
      and "pw-with space" not in json.dumps([e["argv"] for e in log_of(folder)]), "Proton Drive: heslo cez rcd s obscure, nie v argumentoch")
check({r["name"] for r in cloud.remotes()} >= {"mys3", "od", "pd"}, "zdroje v zozname")
cloud.remove("od")
check(not cloud.exists("od"), "remove odstráni zdroj")
check(rc.SERVICES["protondrive"]["experimental"] and not rc.SERVICES["s3"]["experimental"] and list(rc.SERVICES)[:5] == ["s3", "onedrive", "dropbox", "drive", "protondrive"],
      "služby v dohodnutom poradí, Proton Drive je experimentálny")

# --- rcd: obsadený port, cudzí poslucháč, TCP záloha ---------------------------------------------------------------------
import http.server  # noqa: E402
import socketserver  # noqa: E402


class Decoy(http.server.BaseHTTPRequestHandler):
    """Cudzí poslucháč: na požiadavku s prihlásením odpovie 200, bez prihlásenia 401 (najhorší prípad) a zapíše všetko, čo dostal."""
    received: list = []

    def log_message(self, *a):
        pass

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
        Decoy.received.append((self.path, dict(self.headers), body))
        self.send_response(200 if self.headers.get("Authorization") else 401)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"{}")


decoy = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Decoy)
threading.Thread(target=decoy.serve_forever, daemon=True).start()
cloud, folder = new_cloud("squat")
canned(folder, "rcd", {"mode": "die", "decoy": decoy.server_address[1]})
try:
    cloud.rc_create("sq", "s3", {"secret_access_key": "TOPSECRET-VALUE"}, use_tcp=True)
    check(False, "rcd, ktorý skončil a ohlásil cudzí port, sa odmietne")
except rc.CloudError:
    check(True, "rcd, ktorý skončil a ohlásil cudzí port, sa odmietne")
check(not any(b"TOPSECRET" in body for _p, _h, body in Decoy.received) and not any(p == "/config/create" for p, _h, _b in Decoy.received),
      f"cudzí poslucháč na ohlásenom porte nedostal tajomstvo (dostal {len(Decoy.received)} požiadaviek)")
Decoy.received.clear()
canned(folder, "rcd", {})
cloud.rc_create("tcp1", "s3", {"secret_access_key": "TOPSECRET-VALUE"}, use_tcp=True)
rcd_calls = [e for e in log_of(folder) if "rcd" in e["argv"]]
tcp_arg = rcd_calls[-1]["argv"][rcd_calls[-1]["argv"].index("--rc-addr") + 1]
check(tcp_arg == "127.0.0.1:0" and cloud.exists("tcp1") and not Decoy.received, f"TCP záloha: port 0 (vyberie ho rclone), nič nešlo cudziemu poslucháčovi ({tcp_arg})")
check(all("TOPSECRET" not in json.dumps(e["argv"]) for e in log_of(folder)), "TCP záloha: tajomstvo nie je v argumentoch")
# rozhranie, ktoré neodmieta požiadavky bez prihlásenia, nedostane tajomstvo
class OpenServer(http.server.BaseHTTPRequestHandler):
    seen: list = []

    def log_message(self, *a):
        pass

    def do_POST(self):
        OpenServer.seen.append(self.rfile.read(int(self.headers.get("Content-Length", 0))))
        self.send_response(200)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"{}")


open_server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), OpenServer)
threading.Thread(target=open_server.serve_forever, daemon=True).start()
canned(folder, "rcd", {"mode": "open", "decoy": open_server.server_address[1]})
fake_text = (folder / "bin" / RCLONE).read_text().replace('if spec.get("mode") == "die":', 'if spec.get("mode") in ("die", "open"):').replace(
    "os._exit(0)", 'time.sleep(5 if spec.get("mode") == "open" else 0); os._exit(0)')
(folder / "bin" / RCLONE).write_text(fake_text)
try:
    cloud.rc_create("op", "s3", {"secret_access_key": "TOPSECRET-VALUE"}, use_tcp=True)
    check(False, "rozhranie bez povinného prihlásenia sa odmietne")
except rc.CloudError:
    check(not any(b"TOPSECRET" in b for b in OpenServer.seen), "rozhranie, ktoré neodmieta požiadavky bez prihlásenia, nedostane tajomstvo")
decoy.shutdown()
open_server.shutdown()

# --- nájdenie rclone: podhodený program a voľné práva ------------------------------------------------------------------------
if sys.platform == "win32":
    print("preskočené: nájdenie rclone podľa práv, skupín a odkazov (POSIX práva; vo Windowse sa overujú ACL v toolupdates_selftest.py)")
else:
    me = os.getuid()
    good = base / "trust" / "good"
    good.mkdir(parents=True)
    for folder_ in (base / "trust", good):
        os.chmod(folder_, 0o755)
    binary = good / "rclone"
    shutil.copy(script, binary)
    os.chmod(binary, 0o755)
    check(rc._usable(str(binary)), "rclone v bežnom priečinku patriacom mne sa prijme")
    check(not rc._usable(str(binary), uid=me + 1234), "súbor a priečinok niekoho iného (nie root, nie ja) sa odmietnu")
    os.chmod(binary, 0o775)
    check(not rc._usable(str(binary)), "súbor zapisovateľný pre skupinu sa odmietne (aj keď je môj)")
    os.chmod(binary, 0o757)
    check(not rc._usable(str(binary)), "súbor zapisovateľný pre všetkých sa odmietne")
    os.chmod(binary, 0o755)
    for mode, what in ((0o777, "pre všetkých"), (0o1777, "pre všetkých so sticky bitom"), (0o775, "pre skupinu (priečinok mám ja, nie root)")):
        os.chmod(good, mode)
        check(not rc._usable(str(binary)) and rc.find_rclone(str(good)) is None, f"priečinok zapisovateľný {what} sa odmietne")
    os.chmod(good, 0o755)
    # macOS, bežný Homebrew na Apple Silicon: priečinok ja:admin 775 (členovia admin sú správcovia) sa prijme; iná skupina nie
    if sys.platform == "darwin" and rc.ADMIN_GID in os.getgroups():
        before = os.stat(good).st_gid
        other = next((g for g in os.getgroups() if g not in (rc.ADMIN_GID, 0)), None)
        os.chown(good, -1, rc.ADMIN_GID)
        os.chmod(good, 0o775)
        check(rc._usable(str(binary)), "macOS: môj priečinok skupiny admin so zápisom pre skupinu (Homebrew) sa prijme")
        if other is not None:
            os.chown(good, -1, other)
            check(not rc._usable(str(binary)), "macOS: môj priečinok inej skupiny so zápisom pre skupinu sa odmietne")
        os.chown(good, -1, before)
        os.chmod(good, 0o755)
    # odkaz v voľnom priečinku na dobrý program: odkaz sa dá vymeniť, preto sa odmietne
    loose = base / "trust" / "loose"
    loose.mkdir()
    os.chmod(loose, 0o755)    # mkdir dedí umask; na stroji s umask 002 by bol priečinok zapisovateľný pre skupinu a odmietol by sa právom
    os.symlink(binary, loose / "rclone")
    check(rc._usable(str(loose / "rclone")), "odkaz v bežnom priečinku na dobrý program sa prijme")
    os.chmod(loose, 0o1777)
    check(not rc._usable(str(loose / "rclone")), "odkaz vo voľnom priečinku sa odmietne, hoci cieľ je dobrý")
    os.chmod(loose, 0o755)
    # odkaz na zlý (zapisovateľný) cieľ
    bad_target = base / "trust" / "bad"
    bad_target.mkdir()
    os.chmod(bad_target, 0o755)
    shutil.copy(script, bad_target / "rclone")
    os.chmod(bad_target / "rclone", 0o777)
    os.symlink(bad_target / "rclone", loose / "evil")
    check(not rc._usable(str(loose / "evil")), "odkaz na súbor zapisovateľný pre všetkých sa odmietne")
    check(rc.find_rclone(str(good)) == str(binary), "find_rclone nájde dobrý program")

# --- kopírovanie, pokrok, overenie, zrušenie ----------------------------------------------------------------------------------
cloud, folder = new_cloud("copy")
cloud.add_s3("mys3", "Minio", "AK", "SK")
work = base / "work"
work.mkdir()
if sys.platform == "win32":
    print("preskočené: miestny súbor s dvojbodkou v názve (NTFS ho nedovolí; dvojbodka v ceste v cloude sa overuje vyššie)")
for hostile_name in ("-rf", "plain.txt", "sp ace.txt") + (() if sys.platform == "win32" else ("a:b.txt",)):
    (work / hostile_name).write_text("x")
canned(folder, "copy", {"ticks": 3})
events: list[dict] = []
os.chdir(work)
result = cloud.copy("up", str(work / "-rf"), "mys3", "bucket/in", on_progress=events.append)
os.chdir("/")
cp = [e["argv"] for e in log_of(folder) if "copyto" in e["argv"]][-1]
check(cp[-3:] == ["--", str(work / "-rf"), "mys3:bucket/in/-rf"] and "--ignore-existing" in cp, f"copyto: absolútna miestna cesta aj pre „-rf“ a „--“ ({cp[-3:]})")
check(len(events) == 3 and events[-1]["bytes"] == 300 and events[-1]["total"] == 1000 and "\x1b" not in events[-1]["current"], "pokrok sa hlási po udalostiach, bez riadiacich znakov")
check(result["verify"]["state"] == "verified" and result["bytes"] == 300, f"výsledok kopírovania s overením ({result})")
if sys.platform != "win32":
    cloud.copy("up", str(work / "a:b.txt"), "mys3", "", verify=False)
    cp = [e["argv"] for e in log_of(folder) if "copyto" in e["argv"]][-1]
    check(cp[-3:] == ["--", str(work / "a:b.txt"), "mys3:a:b.txt"], f"názov s dvojbodkou ide za „MENO:“ ({cp[-2:]})")
else:
    print("preskočené: miestny súbor s dvojbodkou v názve (NTFS ho nedovolí) (len POSIX)")
cloud.copy("up", str(work / "plain.txt"), "mys3", "", overwrite=True, verify=False)
cp = [e["argv"] for e in log_of(folder) if "copyto" in e["argv"]][-1]
check("--ignore-existing" not in cp, "s overwrite sa --ignore-existing nepridá")
os.makedirs(work / "folder")
cloud.copy("up", str(work / "folder"), "mys3", "d", verify=False)
check(any("copy" in e["argv"] and "copyto" not in e["argv"] for e in log_of(folder)), "priečinok ide cez `copy`")
try:
    os.symlink(work / "plain.txt", work / "link")
except OSError:   # Windows bez práva vytvárať symbolické odkazy
    print("preskočené: kopírovanie symbolického odkazu (tento účet ho vo Windowse nesmie vytvoriť)")
links = [lambda: cloud.copy("up", str(work / "link"), "mys3", "")] if os.path.islink(work / "link") else []
if sys.platform == "win32":   # spojenie priečinkov (junction) nepotrebuje práva správcu
    import _winapi
    _winapi.CreateJunction(str(work / "folder"), str(work / "junction"))
    links.append(lambda: cloud.copy("up", str(work / "junction"), "mys3", ""))
for refuse in (*links, lambda: cloud.copy("up", str(work / "missing"), "mys3", ""),
               lambda: cloud.copy("up", "relative", "mys3", ""), lambda: cloud.copy("sideways", str(work), "mys3", ""),
               lambda: cloud.copy("up", str(work / "plain.txt"), "nosuch", "")):
    try:
        refuse()
        check(False, "zlý prenos sa odmietne")
    except rc.CloudError:
        check(True, "zlý prenos (odkaz, chýbajúci, relatívny, smer, zdroj) sa odmietne")
# stiahnutie: hostile položky
canned(folder, "lsjson", {"out": json.dumps([{"Name": "f.txt", "IsDir": False, "Size": 3}, {"Name": "evil", "IsDir": False}])})
dest = base / "dl"
dest.mkdir()
cloud.copy("down", str(dest), "mys3", "bucket/f.txt", verify=False)
cp = [e["argv"] for e in log_of(folder) if "copyto" in e["argv"]][-1]
check(cp[-3:] == ["--", "mys3:bucket/f.txt", str(dest / "f.txt")], f"stiahnutie: cieľ je miestny priečinok + meno ({cp[-2:]})")
if sys.platform == "win32":
    print("preskočené: odkaz mimo cieľa v stiahnutom priečinku (symbolický odkaz vo Windowse potrebuje práva správcu)")
else:   # po stiahnutí priečinka sa strom prejde aj bez overenia
    canned(folder, "lsjson", {"out": json.dumps([{"Name": "fdir", "IsDir": True}])})
    (dest / "fdir").mkdir()
    check(cloud.copy("down", str(dest), "mys3", "bucket/fdir", verify=False)["files"] >= 0, "stiahnutie priečinka: čistý strom prejde")
    os.symlink(str(base), str(dest / "fdir" / "escape"))
    try:
        cloud.copy("down", str(dest), "mys3", "bucket/fdir", verify=False)
        check(False, "odkaz mimo cieľa v stiahnutom priečinku sa nahlási (aj s --no-verify)")
    except rc.CloudError as problem:
        check("escape" in str(problem), "odkaz mimo cieľa v stiahnutom priečinku sa nahlási (aj s --no-verify)")
    os.unlink(str(dest / "fdir" / "escape"))
    canned(folder, "lsjson", {"out": json.dumps([{"Name": "f.txt", "IsDir": False, "Size": 3}, {"Name": "evil", "IsDir": False}])})
if sys.platform == "win32":   # stiahnutie priečinka do existujúceho spojenia by zapisovalo mimo cieľa
    canned(folder, "lsjson", {"out": json.dumps([{"Name": "jdir", "IsDir": True}])})
    _winapi.CreateJunction(str(work / "folder"), str(dest / "jdir"))
    before = len([e for e in log_of(folder) if "copy" in e["argv"] or "copyto" in e["argv"]])
    try:
        cloud.copy("down", str(dest), "mys3", "bucket/jdir", verify=False)
        check(False, "Windows: stiahnutie do spojenia priečinkov sa odmietne")
    except rc.CloudError:
        check(len([e for e in log_of(folder) if "copy" in e["argv"] or "copyto" in e["argv"]]) == before,
              "Windows: stiahnutie do spojenia priečinkov sa odmietne bez spustenia rclone")
    os.rmdir(dest / "jdir")
    canned(folder, "lsjson", {"out": json.dumps([{"Name": "f.txt", "IsDir": False, "Size": 3}, {"Name": "evil", "IsDir": False}])})
try:
    cloud.copy("down", str(dest), "mys3", "bucket/missing.txt")
    check(False, "chýbajúca položka sa nestiahne")
except rc.CloudError:
    check(True, "chýbajúca položka sa nestiahne")
try:
    cloud.copy("down", str(base / "nodir"), "mys3", "bucket/f.txt")
    check(False, "chýbajúci cieľový priečinok sa odmietne")
except rc.CloudError:
    check(True, "chýbajúci cieľový priečinok sa odmietne")
# stat: služba bez rozlišovania veľkosti písmen nájde „A.TXT“ pre „a.txt“; inak nie
canned(folder, "lsjson", {"out": json.dumps([{"Name": "Report.TXT", "IsDir": False, "Size": 3}])})
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"], "CaseInsensitive": True})})
check(cloud.stat("mys3", "bucket/report.txt") is not None and cloud.stat("mys3", "bucket/other.txt") is None, "stat: bez rozlišovania veľkosti písmen nájde aj inak napísané meno")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"], "CaseInsensitive": False})})
check(cloud.stat("mys3", "bucket/report.txt") is None, "stat: s rozlišovaním veľkosti písmen sa „report.txt“ nezhoduje s „Report.TXT“")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"]})})
canned(folder, "lsjson", {"out": json.dumps([{"Name": "f.txt", "IsDir": False, "Size": 3}, {"Name": "evil", "IsDir": False}])})
# overenie
remotes_before = (folder / "fake" / "remotes.json").read_text()
(folder / "fake" / "remotes.json").write_text(json.dumps({"mys3": "s3", "mysftp": "sftp"}))
check_log_before = len(log_of(folder))
canned(folder, "check", {"out": "= f.txt\n"})
v = cloud.copy("up", str(work / "plain.txt"), "mys3", "", verify=True)["verify"]
ck = [e["argv"] for e in log_of(folder) if "check" in e["argv"]][-1]
check(v["state"] == "verified" and "--one-way" in ck and "--combined" in ck and "--files-from-raw" in ck and ck[-3:-2] == ["--"], f"overenie: check --one-way ({ck[-6:]})")
check((folder / "fake" / "files_from.txt").read_text() == "plain.txt\n" and not list(cloud.dir.glob("check-*")), "overenie súboru: zoznam s presným menom, dočasný súbor sa zmaže")
canned(folder, "check", {"out": "= plain.txt\n", "err": [json.dumps({"level": "notice", "msg": "S3 bucket: 1 hashes could not be checked"})]})
check(cloud.copy("up", str(work / "plain.txt"), "mysftp", "")["verify"]["state"] == "size_only", "overenie: bez spoločného hashu = len veľkosť, povie sa to")
canned(folder, "features", {"out": json.dumps({"Hashes": []})})
canned(folder, "check", {"out": "= plain.txt\n"})
check(cloud.copy("up", str(work / "plain.txt"), "mys3", "")["verify"]["state"] == "size_only", "overenie: služba bez hashov = len veľkosť")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"]})})
canned(folder, "check", {"rc": 1, "out": "* plain.txt\n", "err": ["ERROR : plain.txt: md5 differ"]})
v = cloud.copy("up", str(work / "plain.txt"), "mys3", "")["verify"]
check(v["state"] == "mismatch", "overenie: rozdielny hash = mismatch")
canned(folder, "check", {"rc": 1, "out": "+ plain.txt\n"})
check(cloud.copy("up", str(work / "plain.txt"), "mys3", "")["verify"]["state"] == "mismatch", "overenie: chýbajúci v cieli = mismatch")
canned(folder, "check", {"rc": 1, "out": "", "err": ["ERROR : listing failed token=abc123"]})
v = cloud.copy("up", str(work / "plain.txt"), "mys3", "")["verify"]
check(v["state"] == "error" and "abc123" not in v["detail"], "overenie: chyba rclone = error bez tajomstva")
canned(folder, "check", {"out": "= folder/a\n"})
v = cloud.copy("up", str(work / "folder"), "mys3", "d")["verify"]
ck = [e["argv"] for e in log_of(folder) if "check" in e["argv"]][-1]
check(v["state"] == "verified" and "--files-from-raw" not in ck and ck[-2:] == [str(work / "folder"), "mys3:d/folder"], f"overenie priečinka porovná priečinky ({ck[-2:]})")
# overenie: kontrolný súčet zapísaný klientom (S3) sa porovnáva stiahnutím dát; fail-closed pravidlá
canned(folder, "check", {"out": "= plain.txt\n"})
canned(folder, "size", {"out": json.dumps({"count": 1, "bytes": 1000})})
check(cloud.copy("up", str(work / "plain.txt"), "mys3", "")["verify"]["state"] == "verified"
      and "--download" in [e["argv"] for e in log_of(folder) if "check" in e["argv"]][-1], "overenie S3: kontrolný súčet sa berie sťahovaním dát (--download)")
check(cloud.copy("up", str(work / "plain.txt"), "mysftp", "")["verify"]["state"] == "verified"
      and "--download" not in [e["argv"] for e in log_of(folder) if "check" in e["argv"]][-1], "overenie služby so serverovým súčtom: bez --download")
canned(folder, "size", {"out": json.dumps({"count": 1, "bytes": rc.DOWNLOAD_VERIFY_LIMIT + 1})})
n_checks = len([e for e in log_of(folder) if "check" in e["argv"]])
v = cloud.copy("up", str(work / "plain.txt"), "mys3", "")["verify"]
check(v["state"] == "size_only" and len([e for e in log_of(folder) if "check" in e["argv"]]) == n_checks, "overenie S3 nad 1 GiB: len veľkosť, nič sa nesťahuje")
canned(folder, "size", {"rc": 1, "err": ["ERROR : boom"]})
check(cloud.copy("up", str(work / "plain.txt"), "mys3", "")["verify"]["state"] == "size_only", "overenie S3 bez známej veľkosti: len veľkosť")
check(cloud.copy("up", str(work / "plain.txt"), "mysftp", "")["verify"]["state"] == "verified", "overenie súboru bez `size`: počet 1")
canned(folder, "size", {"out": json.dumps({"count": 1, "bytes": 100})})
canned(folder, "features", {"rc": 1, "err": ["ERROR : no features"]})
canned(folder, "check", {"out": "= plain.txt\n"})
check(cloud.copy("up", str(work / "plain.txt"), "mysftp", "")["verify"]["state"] == "size_only", "overenie: súčty sa nezistili (hashes None) = len veľkosť, nie verified")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"]})})
canned(folder, "check", {"out": ""})
v = cloud.copy("up", str(work / "plain.txt"), "mysftp", "")["verify"]
check(v["state"] == "error", f"overenie: nula porovnaní nie je verified ({v})")
canned(folder, "check", {"out": "= a\n= b\n"})
check(cloud.copy("up", str(work / "plain.txt"), "mysftp", "")["verify"]["state"] == "error", "overenie: viac porovnaní, než sa skopírovalo, nie je verified")
canned(folder, "size", {"out": json.dumps({"count": 3, "bytes": 100})})
canned(folder, "check", {"out": "= folder/a\n= folder/b\n"})
check(cloud.copy("up", str(work / "folder"), "mysftp", "d")["verify"]["state"] == "error", "overenie priečinka: 2 z 3 porovnaných nie je verified")
canned(folder, "check", {"out": "= folder/a\n= folder/b\n= folder/c\n"})
check(cloud.copy("up", str(work / "folder"), "mysftp", "d")["verify"]["state"] == "verified", "overenie priečinka: 3 z 3 je verified")
canned(folder, "size", {"out": json.dumps({"count": 0, "bytes": 0})})
canned(folder, "check", {"out": ""})
v = cloud.copy("up", str(work / "folder"), "mysftp", "d")["verify"]
check(v["state"] == "nothing", f"overenie prázdneho priečinka: nič na overenie ({v})")
canned(folder, "size", {"rc": 1, "err": ["ERROR : x"]})
check(cloud.copy("up", str(work / "folder"), "mysftp", "d")["verify"]["state"] == "error", "overenie priečinka bez počtu: error")
canned(folder, "size", {"out": json.dumps({"count": 1, "bytes": 100})})
(folder / "fake" / "remotes.json").write_text(remotes_before)
canned(folder, "check", {"out": "= folder/a\n"})
# neúspešné kopírovanie
canned(folder, "copy", {"rc": 1, "err": [json.dumps({"level": "error", "msg": "Failed to copy: secret_access_key=XYZ quota exceeded"})]})
try:
    cloud.copy("up", str(work / "plain.txt"), "mys3", "")
    check(False, "zlyhanie kopírovania sa prejaví")
except rc.CloudError as problem:
    check("XYZ" not in str(problem) and "quota" in str(problem), f"zlyhanie kopírovania: správa bez tajomstva ({problem})")
# zrušenie
canned(folder, "copy", {"ticks": 600, "tick": 0.1})
cancel = threading.Event()
box: dict = {}


def worker() -> None:
    try:
        cloud.copy("up", str(work / "plain.txt"), "mys3", "", cancel=cancel)
        box["result"] = "finished"
    except rc.Cancelled:
        box["result"] = "cancelled"
    except rc.CloudError as problem:
        box["result"] = f"error {problem}"


thread = threading.Thread(target=worker)
started = time.monotonic()
thread.start()
time.sleep(1.0)
cancel.set()
thread.join(20)
check(box.get("result") == "cancelled" and time.monotonic() - started < 15, f"zrušenie zastaví prenos ({box})")
time.sleep(0.3)
check(not [line for line in command_lines() if str(folder / "bin") in line and " copyto " in line], "po zrušení nebeží žiadny rclone copyto")

# --- rsc_cloudui: texty, výpis, kopírovanie pre okno --------------------------------------------------------------------------
import rsc_cloudui as ui

check(ui.display_text("a\x1b[31mb\nc\u202ed") == "a[31mbcd", f"display_text: riadiace a bidi znaky preč ({ui.display_text(chr(97) + chr(27) + 'b' + chr(0x202e) + 'c')!r})")
long = ui.display_text("x" * 500, 40)
check(len(long) <= 40 and "…" in long, "display_text: dlhý názov sa v strede skráti")
check(ui.parse_mtime("2026-01-01T10:20:30.123456789Z") == 1767262830 and ui.parse_mtime("2026-01-01T10:20:30+01:00") == 1767259230
      and ui.parse_mtime("") is None and ui.parse_mtime("junk") is None and ui.parse_mtime(5) is None, "parse_mtime")
entries = ui.listing_entries("mys3", "a", {"entries": [{"name": "d", "dir": True, "size": -1, "mtime": ""},
                                                        {"name": "f.txt", "dir": False, "size": 5, "mtime": "2026-01-01T00:00:00Z"},
                                                        {"name": "bad/name", "dir": False, "size": 1, "mtime": ""}]})
check([e["path"] for e in entries if e["name"] != "bad/name"] == ["cloud://mys3/a/d", "cloud://mys3/a/f.txt"] and entries[0]["size"] is None
      and entries[1]["size"] == 5 and all(e["path"].startswith("cloud://mys3/") for e in entries), f"listing_entries: adresy sa skladajú v kóde ({entries})")
check(ui.parent_address("cloud://mys3/a/b") == "cloud://mys3/a" and ui.parent_address("cloud://mys3/a") == "cloud://mys3/"
      and ui.parent_address("cloud://mys3/") is None and ui.child_address("cloud://mys3/a", "x y") == "cloud://mys3/a/x y",
      "parent_address / child_address")
for bad_address in ("cloud://", "cloud://x/../etc", "cloud://a b/c", "cloud://mys3/a\nb"):
    try:
        ui.parent_address(bad_address)
        check(False, f"nepriateľská adresa sa odmietne: {bad_address!r}")
    except rc.CloudError:
        check(True, "nepriateľská adresa sa odmietne")
check(ui.tab_title("cloud://mys3/") == "mys3" and ui.tab_title("cloud://mys3/a/b") == "b", "tab_title")
check(all(callable(getattr(ui.Refusals, n)) and getattr(ui.Refusals, n)() for n in ("move", "mirror", "between", "scheduled", "feature", "open_file")),
      "odmietnutia majú vetu")
check(ui.verify_summary(["verified", "verified"])[0] == "verified" and ui.verify_summary(["verified", "size_only"])[0] == "size_only"
      and ui.verify_summary(["verified", "mismatch"])[0] == "mismatch" and ui.verify_summary(["error"])[0] == "error"
      and ui.verify_summary([])[0] == "none", "verify_summary")

_kept = (cloud, folder)
cloud, folder = new_cloud("ui")
cloud.add_s3("mys3", "Minio", "AK", "SK")
ui.set_factory(lambda: cloud)
ui.reset()
check(ui.get() is cloud, "set_factory: okno dostane pripravený objekt")
canned(folder, "lsjson", {"out": json.dumps([{"Name": "dup.txt", "IsDir": False, "Size": 1}])})
work_ui = base / "ui_work"
work_ui.mkdir()
(work_ui / "dup.txt").write_text("x")
(work_ui / "new.txt").write_text("y")
check(ui.existing_targets(cloud, "up", [str(work_ui / "dup.txt"), str(work_ui / "new.txt")], "", "mys3") == ["dup.txt"],
      "existing_targets (nahrávanie): len existujúce v cloude")
check(ui.existing_targets(cloud, "down", ["bucket/dup.txt", "bucket/zzz.txt"], str(work_ui), "mys3") == ["dup.txt"],
      "existing_targets (sťahovanie): len existujúce na disku")
# run_copy: výsledky a text pre riadok v Prenosoch
notes: list[tuple[int, str]] = []
canned(folder, "copy", {"ticks": 3})
canned(folder, "check", {"out": "= new.txt\n"})
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"]})})
canned(folder, "lsjson", {"out": "[]"})
res = ui.run_copy(cloud, "up", [str(work_ui / "new.txt")], "dir", "mys3", False, lambda pct, note: notes.append((pct, note)), threading.Event())
check(res["ok"] and res["verify"] == "verified" and "overené kontrolným súčtom" in res["text"] and not res["cancelled"], f"run_copy: overené ({res})")
check(notes and all(0 <= n[0] <= 99 for n in notes) and any("Nahrávam" in n[1] and "%" in n[1] for n in notes), f"run_copy: priebeh má bajty a percentá ({notes[-1:]})")
check("\x1b" not in "".join(n[1] for n in notes), "run_copy: v texte priebehu nie sú riadiace znaky")
canned(folder, "features", {"out": json.dumps({"Hashes": []})})
res = ui.run_copy(cloud, "up", [str(work_ui / "new.txt")], "dir", "mys3", False, lambda *a: None, threading.Event())
check(res["ok"] and res["verify"] == "size_only" and "len veľkosť" in res["text"], f"run_copy: len veľkosť sa povie ({res['text']})")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"]})})
canned(folder, "check", {"rc": 1, "out": "* new.txt\n", "err": ["ERROR : new.txt: md5 differ"]})
res = ui.run_copy(cloud, "up", [str(work_ui / "new.txt")], "dir", "mys3", False, lambda *a: None, threading.Event())
check(not res["ok"] and res["verify"] == "mismatch" and not res["cancelled"] and "nezhodujú" in res["text"], f"run_copy: nezhoda je chyba ({res['text']})")
canned(folder, "check", {"out": "= dl.txt\n"})
canned(folder, "lsjson", {"out": json.dumps([{"Name": "dl.txt", "IsDir": False, "Size": 3}])})
res = ui.run_copy(cloud, "down", ["bucket/dl.txt"], str(work_ui), "mys3", False, lambda *a: None, threading.Event())
check(res["ok"] and "Skopírované: 1" in res["text"], f"run_copy: sťahovanie ({res['text']})")
canned(folder, "copy", {"rc": 1, "err": [json.dumps({"level": "error", "msg": "Failed to copy: token=SEKRET boom"})]})
res = ui.run_copy(cloud, "up", [str(work_ui / "new.txt"), str(work_ui / "dup.txt")], "dir", "mys3", False, lambda *a: None, threading.Event())
check(not res["ok"] and "SEKRET" not in json.dumps(res) and "new.txt" in res["error"] and "dup.txt" in res["error"],
      f"run_copy: zlyhanie jednej položky nezastaví ostatné a nevyzradí tajomstvo ({res['error'][:80]})")
canned(folder, "copy", {"ticks": 600, "tick": 0.1})
stop = threading.Event()
box_ui: dict = {}
thread_ui = threading.Thread(target=lambda: box_ui.update(r=ui.run_copy(cloud, "up", [str(work_ui / "new.txt"), str(work_ui / "dup.txt")], "dir", "mys3",
                                                                      False, lambda *a: None, stop)))
began = time.monotonic()
thread_ui.start()
time.sleep(1.0)
stop.set()
thread_ui.join(20)
check(box_ui.get("r", {}).get("cancelled") and not box_ui["r"]["ok"] and time.monotonic() - began < 15, f"run_copy: zrušenie ({box_ui})")
canned(folder, "copy", {"ticks": 1})
# AnswerBridge
asked: list = []
bridge = ui.AnswerBridge(asked.append, threading.Event())
got: dict = {}
waiter = threading.Thread(target=lambda: got.update(v=bridge.ask({"text": "q"})))
waiter.start()
time.sleep(0.3)
bridge.answer("odpoveď")
waiter.join(5)
check(asked == [{"text": "q"}] and got.get("v") == "odpoveď", "AnswerBridge: otázka dôjde oknu, odpoveď vláknu")
stopper = threading.Event()
bridge = ui.AnswerBridge(lambda q: None, stopper)
got = {}
waiter = threading.Thread(target=lambda: got.update(v=bridge.ask({"text": "q"})))
waiter.start()
time.sleep(0.3)
stopper.set()
waiter.join(5)
check(not waiter.is_alive() and got.get("v") is None, "AnswerBridge: zrušenie uvoľní čakajúce vlákno")
check(ui.status()["info"]["found"] and [r["name"] for r in ui.status()["remotes"]] == ["mys3"], "status(): rclone a zoznam úložísk pre okno")
ui.set_factory(None)
ui.reset()
cloud, folder = _kept

# --- cloud-serve a CLI ----------------------------------------------------------------------------------------------------
sys.path.insert(0, str(HERE))
import rscc  # noqa: E402

rscc.LANG_CODE = "en"
cloud, folder = new_cloud("serve")
cloud.add_s3("mys3", "Minio", "AK", "SK")
canned(folder, "lsjson", {"out": hostile})
canned(folder, "copy", {"ticks": 2})
canned(folder, "check", {"out": "= plain.txt\n"})
engine = rscc.cloud_engine()
requests = [{"cmd": "status"}, {"cmd": "ls", "id": 1, "remote": "mys3", "path": ""}, {"cmd": "ls", "id": 2, "remote": "bad:name", "path": ""},
            {"cmd": "delete", "id": 3, "remote": "mys3", "path": "a/b", "dir": False},   # bez confirm
            {"cmd": "mkdir", "id": 4, "remote": "mys3", "path": "x/y"},
            {"cmd": "copy", "id": 5, "direction": "up", "local": str(work / "plain.txt"), "remote": "mys3", "path": "z"},
            {"cmd": "nonsense"}, {"cmd": "ls", "id": 6, "remote": 5, "path": ""}]
reader0, writer0 = os.pipe()
os.write(writer0, ("\n".join(json.dumps(r) for r in requests) + "\nnot json\n[1]\n").encode())
stdin = os.fdopen(reader0, "rb")


class Out(io.StringIO):
    pass


stdout = Out()
server = rscc.CloudServe(stdin, stdout, engine, cloud)


def _quit_when_done() -> None:   # koniec vstupu zruší bežiace úlohy: čaká sa na výsledok kópie (na pomalom počítači dlhšie)
    end = time.monotonic() + 40
    while time.monotonic() < end and '"finished"' not in stdout.getvalue():
        time.sleep(0.1)
    time.sleep(1.0)
    os.write(writer0, b'{"cmd":"quit"}\n')


threading.Thread(target=_quit_when_done, daemon=True).start()
server.run()
os.close(writer0)
events = [json.loads(line) for line in stdout.getvalue().splitlines()]
by = lambda kind, ident=None: [e for e in events if e.get("event") == kind and (ident is None or e.get("id") == ident)]  # noqa: E731
check(by("status") and by("status")[0]["rclone"]["found"] and any(r["name"] == "mys3" for r in by("status")[0]["remotes"])
      and [s["id"] for s in by("status")[0]["services"]][:2] == ["s3", "onedrive"], "serve: status s rclone, zdrojmi a službami")
check(by("listing", 1) and [e["name"] for e in by("listing", 1)[0]["entries"]] == ["ok.txt", "dir", "neg", "bool"], "serve: ls vráti očistený výpis")
check(by("failed", 2) and not by("failed", 2)[0]["cancelled"], "serve: zlé meno zdroja = failed")
check(by("failed", 3) and not any(("deletefile" in e["argv"]) for e in log_of(folder)), "serve: delete bez confirm sa nevykoná")
check(by("done", 4) and by("done", 4)[0]["op"] == "mkdir", "serve: mkdir")
check(len(by("progress", 5)) == 2 and by("finished", 5) and by("finished", 5)[0]["verify"]["state"] == "verified", "serve: copy hlási pokrok a výsledok overenia")
check(len(by("error")) == 3, f"serve: neznámy príkaz, zlý JSON, nie objekt ({len(by('error'))} chýb)")
check(by("failed", 6), "serve: zlý typ poľa = failed, jadro žije")
# stop počas prenosu
canned(folder, "copy", {"ticks": 600, "tick": 0.1})
reader, writer = os.pipe()
stdout2 = Out()
server2 = rscc.CloudServe(os.fdopen(reader, "rb"), stdout2, engine, cloud)
runner = threading.Thread(target=server2.run, daemon=True)
runner.start()
send = lambda obj: os.write(writer, (json.dumps(obj) + "\n").encode())  # noqa: E731
send({"cmd": "copy", "id": 7, "direction": "up", "local": str(work / "plain.txt"), "remote": "mys3", "path": ""})
time.sleep(0.8)
send({"cmd": "copy", "id": 8, "direction": "up", "local": str(work / "plain.txt"), "remote": "mys3", "path": ""})   # druhý prenos naraz
time.sleep(0.4)
send({"cmd": "stop", "id": 7})
time.sleep(2)
send({"cmd": "quit"})
runner.join(10)
events2 = [json.loads(line) for line in stdout2.getvalue().splitlines()]
check(any(e.get("event") == "failed" and e.get("id") == 7 and e.get("cancelled") for e in events2), "serve: stop zruší prenos (cancelled)")
check(any(e.get("event") == "failed" and e.get("id") == 8 and "already" in e.get("message", "") for e in events2), "serve: druhý prenos naraz sa odmietne")
os.close(writer)

# stop s "hard": zabije sa rcd len tej úlohy
class DummyCloud:
    def __init__(self):
        self.hard = []

    def hard_cancel(self, event):
        self.hard.append(event)
        return True
dummy = DummyCloud()
srv_h = rscc.CloudServe(io.BytesIO(b""), Out(), engine, dummy)
ev5, ev6 = threading.Event(), threading.Event()
srv_h.jobs[5], srv_h.jobs[6] = ev5, ev6
srv_h.handle("stop", {"id": 5})
check(ev5.is_set() and not ev6.is_set() and dummy.hard == [], "stop: mäkké zrušenie nezabíja rcd")
ev5.clear()
srv_h.handle("stop", {"id": 5, "hard": True})
check(ev5.is_set() and not ev6.is_set() and dummy.hard == [ev5], "stop s hard: zruší a zabije rcd len úlohy 5")
srv_h.handle("stop", {"id": 6, "hard": "yes"})
check(ev6.is_set() and dummy.hard == [ev5], "stop: hard musí byť presne true")
# add OAuth cez cloud-serve: odkaz, otázka, odpoveď; potom zrušenie
canned(folder, "oauth", {"questions": [{"Name": "config_driveid", "Help": "Choose the drive", "Type": "string", "Exclusive": True, "DefaultStr": "d1",
                                         "Examples": [{"Value": "d1", "Help": "Personal"}, {"Value": "d2", "Help": "Work"}]}], "sleep": 0.3})
reader, writer = os.pipe()
stdout3 = Out()
server3 = rscc.CloudServe(os.fdopen(reader, "rb"), stdout3, engine, cloud)
runner = threading.Thread(target=server3.run, daemon=True)
runner.start()
send = lambda obj: os.write(writer, (json.dumps(obj) + "\n").encode())  # noqa: E731
send({"cmd": "add", "id": 20, "service": "onedrive", "name": "serveod", "client_id": "cid-1", "client_secret": "csecret-1"})
for _ in range(60):
    if '"question"' in stdout3.getvalue():
        break
    time.sleep(0.1)
events3 = [json.loads(line) for line in stdout3.getvalue().splitlines()]
question = next((e for e in events3 if e.get("event") == "question"), None)
check(question is not None and question["id"] == 20 and question["name"] == "config_driveid" and question["exclusive"]
      and [o["value"] for o in question["options"]] == ["d1", "d2"] and any(e.get("event") == "auth_url" and e["url"].startswith("http://127.0.0.1:") for e in events3),
      "serve: add OAuth hlási auth_url a otázku (qid, text, options, default)")
send({"cmd": "answer", "id": 20, "qid": question["qid"] + 99, "value": "d2"})   # zlé qid sa ignoruje
send({"cmd": "answer", "id": 20, "qid": question["qid"], "value": "d2"})
for _ in range(60):
    if any(json.loads(l).get("event") in ("done", "failed") and json.loads(l).get("id") == 20 for l in stdout3.getvalue().splitlines()):
        break
    time.sleep(0.1)
events3 = [json.loads(line) for line in stdout3.getvalue().splitlines()]
check(any(e.get("event") == "done" and e.get("id") == 20 and e["op"] == "add" for e in events3) and cloud.exists("serveod"), "serve: odpoveď dokončí pridanie")
check("csecret-1" not in stdout3.getvalue(), "serve: client_secret sa nikdy nevráti v udalostiach")
send({"cmd": "add", "id": 21, "service": "dropbox", "name": "servedbx"})
for _ in range(60):
    if stdout3.getvalue().count('"question"') >= 1 and '"id": 21' in stdout3.getvalue():
        break
    time.sleep(0.1)
time.sleep(0.8)
send({"cmd": "stop", "id": 21})
time.sleep(1.5)
events3 = [json.loads(line) for line in stdout3.getvalue().splitlines()]
check(any(e.get("event") == "failed" and e.get("id") == 21 and e.get("cancelled") for e in events3) and not cloud.exists("servedbx"),
      "serve: stop počas prihlásenia/otázky zruší pridanie a nezanechá zdroj")
send({"cmd": "quit"})
runner.join(10)
os.close(writer)
canned(folder, "oauth", {})

# koniec vstupu počas prenosu: jadro počká, kým sa rclone zastaví (inak by ostal bežať sám, keď jadro skončí)
cloud_eof, folder_eof = new_cloud("serveeof")
cloud_eof.add_s3("mys3", "Minio", "AK", "SK")
canned(folder_eof, "copy", {"ticks": 600, "tick": 0.1})
reader, writer = os.pipe()
stdout4 = Out()
server4 = rscc.CloudServe(os.fdopen(reader, "rb"), stdout4, engine, cloud_eof)
runner = threading.Thread(target=server4.run, daemon=True)
runner.start()
os.write(writer, (json.dumps({"cmd": "copy", "id": 30, "direction": "up", "local": str(work / "plain.txt"), "remote": "mys3", "path": ""}) + "\n").encode())
for _ in range(60):
    if '"progress"' in stdout4.getvalue():
        break
    time.sleep(0.1)


def fake_running(folder_path: Path) -> list[str]:
    return [line for line in command_lines() if str(folder_path / "bin") in line and (" copyto " in line or " copy " in line)]


check(bool(fake_running(folder_eof)), "serve: rclone počas prenosu beží")
os.close(writer)   # koniec vstupu (appka skončila)
runner.join(20)
check(not runner.is_alive() and not fake_running(folder_eof) and not server4.jobs and not server4.threads,
      "serve: po konci vstupu jadro skončí až po zastavení rclone (žiadny osirelý rclone)")
check(any(json.loads(l).get("event") == "failed" and json.loads(l).get("id") == 30 and json.loads(l).get("cancelled") for l in stdout4.getvalue().splitlines()),
      "serve: po konci vstupu je prenos hlásený ako zrušený")

# CLI: tajomstvo nikdy ako argument; nastavenie zdrojov, výpis
for bad in (["cloud", "add", "s3", "x1", "--provider", "Minio", "--access-key", "A", "--secret-key", "S"], ["cloud", "add", "s3", "x1", "--secret=S"],
            ["cloud", "add", "protondrive", "x1", "--user", "u", "--password", "p"]):
    try:
        rscc.cmd_cloud_main(bad[1:] if False else bad[1:])
        check(False, f"CLI odmietne tajomstvo v argumente {bad[3:5]}")
    except rscc.UsageError:
        check(True, f"CLI odmietne tajomstvo v argumente ({bad[-2]})")
# CLI: Google Drive bez --client-id vypíše poznámku o spoločnom kľúči a pokračuje; s vlastným kľúčom ani pri inej službe nie
added: list[tuple] = []
quiet_cloud = type("C", (), {"add_oauth": lambda self, *a, **k: added.append(a)})()
_stdin = sys.stdin
for text, argument, expected, flags in (("GOCSPX-stdin\n", "", "GOCSPX-stdin", {"--secret-stdin": [True]}), ("", "", "", {"--secret-stdin": [True]}),
                                        ("riadok-cyklu\n", "", "", {}), ("ine\n", "GOCSPX-arg", "GOCSPX-arg", {})):
    sys.stdin, taken = io.StringIO(text), []
    values = {"--client-id": "123-abc", "--client-secret": argument}
    with contextlib.redirect_stderr(io.StringIO()), contextlib.redirect_stdout(io.StringIO()):
        rscc.cloud_add(type("C", (), {"add_oauth": lambda self, *a, **k: taken.append(a)})(), rc, ["drive", "gd"], flags, lambda flag: values.get(flag, ""))
    check(taken[0][2:4] == ("123-abc", expected) and (flags or sys.stdin.read() == text),
          f"CLI: client_secret z argumentu alebo z stdin len s --secret-stdin ({expected!r})")
sys.stdin = io.StringIO("")
for service, own_id, noted in (("drive", "", True), ("drive", "123-abc", False), ("onedrive", "", False)):
    errors, before = io.StringIO(), len(added)
    with contextlib.redirect_stderr(errors), contextlib.redirect_stdout(io.StringIO()):
        rscc.cloud_add(quiet_cloud, rc, [service, "gd"], {}, lambda flag, value=own_id: value if flag == "--client-id" else "")
    said = errors.getvalue().count(rscc.T("Bez prípravy, ale Google pre tento kľúč obmedzuje nové prihlásenia a počas roka 2026 ho ruší, takže vás môže odmietnuť."))
    check(errors.getvalue().count(rscc.T("Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč.")) == said, f"CLI: cloud add {service}: rada o limite prihlásení ide s poznámkou")
    relies = errors.getvalue().count(rscc.T("Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame vlastný kľúč.") if sys.platform.startswith("linux") else rscc.T("Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame oficiálnu appku Google Drive; disk sa potom ukáže medzi cloudovými úložiskami."))
    check(relies == (1 if service == "drive" else 0), f"CLI: cloud add {service}: že to cez rclone nemusí fungovať, sa povie pri Google Drive raz")
    check(said == (1 if noted else 0) and len(added) == before + 1, f"CLI: cloud add {service}, client_id „{own_id}“: poznámka {noted}, pridanie pokračuje")
# Ctrl+C počas čakania na prehliadač so spoločným kľúčom: nezostane polovičné úložisko ani bežiaci rclone
if sys.platform == "win32":
    print("preskočené: Ctrl+C počas prihlásenia a skončenie Qt appky signálom (POSIX signály a skupiny procesov)")
else:
    ctrl, ctrl_folder = new_cloud("ctrlc")
    ctrl.remotes()
    canned(ctrl_folder, "oauth", {"sleep": 60})
    runner_script = base / "ctrlc_run.py"
    runner_script.write_text(f"""import signal, sys
signal.signal(signal.SIGINT, signal.default_int_handler)   # test na pozadí shellu dedí ignorované Ctrl+C
sys.path.insert(0, {str(Path(__file__).resolve().parent)!r})
import rsc_cloud as rc, rscc
class Keys:
    def get(self, account): return {ctrl.keystore.data!r}.get(account)
    def set(self, account, password): return True
cloud = rc.Cloud({str(ctrl_folder / "cloud")!r}, Keys(), {str(ctrl_folder / "bin" / RCLONE)!r}, test_override=True)
rscc.cloud_instance = lambda: (cloud, rc)
rscc.open_local_url = lambda url: None   # test neotvára prehliadač
sys.exit(rscc.cmd_cloud(["add", "drive", "gdctrl"]))
""")
    child = subprocess.Popen([sys.executable, str(runner_script)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                             start_new_session=True, env={**{k: v for k, v in os.environ.items() if not k.startswith(("DYLD_", "LD_", "RCLONE_"))},   # skoršie testy nechávajú otrávené premenné
                                 "FAKE_DIR": str(ctrl_folder / "fake"), "RSYNCCOMMANDER_LANG": "sk"})
    answers_file = ctrl_folder / "fake" / "answers.jsonl"
    for _ in range(300):
        if answers_file.exists() or child.poll() is not None:
            break
        time.sleep(0.1)
    time.sleep(0.5)
    half = answers_file.exists() and "gdctrl" in (ctrl_folder / "fake" / "remotes.json").read_text()
    if child.poll() is None:
        os.killpg(child.pid, signal.SIGINT)
    _out, said_text = child.communicate(timeout=60)
    left = [line for line in subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout.splitlines() if str(ctrl_folder / "bin") in line]
    check(half and "gdctrl" not in (ctrl_folder / "fake" / "remotes.json").read_text() and child.returncode == rscc.EXIT_INTERRUPTED and not left,
          f"CLI: Ctrl+C počas prihlásenia nezanechá polovičné úložisko ani rclone (kód {child.returncode}, {left})")
    check("Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč." + " (Ctrl+C)" in said_text, "CLI: pred čakaním sa povie, čo robiť pri limite prihlásení")
    # druhé Ctrl+C (aj SIGTERM) počas mazania polovičného úložiska ho nepreruší
    (ctrl_folder / "fake" / "answers.jsonl").unlink()
    shutil.rmtree(ctrl_folder / "fake" / "log", ignore_errors=True)
    canned(ctrl_folder, "delete", {"sleep": 3})
    child = subprocess.Popen([sys.executable, str(runner_script)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True,
                             env={**{k: v for k, v in os.environ.items() if not k.startswith(("DYLD_", "LD_", "RCLONE_"))},
                                  "FAKE_DIR": str(ctrl_folder / "fake"), "RSYNCCOMMANDER_LANG": "sk"})
    for _ in range(300):
        if answers_file.exists() or child.poll() is not None:
            break
        time.sleep(0.1)
    time.sleep(0.5)
    os.killpg(child.pid, signal.SIGINT)
    for _ in range(300):
        if any(entry["argv"][-3:-1] == ["config", "delete"] for entry in log_of(ctrl_folder)) or child.poll() is not None:
            break
        time.sleep(0.05)
    for number in (signal.SIGINT, signal.SIGTERM):
        time.sleep(0.3)
        if child.poll() is None:
            os.killpg(child.pid, number)
    child.communicate(timeout=60)
    check("gdctrl" not in (ctrl_folder / "fake" / "remotes.json").read_text() and child.returncode == rscc.EXIT_INTERRUPTED,
          f"CLI: druhé Ctrl+C počas upratovania nezanechá polovičné úložisko (kód {child.returncode})")
    canned(ctrl_folder, "delete", {})
    # skončenie Qt appky, kým okno pridávania čaká na prehliadač: cez app.quit() aj cez SIGTERM
    import importlib.util
    if importlib.util.find_spec("PySide6"):
        for way in ("quit", "sigterm"):
            (ctrl_folder / "fake" / "answers.jsonl").unlink()
            quit_script = base / f"quit_{way}.py"
            quit_script.write_text(runner_script.read_text().split("rscc.cloud_instance")[0] + f"""import os, tempfile
import rsync_commander as ui, rsc_cloudui
from PySide6.QtCore import QSettings, QTimer
from PySide6.QtWidgets import QApplication
ui.QSettings = lambda *a, **k: QSettings(os.path.join(tempfile.mkdtemp(), "s.ini"), QSettings.Format.IniFormat)
app = QApplication([])
ui.install_quit_handlers(app)
window = ui.MainWindow()
ui.WINDOWS[:] = [window]
window.show()
rsc_cloudui.set_factory(lambda: cloud)
dialog = ui.CloudAddDialog(window, [])
dialog._open_auth = lambda again: None   # test neotvára prehliadač
dialog.service.setCurrentIndex(dialog.services.index("drive"))
dialog.name.setText("gdquit")
dialog.google_shared.setChecked(True)
def when_waiting():
    if not os.path.exists({str(ctrl_folder / "fake" / "answers.jsonl")!r}):
        QTimer.singleShot(100, when_waiting)
    elif {way == "quit"}:
        app.quit()
    else:
        print("waiting", flush=True)
def run():
    QTimer.singleShot(0, dialog.start)
    dialog.exec()
QTimer.singleShot(0, run)
QTimer.singleShot(200, when_waiting)
app.exec()
""")
            child = subprocess.Popen([sys.executable, str(quit_script)], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True,
                                     env={**{k: v for k, v in os.environ.items() if not k.startswith(("DYLD_", "LD_", "RCLONE_"))}, "FAKE_DIR": str(ctrl_folder / "fake"),
                                          "RSYNCCOMMANDER_LANG": "sk", "QT_QPA_PLATFORM": "offscreen", "HOME": str(base / "quit-home"), "BROWSER": "/usr/bin/false"})
            try:
                if way == "sigterm" and child.stdout.readline().strip() == "waiting":
                    child.send_signal(signal.SIGTERM)
                _out, said_text = child.communicate(timeout=45)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
                _out, said_text = child.communicate()
            left = [line for line in subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout.splitlines() if str(ctrl_folder / "bin") in line]
            check(answers_file.exists() and "gdquit" not in (ctrl_folder / "fake" / "remotes.json").read_text() and child.returncode == 0 and not left,
                  f"Qt: {way} počas čakania na prehliadač ukončí appku aj rclone a nezanechá polovičné úložisko (kód {child.returncode}, {left}, {said_text[-300:]})")
sys.stdin = _stdin
split = rscc.cloud_split
check(split("mys3:a/b", {"mys3"}) == ("mys3", "a/b") and split("other:a", {"mys3"}) is None and split("./mys3:a", {"mys3"}) is None and split("/mys3:a", {"mys3"}) is None,
      "CLI: MENO:cesta je cloud len pri nastavenom zdroji; ./meno:x je miestne")

# zoznam úložísk zo staršej verzie
old, old_folder = new_cloud("oldlist")
check(not rc.storages_outdated(old.dir) and not old.refresh_storages() and not log_of(old_folder) and not old.keystore.data,
      "obnova zoznamu: bez konfigurácie sa nič nespustí a kľúčenka sa nečíta")
old.add_s3("stare", "Minio", "AKIAOLD", "SECRETOLD")
listed = old.dir / rc.STORAGES_CACHE
listed.unlink()
check(rc.storages_outdated(old.dir) and old.refresh_storages() and [r["name"] for r in rc.cached_storages(old.dir)] == ["stare"] and not rc.storages_outdated(old.dir),
      "obnova zoznamu: stará konfigurácia bez zoznamu ho doplní")
os.utime(listed, (0, 0))
check(rc.storages_outdated(old.dir), "obnova zoznamu: zoznam starší než konfigurácia")
listed.unlink()
canned(old_folder, "listremotes", {})
broken = rc.Cloud(old.dir, old.keystore, str(base / "nie-je-rclone"), test_override=True)
check(broken.refresh_storages() is False and not listed.exists() and rc.cached_storages(old.dir) == [], "obnova zoznamu: zlyhávajúci rclone je tichý, ponuka ostáva prázdna")
canned(old_folder, "listremotes", {"touch": True})
listed.write_text('[{"name":"novsie","type":"s3"}]')
os.utime(listed, (0, 0))
old.refresh_storages()
check([r["name"] for r in rc.cached_storages(old.dir)] == ["novsie"], "obnova zoznamu: keď sa konfigurácia počas výpisu zmenila, novší zoznam sa neprepíše")
canned(old_folder, "listremotes", {})
listed.unlink()


class SpyKeys(Keys):
    reads = 0

    def get(self, account):
        SpyKeys.reads += 1
        return super().get(account)


empty_dir = base / "empty-conf"
empty_dir.mkdir(mode=0o700)
(empty_dir / "rclone.conf").write_bytes(b"")
empty = rc.Cloud(empty_dir, SpyKeys(), str(old_folder / "bin" / RCLONE), test_override=True)
_instance, rscc.cloud_instance = rscc.cloud_instance, lambda *a: (empty, rc)
code = rscc.cmd_cloud_main(["refresh-storages"])
rscc.cloud_instance = _instance
check(code == 0 and SpyKeys.reads == 0 and not empty.keystore.data and (empty_dir / "rclone.conf").read_bytes() == b"" and not (empty_dir / rc.STORAGES_CACHE).exists(),
      "obnova zoznamu: prázdna konfigurácia sa nečíta kľúčom ani nešifruje")
rsc_cloudui_ = __import__("rsc_cloudui")
rsc_cloudui_.set_factory(lambda: old)
rsc_cloudui_._refresh["done"] = False
rsc_cloudui_.refresh_storages_once(old.dir)
for _ in range(100):
    if listed.exists():
        break
    time.sleep(0.1)
check([r["name"] for r in rc.cached_storages(old.dir)] == ["stare"], "obnova zoznamu: na pozadí")
listed.unlink()
rsc_cloudui_.refresh_storages_once(old.dir)
time.sleep(0.5)
check(not listed.exists(), "obnova zoznamu: len raz za spustenie")
rsc_cloudui_.set_factory(None)
rsc_cloudui_.reset()

# rscc: cloud://… nie je ani server, ani miestna cesta
check(rscc.is_remote("cloud://mys3/a") is False and rscc.is_remote("CLOUD://mys3/a") is False and rscc.is_remote("cloud:x") is True,
      "rscc: „cloud://…“ sa nepovažuje za server (ssh na „cloud“)")
try:
    rscc.local_path("cloud://mys3/a")
    check(False, "rscc.local_path odmietne cloud://")
except rscc.UsageError:
    check(True, "rscc.local_path odmietne cloud:// (nie je miestna cesta)")
check(rscc.cloud_split("cloud://mys3/a/b", set()) == ("mys3", "a/b") and rscc.cloud_split("mys3:a/b", {"mys3"}) == ("mys3", "a/b"), "rscc cloud: oba tvary adresy")
for bad in ("cloud://../x", "cloud://mys3/../..", "cloud:///x"):
    try:
        rscc.cloud_split(bad, {"mys3"})
        check(False, f"rscc cloud odmietne {bad!r}")
    except rscc.UsageError:
        check(True, f"rscc cloud odmietne {bad!r} (nie je z neho miestna cesta)")

# --- MCP odmieta cloud ---------------------------------------------------------------------------------------------------
import rscc_mcp  # noqa: E402

rscc_mcp.core = rscc
for value in ("cloud:mys3:/x", "rclone:foo", "Cloud: mys3:x", "RCLONE :x", "cloud://mys3/a", "CLOUD://mys3/../x", "  cloud://mys3/ ", "rclone://x/y", "cloud ://x"):
    try:
        rscc_mcp.Server.resolve(value)
        check(False, f"MCP odmietne cestu {value!r}")
    except rscc_mcp.ToolError as problem:
        check("cloud" in str(problem), f"MCP odmietne cestu {value!r}")
for tool in ("cloud_list", "cloud", "rclone_copy", "Cloud_ls"):
    try:
        rscc_mcp.Server(True).call(tool, {})
        check(False, f"MCP odmietne nástroj {tool}")
    except rscc_mcp.ToolError as problem:
        check("cloud" in str(problem), f"MCP odmietne nástroj {tool}")
check(not any("cloud" in t["name"] or "rclone" in t["name"] for t in rscc_mcp.Server(True).tools()), "MCP: v zozname nástrojov nie je nič o cloude")

# --- dôveryhodnosť rclone platí pre KAŽDÚ cestu, aj explicitnú; výnimka len konštruktorový príznak testov ------------------------
if sys.platform != "win32":
    loose_dir = base / "explicit"
    loose_dir.mkdir()
    os.chmod(loose_dir, 0o755)
    planted = loose_dir / "rclone"
    shutil.copy(script, planted)
    os.chmod(planted, 0o777)   # zapisovateľný pre všetkých
    fake_folder = Path(os.environ["FAKE_DIR"]).parent
    runs_before = len(log_of(fake_folder))
    explicit = rc.Cloud(base / "explicit-cfg", Keys(), str(planted))
    check(explicit.resolve_rclone() is None and explicit.info()["found"] is False and explicit.info()["untrusted"] is True,
          "explicitná cesta k rclone zapisovateľnému pre všetkých sa odmietne (info: untrusted)")
    for call_it in (explicit.rclone_path, explicit.check_version, explicit.remotes, lambda: explicit.add_s3("zz", "Minio", "AK", "SK")):
        try:
            call_it()
            check(False, "explicitná nedôveryhodná cesta nič nespustí")
        except rc.CloudError as problem:
            check("dôveryhodný" in str(problem) or "trustworthy" in str(problem), "explicitná nedôveryhodná cesta nič nespustí")
    check(len(log_of(fake_folder)) == runs_before, "nedôveryhodný rclone sa nespustil ani raz")
    os.chmod(planted, 0o755)
    check(rc.Cloud(base / "explicit-cfg2", Keys(), str(planted)).resolve_rclone() == str(planted), "explicitná cesta k dobrému rclone sa prijme")
    os.chmod(loose_dir, 0o777)
    check(rc.Cloud(base / "explicit-cfg3", Keys(), str(planted)).resolve_rclone() is None, "explicitná cesta vo voľnom priečinku sa odmietne")
    check(rc.Cloud(base / "explicit-cfg3", Keys(), str(planted), test_override=True).resolve_rclone() == str(planted), "test_override (len konštruktor) kontroly preskočí")
    check(rc.Cloud(base / "explicit-cfg3", Keys(), None, test_override=True).resolve_rclone() == rc.find_rclone(), "test_override bez cesty nič nemení")
    os.chmod(loose_dir, 0o755)
else:
    print("preskočené: dôvera v explicitnú cestu k rclone podľa POSIX práv (Windows nemá POSIX práva súborov) (len POSIX)")
import inspect  # noqa: E402

check("RSC_TEST_RCLONE" not in inspect.getsource(rc), "výrobný kód rsc_cloud.py nečíta žiadnu testovaciu premennú prostredia")
check("RSC_TEST_RCLONE" not in open(HERE / "rscc.py", encoding="utf-8").read(), "rscc.py nečíta testovaciu premennú prostredia")

check(rc.suggest_name("onedrive", []) == "onedrive" and rc.suggest_name("s3", ["s3"]) == "s3-2" and rc.suggest_name("s3", ["S3", "s3-2"]) == "s3-3"
      and rc.suggest_name("drive", []) == "gdrive" and rc.valid_name(rc.suggest_name("protondrive", [])) and rc.valid_name(rc.suggest_name("zz", [])),
      "predvolený názov úložiska: onedrive, s3-2, s3-3")
check(rc.name_problem("ok-name", ["other"]) is None and rc.name_problem("Other", ["other"]) and rc.name_problem("a", []) and rc.name_problem("-x", [])
      and rc.name_problem("a b", []) and rc.name_problem("", []), "názov úložiska: neplatný alebo obsadený (aj inou veľkosťou písmen) má vysvetlenie")

# --- adresy cloud://MENO/cesta ----------------------------------------------------------------------------------------------
check(rc.parse_address("cloud://my-s3/a/b/c.txt") == ("my-s3", "a/b/c.txt") and rc.parse_address("cloud://my-s3") == ("my-s3", "")
      and rc.parse_address("cloud://my-s3/") == ("my-s3", "") and rc.parse_address("CLOUD://my-s3//a//b/") == ("my-s3", "a/b")
      and rc.parse_address("cloud://my-s3/a%2Fb?x#y") == ("my-s3", "a%2Fb?x#y"), "cloud://: bežné adresy (nič sa nedekóduje)")
for bad in ("cloud://../x", "cloud://NAME/../..", "cloud://my-s3/../../etc", "cloud:///x", "cloud://", "cloud://a/x", "cloud://-evil/x", "cloud://my:s3/x",
            "cloud://my-s3/a\nb", "cloud://my-s3/a\x00b", "cloud://my s3/x", "cloud://my-s3/" + "x" * 5000, "cloud:/my-s3/x", "cloud:my-s3:x", "my-s3:x",
            "cloud://my-s3/\u202eevil", None, 5, "cloud://%2e%2e/x", "cloud://my-s3/a/./../b"):
    try:
        rc.parse_address(bad)
        check(False, f"parse_address odmietne {str(bad)[:24]!r}")
    except rc.CloudError:
        check(True, f"parse_address odmietne {str(bad)[:24]!r}")
check(rc.format_address("my-s3", "a/b") == "cloud://my-s3/a/b" and rc.format_address("my-s3", "") == "cloud://my-s3/"
      and rc.parse_address(rc.format_address("my-s3", "x y/é")) == ("my-s3", "x y/é"), "format_address a parse_address sú k sebe inverzné")
check(rc.is_cloud_address("Cloud://x/y") and not rc.is_cloud_address("cloud:x") and not rc.is_cloud_address("/cloud://x") and not rc.is_cloud_address(None),
      "is_cloud_address")

# --- oprava po kontrole: názvy, Windows, rcd, zrušenie, premenovanie, dôvera, zámok, cloud-serve -------------------------------------
import ntpath  # noqa: E402
import struct  # noqa: E402

# A1: spätná lomka v názve položky nesmie pomenovať iný objekt
check(rc.bad_entry_name("a\\b") and not rc.bad_entry_name("a b"), "bad_entry_name odmieta „\\“")
for bad_path in ("a\\b", "a/b\\c", "\\x"):
    try:
        rc.clean_path(bad_path)
        check(False, f"clean_path nepreloží „\\“ na „/“ ({bad_path!r})")
    except rc.CloudError:
        check(True, f"clean_path nepreloží „\\“ na „/“ ({bad_path!r})")
for call_bad in (lambda: rc.join_path("a", "x\\y"), lambda: rc.parse_address("cloud://mys3/a\\b"), lambda: rc.format_address("mys3", "a\\b"),
                 lambda: rc.remote_spec("mys3", "a\\b")):
    try:
        call_bad()
        check(False, "adresa s „\\“ sa nezloží")
    except rc.CloudError:
        check(True, "adresa s „\\“ sa nezloží")
entries_bs, skipped_bs, _t = rc.parse_lsjson(json.dumps([{"Name": "a\\b", "IsDir": False}, {"Name": "ok", "IsDir": False}]))
check([e["name"] for e in entries_bs] == ["ok"] and skipped_bs == 1, "lsjson: položka s „\\“ sa započíta ako vynechaná")
import rsc_cloudui as ui  # noqa: E402

check([e["name"] for e in ui.listing_entries("mys3", "x", {"entries": [{"name": "a\\b", "dir": False, "size": 1}, {"name": "c", "dir": False, "size": 1}]})] == ["c"],
      "výpis pre panel: položka s „\\“ nedostane adresu")
if sys.platform != "win32":
    cloud, folder = new_cloud("backslash")
    cloud.add_s3("mys3", "Minio", "AK", "SK")
    odd = base / "odd"
    odd.mkdir()
    (odd / "a\\b.txt").write_text("x")
    before = len([e for e in log_of(folder) if "copyto" in e["argv"]])
    try:
        cloud.copy("up", str(odd / "a\\b.txt"), "mys3", "in")
        check(False, "nahranie miestneho súboru s „\\“ v názve sa odmietne")
    except rc.CloudError as problem:
        check("\\" in str(problem) and len([e for e in log_of(folder) if "copyto" in e["argv"]]) == before,
              "nahranie miestneho súboru s „\\“ v názve sa odmietne vetou a rclone sa nespustí")
    check(ui.existing_targets(cloud, "up", [str(odd / "a\\b.txt")], "in", "mys3") == [], "existing_targets: názov s „\\“ nepadne")
else:
    print("preskočené: miestne mená s „\\“ (vo Windowse je to oddeľovač priečinkov) (len POSIX)")

# A2: mená nebezpečné pre miestny súbor Windowsu
for unsafe in ("C:foo", "a:b", "con", "NUL.txt", "Aux.tar.gz", "com1", "LPT9.x", "COM¹", "x.", "x ", "a<b", "a|b", 'a"b', "a?b", "a*b", "a\\b", "", "con .txt"):
    check(rc.win_unsafe_name(unsafe), f"win_unsafe_name: {unsafe!r} je nebezpečné")
for safe_name in ("report.txt", "console.txt", "com10", "lpt10", "auxx", "a b", ".hidden", "ťažké.txt", "nul-x"):
    check(not rc.win_unsafe_name(safe_name), f"win_unsafe_name: {safe_name!r} je v poriadku")
def fake_walk(tree):
    def walker(root, followlinks=False):
        stack = [root]
        while stack:
            top = stack.pop()
            dirs, files = (list(x) for x in tree.get(top, ([], [])))
            yield top, dirs, files
            stack.extend(top + "\\" + d for d in dirs)
    return walker
tree_ok = {"C:\\dl\\f": (["sub"], ["a.txt"]), "C:\\dl\\f\\sub": ([], ["b.txt"])}
check(rc.audit_tree("C:\\dl\\f", ntpath, fake_walk(tree_ok), lambda p: p, True) == [], "audit_tree: bežný strom je v poriadku")
tree_bad = {"C:\\dl\\f": (["sub", "jct", "con"], ["a.txt", "LPT0", "x\u00b9.txt", "COM\u00b2", "ok.txt", "trail "]), "C:\\dl\\f\\sub": ([], ["b.txt"])}
reals = {"C:\\dl\\f\\jct": "D:\\elsewhere"}
found = rc.audit_tree("C:\\dl\\f", ntpath, fake_walk(tree_bad), lambda p: reals.get(p, p), True)
check(set(found) == {"jct", "con", "LPT0", "COM\u00b2", "trail"}, f"audit_tree: spojenie mimo cieľa, rezervované a zlé mená sa nahlásia ({found})")
found = rc.audit_tree("C:\\dl\\f", ntpath, fake_walk(tree_bad), lambda p: reals.get(p, p), False)
check(found == ["jct"], f"audit_tree bez Windowsu: len presmerovanie mimo cieľa ({found})")
class _OldNt:   # Windows 10 a Server 2022: abspath urobí z „…\\con“ zariadenie a relpath spadne; audit ho preto nesmie volať
    def __getattr__(self, name):
        return getattr(ntpath, name)
    def relpath(self, path, start=None):
        raise ValueError("path is on mount '\\\\\\\\.\\\\con', start on mount 'C:'")
found = rc.audit_tree("C:\\dl\\f", _OldNt(), fake_walk(tree_bad), lambda p: reals.get(p, "\\\\.\\con" if p.endswith("con") else p), True)
check(set(found) == {"jct", "con", "LPT0", "COM\u00b2", "trail"}, f"audit_tree: rezervované meno nahlási aj na Windows 10 ({found})")
found = rc.audit_tree("C:\\dl\\f\\", ntpath, fake_walk({"C:\\dl\\f\\": (["sub"], []), "C:\\dl\\f\\\\sub": ([], ["nul"])}), lambda p: p.replace("f\\\\", "f\\"), True)
check(found == ["sub\\nul"], f"audit_tree: cesta v podpriečinku, koreň s lomkou na konci ({found})")
reals2 = {"C:\\dl\\f\\sub": "C:\\dl\\other\\sub"}
check(rc.audit_tree("C:\\dl\\f", ntpath, fake_walk(tree_ok), lambda p: reals2.get(p, p), False) == ["sub"], "audit_tree: priečinok presmerovaný inam (aj v rámci disku) sa nahlási")
check(rc.win_unsafe_name("COM0") and rc.win_unsafe_name("lpt0.txt") and rc.win_unsafe_name("COM\u00b3") and rc.win_unsafe_name("LPT\u00b9.x") and not rc.win_unsafe_name("COM10"),
      "rezervované mená: COM0, LPT0 a horné indexy 1-3")
import tempfile as _tf
with _tf.TemporaryDirectory() as _td:   # skutočný súborový systém: odkaz mimo stromu sa nahlási
    _root = os.path.join(_td, "t"); os.makedirs(os.path.join(_root, "d")); open(os.path.join(_root, "d", "f"), "w").close()
    check(rc.audit_tree(_root, win=False) == [], "audit_tree: skutočný strom je v poriadku")
    if sys.platform != "win32":
        os.symlink(_td, os.path.join(_root, "out")); os.symlink(os.path.join(_root, "d"), os.path.join(_root, "inner"))
        check(sorted(rc.audit_tree(_root, win=False)) == ["inner", "out"], "audit_tree: odkazy sa nahlásia a nenasleduje sa do nich")
    else:
        print("preskočené: audit stromu so symbolickými odkazmi (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")
check(not rc.child_inside("C:\\dl", "C:\\dl\\..\\x", ntpath) and not rc.child_inside("C:\\dl", "D:\\dl\\x", ntpath)
      and not rc.child_inside("C:\\dl", "C:\\dl\\sub\\x", ntpath) and rc.child_inside("C:\\dl", "C:\\DL\\x.txt", ntpath)
      and rc.child_inside("C:\\", "C:\\x", ntpath) and rc.child_inside("/a/b", "/a/b/c", __import__("posixpath"))
      and not rc.child_inside("/a/b", "/a/b/../c", __import__("posixpath")), "child_inside (ntpath aj posixpath): len priamo v priečinku")
rc.CHECK_WIN_NAMES = True
try:
    for hostile_local in ("C:foo", "NUL", "x.", "a:b"):
        try:
            rc.local_child(str(base), hostile_local)
            check(False, f"local_child (Windows) odmietne {hostile_local!r}")
        except rc.CloudError:
            check(True, f"local_child (Windows) odmietne {hostile_local!r}")
    cloud, folder = new_cloud("winnames")
    cloud.add_s3("mys3", "Minio", "AK", "SK")
    canned(folder, "lsjson", {"out": json.dumps([{"Name": "C:foo", "IsDir": False, "Size": 3}])})
    dest_win = base / "dlwin"
    dest_win.mkdir()
    n_before = len([e for e in log_of(folder) if "copyto" in e["argv"]])
    try:
        cloud.copy("down", str(dest_win), "mys3", "C:foo")
        check(False, "stiahnutie objektu „C:foo“ na Windowse sa odmietne")
    except rc.CloudError:
        check(len([e for e in log_of(folder) if "copyto" in e["argv"]]) == n_before, "stiahnutie objektu „C:foo“ na Windowse sa odmietne pred spustením rclone")
    check(ui.existing_targets(cloud, "down", ["C:foo"], str(dest_win), "mys3") == [], "existing_targets: nebezpečné meno nepadne")
finally:
    rc.CHECK_WIN_NAMES = rc.ON_WINDOWS
check(rc.local_child(str(base), "C:foo".replace(":", "_")) == str(base) + os.sep + "C_foo", "local_child: bežné meno = priečinok + oddeľovač + meno")
if sys.platform != "win32":
    cloud, folder = new_cloud("dlsafe")
    cloud.add_s3("mys3", "Minio", "AK", "SK")
    canned(folder, "lsjson", {"out": json.dumps([{"Name": "f.txt", "IsDir": False, "Size": 3}])})
    dest_link = base / "dllink"
    dest_link.mkdir()
    os.symlink(base / "elsewhere", dest_link / "f.txt")
    n_before = len([e for e in log_of(folder) if "copyto" in e["argv"]])
    try:
        cloud.copy("down", str(dest_link), "mys3", "f.txt", overwrite=True)
        check(False, "cieľ, ktorý je odkaz, sa neprepíše")
    except rc.CloudError:
        check(len([e for e in log_of(folder) if "copyto" in e["argv"]]) == n_before, "cieľ, ktorý je odkaz, sa odmietne pred spustením rclone")
    check("--links" not in json.dumps([e["argv"] for e in log_of(folder)]) and "-l" not in [a for e in log_of(folder) for a in e["argv"]],
          "rclone sa nikdy nespúšťa s --links")
else:
    print("preskočené: cieľ sťahovania, ktorý je odkaz (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")

# A3: Windows – overenie, kto počúva na porte rcd (čistá logika + celý beh s lsof na POSIX)
table = struct.pack("<I", 2) + struct.pack("<6I", 2, 0x0100007F, 0x9A14, 0, 0, 4242) + struct.pack("<6I", 2, 0, 0x5000, 0, 0, 7)
rows = rc.parse_tcp_listeners(table)
check(rows == [(0x149A, 4242), (80, 7)], f"GetExtendedTcpTable: riadky (port v sieťovom poradí) sa prečítajú ({rows})")
check(rc.parse_tcp_listeners(b"") is None and rc.parse_tcp_listeners(struct.pack("<I", 5)) is None and rc.parse_tcp_listeners(struct.pack("<I", 10 ** 9)) is None,
      "GetExtendedTcpTable: poškodená tabuľka = None")
check(rc.listener_verdict([(5000, 42)], 5000, 42) and not rc.listener_verdict([(5000, 42)], 5000, 43)
      and not rc.listener_verdict([(5000, 42), (5000, 99)], 5000, 42) and not rc.listener_verdict([(5000, 99), (5000, 42)], 5000, 42)
      and not rc.listener_verdict([], 5000, 42) and not rc.listener_verdict(None, 5000, 42) and rc.listener_verdict([(1, 9), (5000, 42)], 5000, 42),
      "listener_verdict: presne jeden poslucháč a je to náš pid")
ctable = struct.pack("<I", 2) + struct.pack("<6I", 5, 0x0100007F, 0x9A14, 0x0100007F, 0x3CC3, 4242) + struct.pack("<6I", 5, 0x0100007F, 0x3CC3, 0x0100007F, 0x9A14, 77)
crows = rc.parse_tcp_connections(ctable)
check(crows == [(0x149A, 0xC33C, 4242), (0xC33C, 0x149A, 77)], f"GetExtendedTcpTable (spojenia): lokálny a vzdialený port a pid ({crows})")
check(rc.parse_tcp_connections(b"") is None and rc.parse_tcp_connections(struct.pack("<I", 9)) is None, "GetExtendedTcpTable (spojenia): poškodená tabuľka = None")
srv_side = [(5000, 40000, 42), (40000, 5000, 77)]   # server (rcd, pid 42) vidí náš port 40000; klient (my, pid 77) opačne
check(rc.connection_verdict(srv_side, 5000, 40000, 42) and not rc.connection_verdict(srv_side, 5000, 40000, 77)
      and not rc.connection_verdict([(5000, 40000, 99)], 5000, 40000, 42)
      and not rc.connection_verdict([(5000, 40000, 42), (5000, 40000, 99)], 5000, 40000, 42)
      and not rc.connection_verdict([], 5000, 40000, 42) and not rc.connection_verdict(None, 5000, 40000, 42)
      and not rc.connection_verdict([(5000, 40001, 42)], 5000, 40000, 42),
      "connection_verdict: server strana TEJTO spojky patrí presne nášmu pid (cudzí, dvojitý, chýbajúci riadok = odmietnuť)")
lsof = shutil.which("lsof")
if lsof and sys.platform != "win32":
    def lsof_table():
        out = subprocess.run([lsof, "-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pn"], capture_output=True, text=True).stdout
        result_rows, current = [], None
        for line in out.splitlines():
            if line.startswith("p"):
                current = int(line[1:])
            elif line.startswith("n") and ":" in line and current is not None:
                result_rows.append((int(line.rsplit(":", 1)[1]), current))
        return result_rows
    real_table, real_start = rc.listener_table, rc.RcSession.START_TIMEOUT
    rc.CHECK_LISTENER_OWNER = True
    rc.RcSession.START_TIMEOUT = 12.0
    try:
        cloud, folder = new_cloud("owner")
        rc.listener_table = lsof_table
        def lsof_connections():
            out = subprocess.run([lsof, "-nP", "-iTCP", "-sTCP:ESTABLISHED", "-F", "pn"], capture_output=True, text=True).stdout
            result_rows, current = [], None
            for line in out.splitlines():
                if line.startswith("p"):
                    current = int(line[1:])
                elif line.startswith("n") and "->" in line and current is not None:
                    left, right = line[1:].split("->")
                    result_rows.append((int(left.rsplit(":", 1)[1]), int(right.rsplit(":", 1)[1]), current))
            return result_rows
        real_conn = rc.connection_table
        rc.connection_table = lsof_connections
        cloud.rc_create("own1", "s3", {"secret_access_key": "OWNERSECRET-1"}, use_tcp=True)
        check(cloud.exists("own1"), "TCP rcd: poslucháč patrí nášmu potomkovi, spojenie prebehne")
        squat = lambda: lsof_table() + [(port, 1) for port, pid in lsof_table() if pid != os.getpid()][:0]   # noqa: E731
        def squatted():
            found = lsof_table()
            return found + [(port, pid + 1000000) for port, pid in found if "rclone" in str(pid) or True][:0] + [(p, 99999999) for p, _pid in found if p not in (0,)][:50]
        # spojenie: server strana našej spojky musí patriť nášmu potomkovi; výmena poslucháča po kontrole poslucháča sa zachytí
        try:
            cloud.rc_create("own1b", "s3", {"secret_access_key": "OWNERSECRET-1B"}, use_tcp=True)
            check(cloud.exists("own1b"), "TCP rcd: server strana spojky patrí nášmu potomkovi, tajomstvo ide")
            rc.connection_table = lambda: [(a, b, pid + 1000000) for a, b, pid in lsof_connections()]
            (folder / "fake" / "rc_body.jsonl").unlink(missing_ok=True)
            try:
                cloud.rc_create("own1c", "s3", {"secret_access_key": "OWNERSECRET-1C"}, use_tcp=True)
                check(False, "TCP rcd: cudzia server strana spojky = odmietnutie")
            except rc.CloudError:
                check(not (folder / "fake" / "rc_body.jsonl").exists(), "TCP rcd: ak server strana spojky nepatrí nášmu potomkovi, tajomstvo nikam nešlo")
            rc.connection_table = lambda: None
            try:
                cloud.rc_create("own1d", "s3", {"secret_access_key": "OWNERSECRET-1D"}, use_tcp=True)
                check(False, "TCP rcd: nečitateľná tabuľka spojení = odmietnutie")
            except rc.CloudError:
                check(True, "TCP rcd: nečitateľná tabuľka spojení = odmietnutie")
        finally:
            rc.connection_table = lsof_connections
        rc.listener_table = squatted
        (folder / "fake" / "rc_body.jsonl").unlink(missing_ok=True)
        try:
            cloud.rc_create("own2", "s3", {"secret_access_key": "OWNERSECRET-2"}, use_tcp=True)
            check(False, "TCP rcd: ďalší poslucháč na porte = odmietnutie")
        except rc.CloudError:
            check(not (folder / "fake" / "rc_body.jsonl").exists(), "TCP rcd: pri cudzom poslucháčovi na porte tajomstvo nikam nešlo")
    finally:
        rc.CHECK_LISTENER_OWNER, rc.listener_table, rc.RcSession.START_TIMEOUT = rc.ON_WINDOWS, real_table, real_start
        rc.connection_table = real_conn
else:
    print("skip  lsof sa nenašiel: beh s overením poslucháča sa preskočil")

# B1: Ctrl-C / SIGTERM ako výnimka v čakacej slučke zabije rclone
if sys.platform != "win32":
    pid_file = base / "long.pid"
    long_script = base / "long.py"
    long_script.write_text(f"import os, time\nopen({str(pid_file)!r}, 'w').write(str(os.getpid()))\ntime.sleep(60)\n")

    class Interrupting:
        def __init__(self):
            self.calls = 0

        def is_set(self):
            self.calls += 1
            if self.calls > 5 and pid_file.exists():
                raise KeyboardInterrupt
            return False
    try:
        rc.run_process([sys.executable, str(long_script)], rc.child_env(), 60, cancel=Interrupting())
        check(False, "KeyboardInterrupt v run_process sa prepošle")
    except KeyboardInterrupt:
        check(True, "KeyboardInterrupt v run_process sa prepošle")
    time.sleep(0.3)
    long_pid = int(pid_file.read_text())
    try:
        os.kill(long_pid, 0)
        alive = True
    except OSError:
        alive = False
    check(not alive, "po KeyboardInterrupt sa rclone (potomok) zabil")
else:
    print("preskočené: Ctrl+C a SIGTERM v čakacej slučke (POSIX signály a skupiny procesov) (len POSIX)")

# B4: Linux: potomok dostane SIGKILL, keď zanikne rodič (cez `setpriv --pdeathsig KILL`, nie preexec_fn; inde prázdna predpona)
pdeath = rc.death_prefix()
check(sys.platform.startswith("linux") or pdeath == [], "death_prefix: mimo Linuxu prázdna")
check(not hasattr(rc, "parent_death_signal") and '["preexec_fn"]' not in inspect.getsource(rc) and "preexec_fn=" not in inspect.getsource(rc),
      "rsc_cloud.py nepoužíva preexec_fn (proces má vlákna)")
if sys.platform.startswith("linux") and pdeath:
    probe_file = base / "pdeath.txt"
    parent_script = base / "pdeath_parent.py"
    child_code = "import os, time\nopen(%r, 'w').write(str(os.getpid()))\ntime.sleep(60)\n" % str(probe_file)
    parent_script.write_text(
        "import os, sys, subprocess, time\nsys.path.insert(0, %r)\nimport rsc_cloud as rc\n"
        "child = subprocess.Popen(rc.death_prefix() + [sys.executable, '-c', %r], start_new_session=True)\n"
        "end = time.time() + 30\nwhile not os.path.exists(%r) and time.time() < end:\n    time.sleep(0.05)\n"
        "time.sleep(0.5)\nos._exit(0)\n" % (str(HERE), child_code, str(probe_file)))
    subprocess.run([sys.executable, str(parent_script)], timeout=30)
    orphan_pid = int(probe_file.read_text()) if probe_file.exists() else 0

    def _orphan_running() -> bool:
        # zabitý potomok, ktorého nikto neuprace (init bez reapovania), ostane ako zombie: ten už nebeží
        try:
            os.kill(orphan_pid, 0)
            return Path(f"/proc/{orphan_pid}/stat").read_text().rsplit(")", 1)[1].split()[0] != "Z"
        except OSError:
            return False
    for _ in range(100):
        orphan_alive = _orphan_running()
        if not orphan_alive:
            break
        time.sleep(0.1)
    _state = ""
    try:
        _state = Path(f"/proc/{orphan_pid}/stat").read_text().rsplit(")", 1)[1].split()[0]
    except (OSError, IndexError):
        pass
    check(orphan_pid > 0 and not orphan_alive, f"Linux: potomok neprežije zánik rodiča (setpriv --pdeathsig) [pid {orphan_pid}, stav {_state or '-'}]")

# zámky pri nastavovaní: čakajúci čaká dlhšie, než môže držiteľ držať; čakanie je ohraničené a dá sa zrušiť
check(rc.LOCK_WAIT > rc.LOCK_HOLD_MAX >= 90 + rc.ENCRYPT_TIMEOUT and rc.ENCRYPT_TIMEOUT <= 30, "zámok: čakanie je dlhšie než najdlhšie držanie")
lock_dir = base / "locktest"
lock_dir.mkdir()
with rc._file_lock(lock_dir / ".lock"):
    t0 = time.monotonic()
    try:
        with rc._file_lock(lock_dir / ".lock", wait=0.4):
            check(False, "zámok súboru: druhý čakajúci vyprší")
    except rc.CloudError as problem:
        check("Iný proces" in str(problem) and 0.3 < time.monotonic() - t0 < 5, f"zámok súboru: čakajúci vyprší s jasnou vetou ({problem})")
    cancel_lock = threading.Event()
    threading.Timer(0.3, cancel_lock.set).start()
    t0 = time.monotonic()
    try:
        with rc._file_lock(lock_dir / ".lock", wait=30, cancel=cancel_lock):
            check(False, "zámok súboru: zrušenie preruší čakanie")
    except rc.Cancelled:
        check(time.monotonic() - t0 < 5, "zámok súboru: zrušenie preruší čakanie rýchlo")
cloud_l, folder_l = new_cloud("lockwait")
with cloud_l._lock:
    t0 = time.monotonic()
    try:
        cloud_l.ensure_config(wait=0.2, hold=0)
        check(False, "zámok vlákien: čakajúci vyprší")
    except rc.CloudError as problem:
        check("Iný proces" in str(problem), "zámok vlákien: čakanie je ohraničené a veta je jasná")
    cancel_lock = threading.Event()
    threading.Timer(0.3, cancel_lock.set).start()
    t0 = time.monotonic()
    try:
        cloud_l.ensure_config(cancel_lock)
        check(False, "zámok vlákien: zrušenie preruší čakanie")
    except rc.Cancelled:
        check(time.monotonic() - t0 < 5, "zámok vlákien: zrušenie preruší čakanie rýchlo")

# B2: premenovanie na zhodu bez ohľadu na veľkosť písmen a normalizáciu Unicode
cloud, folder = new_cloud("renamecase")
cloud.add_s3("mys3", "Minio", "AK", "SK")
canned(folder, "lsjson", {"out": json.dumps([{"Name": "Report.TXT", "IsDir": False, "Size": 1}, {"Name": "caf\u00e9.txt", "IsDir": False, "Size": 1},
                                             {"Name": "a.txt", "IsDir": False, "Size": 1}])})
for target_name, why in (("report.txt", "iná veľkosť písmen"), ("cafe\u0301.txt", "rozložený zápis é"), ("Café.TXT", "iná veľkosť + normalizácia")):
    n_before = len([e for e in log_of(folder) if "moveto" in e["argv"]])
    try:
        cloud.rename("mys3", "d/a.txt", target_name)
        check(False, f"premenovanie na existujúce meno ({why}) sa odmietne")
    except rc.CloudError:
        check(len([e for e in log_of(folder) if "moveto" in e["argv"]]) == n_before, f"premenovanie na existujúce meno ({why}) sa odmietne bez moveto")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"], "CaseInsensitive": True})})
n_before = len([e for e in log_of(folder) if "moveto" in e["argv"]])
try:
    cloud.rename("mys3", "d/a.txt", "A.txt")
    check(False, "zmena len veľkosti písmen na nerozlišujúcom úložisku sa odmietne")
except rc.CloudError:
    check(len([e for e in log_of(folder) if "moveto" in e["argv"]]) == n_before, "zmena len veľkosti písmen na nerozlišujúcom úložisku sa odmietne")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"], "CaseInsensitive": False})})
cloud.rename("mys3", "d/a.txt", "A.txt")
check([e["argv"] for e in log_of(folder) if "moveto" in e["argv"]][-1][-2:] == ["mys3:d/a.txt", "mys3:d/A.txt"], "zmena veľkosti písmen na rozlišujúcom úložisku prebehne")
canned(folder, "features", {"out": json.dumps({"Hashes": ["md5"]})})
try:
    cloud.rename("mys3", "d/a.txt", "A.txt")
    check(False, "zmena veľkosti písmen pri neznámej vlastnosti úložiska sa odmietne")
except rc.CloudError:
    check(True, "zmena veľkosti písmen pri neznámej vlastnosti úložiska sa odmietne")
cloud.rename("mys3", "d/a.txt", "other.txt")

# B3: dôvera v rclone – každý nadradený priečinok a každý odkaz v reťazci
if sys.platform != "win32":
    tdir = base / "chain"
    (tdir / "open" / "inner").mkdir(parents=True)
    for part in (tdir, tdir / "open", tdir / "open" / "inner"):
        os.chmod(part, 0o755)
    binary2 = tdir / "open" / "inner" / "rclone"
    shutil.copy(script, binary2)
    os.chmod(binary2, 0o755)
    check(rc._usable(str(binary2)), "reťaz priečinkov: bežné práva sa prijmú")
    os.chmod(tdir / "open", 0o777)
    check(not rc._usable(str(binary2)), "nadradený priečinok zapisovateľný pre všetkých (bez sticky) sa odmietne, hoci priamy rodič je v poriadku")
    os.chmod(tdir / "open", 0o1777)
    check(rc._usable(str(binary2)) is False or os.stat(tdir / "open").st_uid == 0, "nadradený sticky priečinok, ktorý nevlastní root, sa odmietne")
    os.chmod(tdir / "open", 0o775)
    check(not rc._usable(str(binary2)), "nadradený priečinok zapisovateľný pre skupinu (nevlastní ho root) sa odmietne")
    os.chmod(tdir / "open", 0o755)
    check(not rc._usable(str(binary2), uid=os.getuid() + 4321), "nadradené priečinky cudzieho používateľa sa odmietnu")
    # reťaz odkazov: odkaz -> odkaz -> program; druhý odkaz leží v priečinku zapisovateľnom pre skupinu
    hop_dir = tdir / "hops"
    hop_dir.mkdir()
    os.chmod(hop_dir, 0o755)
    os.symlink(binary2, hop_dir / "second")
    os.symlink(hop_dir / "second", tdir / "first")
    check(rc._usable(str(tdir / "first")), "reťaz odkazov v dôveryhodných priečinkoch sa prijme")
    os.chmod(hop_dir, 0o775)
    check(not rc._usable(str(tdir / "first")), "odkaz uprostred reťaze v priečinku zapisovateľnom pre skupinu sa odmietne")
    os.chmod(hop_dir, 0o755)
    check(not rc._link_chain_trusted(str(tdir / "first"), os.getuid() + 4321), "odkaz, ktorý patrí cudziemu, sa odmietne")
else:
    print("preskočené: reťaz priečinkov a odkazov podľa POSIX práv (Windows nemá POSIX práva súborov; ACL sa overujú v toolupdates_selftest.py) (len POSIX)")
# Windows: dôveryhodné sú len %ProgramFiles% a profil používateľa (čistá logika, bez ACL)
pf, profile, tools = base / "pf", base / "profile", base / "tools"
for folder_ in (pf, profile, tools):
    (folder_ / "rclone").mkdir(parents=True)
saved_env = {k: os.environ.get(k) for k in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA", "USERPROFILE")}
os.environ.update({"ProgramFiles": str(pf), "ProgramFiles(x86)": "", "LOCALAPPDATA": str(profile / "AppData"), "USERPROFILE": str(profile)})
try:
    check(rc._windows_trusted(str(pf / "rclone" / "rclone.exe")) and rc._windows_trusted(str(profile / "scoop" / "rclone.exe"))
          and not rc._windows_trusted(str(tools / "rclone" / "rclone.exe")) and not rc._windows_trusted(str(pf)),
          "Windows: dôveryhodné sú Program Files a profil používateľa, C:\\tools nie")
finally:
    for key, value in saved_env.items():
        if value is None:
            os.environ.pop(key, None)
        else:
            os.environ[key] = value

# B5: dva procesy naraz pri prvom spustení: jedno heslo, jedna konfigurácia
script5, folder5 = make_fake("twoproc")
os.environ["FAKE_DIR"] = str(folder5 / "fake")


class SlowKeys(Keys):
    def set(self, account, password):
        time.sleep(0.4)
        return super().set(account, password)


shared_keys = SlowKeys()
shared_dir = folder5 / "cloud"
two = [rc.Cloud(shared_dir, shared_keys, script5, test_override=True) for _ in range(2)]
threads5 = [threading.Thread(target=c.ensure_config) for c in two]
for t5 in threads5:
    t5.start()
for t5 in threads5:
    t5.join(60)
setups = [e for e in log_of(folder5) if "encryption" in e["argv"]]
check(len(setups) == 1 and two[0].password(False) == two[1].password(False) == (folder5 / "fake" / "pass").read_text(),
      f"dva Cloud naraz: jedno heslo a jedno šifrovanie ({len(setups)})")
# zlyhanie šifrovania nesmie zmazať existujúcu konfiguráciu
cloud6, folder6 = new_cloud("keepconf")
(folder6 / "bin" / RCLONE).write_text((folder6 / "bin" / RCLONE).read_text().replace("RCLONE_ENCRYPT_V0:", "PLAIN:"))
rc.private_dir(cloud6.dir)
cloud6.config.write_text("[mine]\ntype = s3\n")
os.chmod(cloud6.config, 0o600)
try:
    cloud6.ensure_config()
except rc.CloudError:
    pass
check(cloud6.config.exists(),
      "zlyhanie šifrovania nezmaže existujúcu konfiguráciu")

# B7: chyba pri zakladaní zdroja nikdy neobsahuje odoslané hodnoty
cloud7, folder7 = new_cloud("mask")
fake7 = (folder7 / "bin" / RCLONE).read_text().replace('if self.path in ("/config/create", "/config/update"):',
    'if self.path == "/config/create" and canned("rcd").get("fail"):\n                msg = canned("rcd")["fail"] % tuple(json.loads(body)["parameters"].values())\n                raw = json.dumps({"error": msg}).encode(); self.send_response(500); self.send_header("Content-Length", str(len(raw))); self.end_headers(); self.wfile.write(raw); return\n            if self.path in ("/config/create", "/config/update"):', 1)
(folder7 / "bin" / RCLONE).write_text(fake7)
canned(folder7, "rcd", {"fail": "bad keys id=%s user=%s pw=%s"})
try:
    cloud7.add_login("pdrive", "protondrive", "someone.name@proton.me", "Hunter2-Hunter2", "123456")
    check(False, "chyba pri zakladaní zdroja sa ohlási")
except rc.CloudError as problem:
    text7 = str(problem)
    check("someone.name" not in text7 and "Hunter2" not in text7 and "123456" not in text7, f"chyba rcd neobsahuje odoslané hodnoty ({text7})")
check(rc.mask_values("abc SECRETVAL def", ["SECRETVAL", "ab", None]) == "abc *** def", "mask_values zakryje hodnoty a krátke ignoruje")

# B9 (jadro): otázka o hesle alebo kóde je „secret“ a nenesie predvolenú hodnotu
q1 = rc.Cloud.question_of({"Name": "password", "Help": "Enter pw", "Type": "string", "DefaultStr": "dflt", "IsPassword": True})
q2 = rc.Cloud.question_of({"Name": "2fa_code", "Help": "code", "Type": "string", "DefaultStr": "x"})
q3 = rc.Cloud.question_of({"Name": "drive_id", "Help": "which", "Type": "string", "DefaultStr": "d1", "Examples": [{"Value": "d1", "Help": "one"}]})
def _is_secret(n):
    return rc.Cloud.question_of({"Name": n, "Help": "h", "Type": "string", "DefaultStr": "x"})["secret"]
check(all(_is_secret(n) for n in ("pass", "client_secret", "authCode", "otp", "Pin", "refresh-token", "passphrase", "2fa"))
      and not any(_is_secret(n) for n in ("encoding", "pinned", "decode", "compass", "drive_id", "tokenizer", "spinner", "region")),
      "otázka: tajné sú len celé slová (pass, token, code…), „encoding“ nie je tajné")
check(q1["secret"] and q1["default"] == "" and q2["secret"] and not q3["secret"] and q3["default"] == "d1", "otázka na heslo/kód je označená ako tajná, bez predvolenej hodnoty")

# B6: cloud-serve – čísla požiadaviek a strop úloh
cloud, folder = new_cloud("servecap")
cloud.add_s3("mys3", "Minio", "AK", "SK")
canned(folder, "copy", {"ticks": 300, "tick": 0.1})
canned(folder, "lsjson", {"out": "[]"})
engine = rscc.cloud_engine()
reader8, writer8 = os.pipe()
stdout8 = Out()
server8 = rscc.CloudServe(os.fdopen(reader8, "rb"), stdout8, engine, cloud)
server8.MAX_JOBS = 3
cap_requests = [{"cmd": "copy", "id": 7, "direction": "up", "local": str(work / "plain.txt"), "remote": "mys3", "path": "z"},
                {"cmd": "copy", "id": 7, "direction": "up", "local": str(work / "plain.txt"), "remote": "mys3", "path": "z"},   # rovnaké číslo
                {"cmd": "ls", "remote": "mys3", "path": ""},                                  # bez čísla
                {"cmd": "ls", "id": 0, "remote": "mys3", "path": ""},                         # číslo 0
                {"cmd": "ls", "id": True, "remote": "mys3", "path": ""},                      # bool nie je číslo
                {"cmd": "about", "id": 8, "remote": "mys3"}, {"cmd": "about", "id": 9, "remote": "mys3"},
                {"cmd": "about", "id": 10, "remote": "mys3"}]
os.write(writer8, ("\n".join(json.dumps(r) for r in cap_requests) + "\n").encode())
threading.Timer(2.5, lambda: os.write(writer8, b'{"cmd":"stop"}\n{"cmd":"quit"}\n')).start()
server8.run()
os.close(writer8)
events8 = [json.loads(line) for line in stdout8.getvalue().splitlines()]
errors8 = [e for e in events8 if e.get("event") == "error"]
check(len(errors8) == 4, f"cloud-serve: zdvojené, chýbajúce, nulové a bool číslo požiadavky = chyba ({len(errors8)})")
check(not any(e.get("event") == "failed" and e.get("id") == 7 and not e.get("cancelled") for e in events8), "cloud-serve: zdvojené číslo nepoškodí bežiacu úlohu")
check(any(e.get("event") == "failed" and e.get("id") in (8, 9, 10) and not e.get("cancelled") for e in events8), "cloud-serve: nad strop úloh (3) sa žiadosť odmietne s číslom")


# B9: zrušenie pri pridávaní cez kľúče (S3, Proton) zabije rcd a nezanechá zdroj
cloud9, folder9 = new_cloud("addcancel")
fake9 = (folder9 / "bin" / RCLONE).read_text().replace('if self.path in ("/config/create", "/config/update"):',
    'if self.path == "/config/create" and canned("rcd").get("delay"):\n                time.sleep(canned("rcd")["delay"])\n            if self.path in ("/config/create", "/config/update"):', 1)
(folder9 / "bin" / RCLONE).write_text(fake9)
canned(folder9, "rcd", {"delay": 30})
stop9 = threading.Event()
box9: dict = {}


def add9() -> None:
    try:
        cloud9.add_s3("hung", "Minio", "AK12345", "SECRET-VALUE-1", cancel=stop9)
        box9["r"] = "done"
    except rc.Cancelled:
        box9["r"] = "cancelled"
    except rc.CloudError as problem:
        box9["r"] = f"error {problem}"


thread9 = threading.Thread(target=add9)
started9 = time.monotonic()
thread9.start()
time.sleep(1.2)
stop9.set()
thread9.join(20)
check(box9.get("r") == "cancelled" and time.monotonic() - started9 < 15 and not cloud9.exists("hung"), f"zrušenie add_s3 počas čakania na rcd: rýchlo a bez zdroja ({box9})")

# tvrdé zrušenie jednej úlohy: zabije sa len jej rcd, rcd druhej úlohy beží ďalej
cloud_h, folder_h = new_cloud("hardcancel")
cloud_h.add_s3("mys3", "Minio", "AK", "SK")
ev_a, ev_b = threading.Event(), threading.Event()
with cloud_h.rcd_session(cancel=ev_a) as sess_a, cloud_h.rcd_session(cancel=ev_b) as sess_b:
    check(sess_a.process.poll() is None and sess_b.process.poll() is None, "dva rcd bežia")
    t0 = time.monotonic()
    check(cloud_h.hard_cancel(ev_a) is True and ev_a.is_set(), "hard_cancel: úloha A dostane zrušenie a jej rcd sa zabije")
    for _ in range(50):
        if sess_a.process.poll() is not None:
            break
        time.sleep(0.05)
    check(sess_a.process.poll() is not None and time.monotonic() - t0 < 3 and sess_b.process.poll() is None and not ev_b.is_set(),
          "hard_cancel: zabil sa len rcd tejto úlohy, druhý beží ďalej")
    check(cloud_h.hard_cancel(threading.Event()) is False, "hard_cancel: neznáma úloha nič nezabije")
check(not cloud_h._sessions, "hard_cancel: po skončení sa zoznam bežiacich rcd vyprázdni")

# B7: „MENO:x“, keď existuje aj miestna položka s týmto názvom, je dvojznačné
amb_dir = base / "amb"
amb_dir.mkdir()
(amb_dir / "mys3:x").write_text("local")
saved_cwd = os.getcwd()
os.chdir(amb_dir)
try:
    check(rscc.cloud_split("mys3:x", {"mys3"}) == ("mys3", "x") and rscc.cloud_split("mys3:y", {"mys3"}, True) == ("mys3", "y"),
          "cloud_split: bez miestnej položky je „MENO:cesta“ cloud")
    try:
        rscc.cloud_split("mys3:x", {"mys3"}, True)
        check(False, "cloud_split: dvojznačné „MENO:x“ sa odmietne")
    except rscc.UsageError:
        check(True, "cloud_split: dvojznačné „MENO:x“ sa odmietne")
    check(rscc.cloud_split("cloud://mys3/x", {"mys3"}, True) == ("mys3", "x"), "cloud_split: cloud://MENO/cesta je vždy jasné")
finally:
    os.chdir(saved_cwd)

# --- skutočný rclone (voliteľne) ------------------------------------------------------------------------------------------
rc._usable = real_usable
real = os.environ.get("RSC_TEST_RCLONE") or rc.find_rclone()
if not real or not os.path.isfile(real):
    print("skip  skutočný rclone sa nenašiel (nastavte RSC_TEST_RCLONE=/cesta/k/rclone): okruh proti `rclone serve s3` sa preskočil")
else:
    version = rc.parse_version(subprocess.run([real, "version"], capture_output=True, text=True, env=rc.child_env()).stdout)
    if version < rc.MIN_VERSION:
        print(f"skip  rclone {version} je starší než {rc.MIN_VERSION}")
    else:
        top = base / "real"
        (top / "srv" / "bucket").mkdir(parents=True)
        port = rc.free_port()
        srv = subprocess.Popen([real, "serve", "s3", str(top / "srv"), "--addr", f"127.0.0.1:{port}", "--auth-key", "AKIATESTKEY,SecretTestKey123"],
                               stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
                               env=rc.child_env())
        try:
            for _ in range(50):
                try:
                    import socket
                    socket.create_connection(("127.0.0.1", port), 0.2).close()
                    break
                except OSError:
                    time.sleep(0.2)
            keys = Keys()
            cloud = rc.Cloud(top / "cloud", keys, real, test_override=True)
            cloud.add_s3("tests3", "Other", "AKIATESTKEY", "SecretTestKey123", f"http://127.0.0.1:{port}")
            raw = open(cloud.config, "rb").read()
            check(b"SecretTestKey123" not in raw and b"AKIATESTKEY" not in raw and cloud.config_state() == "encrypted", "skutočný rclone: konfigurácia je zašifrovaná, kľúče v súbore nie sú čitateľné")
            if sys.platform != "win32":
                check(stat.S_IMODE(os.stat(cloud.config).st_mode) == 0o600, "skutočný rclone: konfigurácia má 0600")
            else:
                print("preskočené: skutočný rclone: práva 0600 (Windows nemá POSIX práva súborov) (len POSIX)")
            cloud.rc_create("tcpreal", "s3", {"provider": "Other", "access_key_id": "A", "secret_access_key": "S"}, use_tcp=True)
            check(cloud.exists("tcpreal"), "skutočný rclone: rcd cez TCP (port vyberie rclone) založí zdroj")
            cloud.remove("tcpreal")
            check([r["name"] for r in cloud.remotes()] == ["tests3"], "skutočný rclone: listremotes")
            # iný objekt Cloud s heslom z kľúčenky číta tú istú konfiguráciu
            again = rc.Cloud(top / "cloud", keys, real, test_override=True)
            check([r["name"] for r in again.remotes()] == ["tests3"], "skutočný rclone: druhý objekt číta šifrovanú konfiguráciu")
            wrong = rc.Cloud(top / "cloud", Keys(), real, test_override=True)
            wrong._password = "wrong-password"
            try:
                wrong.remotes()
                check(False, "zlé heslo konfigurácie sa odmietne")
            except rc.CloudError:
                check(True, "skutočný rclone: zlé heslo ku konfigurácii sa odmietne")
            check([e["name"] for e in cloud.list_dir("tests3", "")["entries"]] == ["bucket"], "skutočný rclone: výpis koreňa (vedrá)")
            cloud.mkdir("tests3", "bucket/docs")
            local = top / "local"
            (local / "sub").mkdir(parents=True)
            (local / "a.txt").write_text("hello" * 1000)
            (local / "sub" / "b.txt").write_text("b")
            hostile_files = ["-dash.txt", "co:lon.txt", "sp ace  x.txt", "ünï.txt", "[br]*?.txt", "--version"]
            for hf in hostile_files:
                (local / hf).write_text("h:" + hf)
            res = cloud.copy("up", str(local / "a.txt"), "tests3", "bucket/docs")
            check(res["verify"]["state"] == "verified" and res["bytes"] == 5000, f"skutočný rclone: nahratie súboru + overenie kontrolným súčtom ({res})")
            res = cloud.copy("up", str(local), "tests3", "bucket/docs")
            check(res["verify"]["state"] == "verified", f"skutočný rclone: nahratie priečinka + overenie ({res['verify']['state']})")
            names_up = sorted(e["name"] for e in cloud.list_dir("tests3", "bucket/docs/local")["entries"])
            check(all(h in names_up for h in hostile_files), f"skutočný rclone: nepriateľské mená súborov sa nahrali ({names_up})")
            for hf in ("-dash.txt", "co:lon.txt", "--version", "[br]*?.txt"):
                single = cloud.copy("up", str(local / hf), "tests3", "bucket/single")
                check(single["verify"]["state"] == "verified", f"skutočný rclone: súbor {hf!r} sa nahrá a overí")
            dl = top / "dl"
            dl.mkdir()
            res = cloud.copy("down", str(dl), "tests3", "bucket/docs/local")
            check((dl / "local" / "a.txt").read_text() == "hello" * 1000 and (dl / "local" / "sub" / "b.txt").exists() and res["verify"]["state"] == "verified",
                  "skutočný rclone: stiahnutie priečinka + overenie")
            res = cloud.copy("down", str(dl), "tests3", "bucket/single/co:lon.txt")
            check((dl / "co:lon.txt").read_text() == "h:co:lon.txt", "skutočný rclone: stiahnutie súboru s dvojbodkou v mene")
            # neprepíše bez overwrite
            (dl / "co:lon.txt").write_text("changed")
            cloud.copy("down", str(dl), "tests3", "bucket/single/co:lon.txt", verify=False)
            check((dl / "co:lon.txt").read_text() == "changed", "skutočný rclone: existujúci súbor sa bez overwrite neprepíše")
            cloud.copy("down", str(dl), "tests3", "bucket/single/co:lon.txt", overwrite=True, verify=False)
            check((dl / "co:lon.txt").read_text() == "h:co:lon.txt", "skutočný rclone: s overwrite sa prepíše")
            # overenie odhalí poškodenie na strane servera (rovnaká veľkosť, iný obsah)
            stored = top / "srv" / "bucket" / "docs" / "a.txt"
            stored.write_text("J" * 5000)
            check(cloud.verify("tests3", str(local), "tests3:bucket/docs", str(local / "a.txt"), "tests3:bucket/docs/a.txt", "a.txt", False)["state"] == "mismatch",
                  "skutočný rclone: overenie odhalí poškodený súbor rovnakej veľkosti")
            check(cloud.stat("tests3", "bucket/docs/a.txt")["dir"] is False and cloud.stat("tests3", "bucket/docs/nope") is None and cloud.stat("tests3", "bucket/docs")["dir"], "skutočný rclone: stat súboru, chýbajúcej položky, priečinka")
            cloud.rename("tests3", "bucket/docs/a.txt", "renamed.txt")
            listing = [e["name"] for e in cloud.list_dir("tests3", "bucket/docs")["entries"]]
            check("renamed.txt" in listing and "a.txt" not in listing, "skutočný rclone: premenovanie")
            try:
                cloud.rename("tests3", "bucket/docs/renamed.txt", "local")
                check(False, "premenovanie na existujúci priečinok sa odmietne")
            except rc.CloudError:
                check(True, "skutočný rclone: premenovanie na existujúce meno sa odmietne")
            check(cloud.about("tests3") is None or isinstance(cloud.about("tests3"), dict), "skutočný rclone: about nezhodí")
            check(cloud.hashes("tests3") == ["md5"], f"skutočný rclone: S3 má md5 ({cloud.hashes('tests3')})")
            # viaczložkové nahratie (znížený upload cutoff): kontrolný súčet S3 je klientské metadátum, preto sa overuje sťahovaním dát
            cloud.rc_create("mp3", "s3", {"provider": "Other", "access_key_id": "AKIATESTKEY", "secret_access_key": "SecretTestKey123",
                                          "endpoint": f"http://127.0.0.1:{port}", "upload_cutoff": "5M", "chunk_size": "5M"})
            multipart = top / "multipart.bin"
            multipart.write_bytes(os.urandom(12 * 1000 * 1000))
            res = cloud.copy("up", str(multipart), "mp3", "bucket/mp")
            check(res["verify"]["state"] == "verified" and "stiahli" in res["verify"]["detail"], f"skutočný rclone: viaczložkové nahratie (12 MB nad cutoff 5 MB) sa overí sťahovaním ({res['verify']})")
            (top / "srv" / "bucket" / "mp" / "multipart.bin").write_bytes(b"\0" * (12 * 1000 * 1000))
            check(cloud.verify("mp3", str(top), "mp3:bucket/mp", str(multipart), "mp3:bucket/mp/multipart.bin", "multipart.bin", False)["state"] == "mismatch",
                  "skutočný rclone: poškodený viaczložkový súbor rovnakej veľkosti sa pri overení sťahovaním odhalí")
            check(cloud.count_items("mp3:bucket/mp") == (1, 12 * 1000 * 1000), "skutočný rclone: `size --json` dá počet a bajty")
            check(cloud.count_items(str(multipart)) == (1, 12 * 1000 * 1000), "skutočný rclone: `size --json` aj pre jeden miestny súbor")
            cloud.remove("mp3")
            # zrušenie väčšieho kopírovania
            big = top / "big.bin"
            with open(big, "wb") as handle:
                handle.truncate(0)
                for _ in range(60):
                    handle.write(os.urandom(1 << 20))
            cancel = threading.Event()
            box = {}

            def big_copy() -> None:
                try:
                    cloud.copy("up", str(big), "tests3", "bucket/big", cancel=cancel, verify=False,
                               on_progress=lambda s: box.setdefault("first", s))
                    box["result"] = "finished"
                except rc.Cancelled:
                    box["result"] = "cancelled"
                except rc.CloudError as problem:
                    box["result"] = f"error {problem}"
            # obmedzená rýchlosť, aby sa dalo zrušiť: cez prostredie sa to nedá, preto sa zruší hneď po prvom pokroku alebo po 1 s
            runner = threading.Thread(target=big_copy)
            runner.start()
            time.sleep(0.4)
            cancel.set()
            runner.join(30)
            check(box.get("result") in ("cancelled", "finished"), f"skutočný rclone: zrušenie väčšieho kopírovania skončí čisto ({box.get('result')})")
            ps = subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout
            check(f"copyto" not in "\n".join(l for l in ps.splitlines() if str(top) in l), "skutočný rclone: po zrušení nebeží copyto")
            cloud.delete("tests3", "bucket/docs/renamed.txt", False)
            cloud.delete("tests3", "bucket/docs/local", True)
            left = [e["name"] for e in cloud.list_dir("tests3", "bucket/docs")["entries"]]
            check("renamed.txt" not in left and "local" not in left, f"skutočný rclone: zmazanie súboru a priečinka ({left})")
            # skutočný stavový automat OAuth: prvá otázka sa zodpovie sama, rclone čaká na prehliadač, zrušenie nezanechá zdroj
            import secrets as _secrets
            canary, cid_canary = "cs" + _secrets.token_hex(8), "ci" + _secrets.token_hex(8) + ".example"
            real_urls: list[str] = []
            real_cancel = threading.Event()
            real_box: dict = {}

            def real_oauth() -> None:
                try:
                    cloud.add_oauth("realod", "onedrive", client_id=cid_canary, client_secret=canary, on_url=real_urls.append,
                                    cancel=real_cancel)
                    real_box["r"] = "done"
                except rc.Cancelled:
                    real_box["r"] = "cancelled"
                except rc.CloudError as problem:
                    real_box["r"] = f"error {problem}"
            oauth_thread = threading.Thread(target=real_oauth)
            oauth_thread.start()
            for _ in range(150):
                if real_urls or real_box:
                    break
                time.sleep(0.1)
            ps_now = subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout if sys.platform != "win32" else ""
            check(bool(real_urls) and rc.local_auth_url(real_urls[0]), f"skutočný rclone: OAuth vypíše lokálny odkaz na prihlásenie ({real_urls[:1]})")
            check(canary not in ps_now and cid_canary not in ps_now, "skutočný rclone: client_id a client_secret nie sú v zozname procesov")
            real_cancel.set()
            oauth_thread.join(30)
            check(real_box.get("r") == "cancelled" and not cloud.exists("realod"), f"skutočný rclone: zrušenie prihlásenia nezanechá polovičný zdroj ({real_box})")
            ps_after = subprocess.run(["ps", "-axo", "command"], capture_output=True, text=True).stdout if sys.platform != "win32" else ""
            check(not [l for l in ps_after.splitlines() if " rcd " in l and str(top) in l], "skutočný rclone: po zrušení nebeží žiadny rcd")
            cloud.remove("tests3")
            check(cloud.remotes() == [], "skutočný rclone: remove")
        finally:
            with __import__("contextlib").suppress(OSError, ProcessLookupError):
                os.killpg(srv.pid, 15)
            with __import__("contextlib").suppress(subprocess.TimeoutExpired):
                srv.wait(5)

if sys.platform != "win32" and not rc.death_prefix():
    check(bool(_guarded), "strážca rcd: rcd v predošlých skúškach ho naozaj dostal")
# rcd nesmie prežiť natvrdo zabitú appku: strážca (POSIX) ukončí skupinu, keď sa rúra od rodiča zavrie
if sys.platform != "win32":
    _code = ("import sys, subprocess, time\nsys.path.insert(0, sys.argv[1])\nimport rsc_cloud\n"
             "child = subprocess.Popen(['/bin/sleep', '60'], start_new_session=True)\nguard = rsc_cloud.start_guard(child.pid)\n"
             "print(child.pid, guard.pid, flush=True)\ntime.sleep(60)\n")
    _parent = subprocess.Popen([sys.executable, "-c", _code, str(Path(__file__).resolve().parent)], stdout=subprocess.PIPE, text=True, env={"PATH": "/usr/bin:/bin"})
    _child, _guard_pid = (int(x) for x in _parent.stdout.readline().split())
    time.sleep(0.3)
    check(pid_alive(_child), "strážca rcd: kým appka žije, proces beží")
    _parent.kill()   # SIGKILL: žiadny kód appky sa už nevykoná
    _parent.wait(10)
    check(pid_gone(_child, 10), "strážca rcd: po tvrdom zabití appky proces skončí")
    _parent.stdout.close()
    _child = subprocess.Popen(["/bin/sleep", "60"], start_new_session=True)
    _guard = rc.start_guard(_child.pid)
    time.sleep(0.2)
    rc.end_guard(_guard)
    time.sleep(0.3)
    check(_child.poll() is None and _guard.poll() is not None, "strážca rcd: pri bežnom zatvorení sa zruší a nič nezabije")
    _child.kill()
    _child.wait(5)
else:
    print("preskočené: strážca rcd po zabití appky (POSIX signály a skupiny procesov) (len POSIX)")

shutil.rmtree(base, ignore_errors=True)
print("\nZlyhalo: %d" % failed if failed else "\nVšetko prešlo.")
sys.exit(1 if failed else 0)
