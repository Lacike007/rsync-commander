"""Test poistiek aktualizácie z linux/rsync_commander.py bez Qt: skúšobné premenné len so serverom na tomto počítači,
architektúra zostavenia, pkexec s plnou cestou a súčet inštalátora overený znova pred spustením.
Triedy sa vyberú zo zdrojáka (celý modul potrebuje PySide6)."""
from __future__ import annotations

import ast
import base64
import contextlib
import hashlib
import json
import os
import platform
import re
import shlex
import shutil
import subprocess
import sys
import sysconfig
import tempfile
import time
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
WANTED = {"PKEXEC", "pkexec_ready", "pkexec_missing", "UpdateCheck", "AptUpdate", "UpdateFailed", "SelfUpdate"}
failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if ok:
        print("ok    " + what)
    else:
        failed += 1
        print("FAIL  " + what)


tree = ast.parse((HERE / "rsync_commander.py").read_text(encoding="utf-8"))
tree.body = [n for n in tree.body
             if getattr(n, "name", None) in WANTED
             or (isinstance(n, ast.Assign) and any(getattr(t, "id", None) in WANTED for t in n.targets))]
rc: dict = {name: globals()[name] for name in ("base64", "contextlib", "hashlib", "json", "os", "platform", "re", "shlex", "shutil",
                                               "subprocess", "sys", "sysconfig", "tempfile", "time", "urllib", "Path")}
rc.update(T=lambda text: text, VERSION="1.0", ON_WINDOWS=False, HERE=HERE)
exec(compile(tree, "rsync_commander.py", "exec"), rc)  # noqa: S102 – vlastný zdroják
Update, Apt, Failed = rc["SelfUpdate"], rc["AptUpdate"], rc["UpdateFailed"]

for name in ("RSC_UPDATE_TEST", "RSC_UPDATE_BASE", "RSC_UPDATE_PUBKEY", "RSC_UPDATE_ARCH"):
    os.environ.pop(name, None)
os.environ.update(RSC_UPDATE_TEST="1", RSC_UPDATE_PUBKEY="ab" * 32, RSC_UPDATE_ARCH="ARM64")
for base in ("", "https://example.com", "http://127.0.0.1.example.com", "http://127.0.0.1@example.com/x", "http://localhost.evil.test",
             "http://example.com\\@127.0.0.1", "http://127.0.0.1:x", "file://localhost/tmp", "http://0.0.0.0:1"):
    os.environ["RSC_UPDATE_BASE"] = base
    check(Update.base() == Update.BASE and Update.public_key() == Update.PUBLIC_KEY and not Update._test(),
          f"server mimo tohto počítača nič nezmení: {base!r}")
for base in ("http://127.0.0.1:8000", "http://localhost:8000/x/", "http://[::1]:8000", "https://LOCALHOST"):
    os.environ["RSC_UPDATE_BASE"] = base
    check(Update.base() == base.rstrip("/") and Update.public_key() == "ab" * 32, f"server na tomto počítači platí: {base}")
os.environ["RSC_UPDATE_BASE"] = "http://127.0.0.1:8000"
check(Update.allowed_url("http://[::1]/x") and not Update.allowed_url("http://example.com/x"), "http len pre tento počítač")
os.environ["RSC_UPDATE_TEST"] = "0"
check(Update.base() == Update.BASE and not Update.allowed_url("http://127.0.0.1/x"), "bez RSC_UPDATE_TEST=1 sa prostredie neberie")
for name in ("RSC_UPDATE_TEST", "RSC_UPDATE_BASE", "RSC_UPDATE_PUBKEY", "RSC_UPDATE_ARCH"):
    os.environ.pop(name, None)

real = sysconfig.get_platform, platform.machine
try:
    for build, machine, want in (("win-amd64", "ARM64", "x64"), ("win-arm64", "ARM64", "arm64"), ("win-arm64", "AMD64", "arm64"),
                                 ("win32", "AMD64", "x64")):
        sysconfig.get_platform, platform.machine = (lambda b=build: b), (lambda m=machine: m)
        check(Update.arch() == want, f"architektúra zostavenia {build} na počítači {machine} = {want}")
finally:
    sysconfig.get_platform, platform.machine = real

real_which = shutil.which
shutil.which = lambda *a, **k: "/tmp/podhodeny/pkexec"
try:
    check(Apt.command()[0] == "/usr/bin/pkexec", "apt: pkexec len s plnou cestou")
    real_isfile = os.path.isfile
    os.path.isfile = lambda q: False if q == "/usr/bin/pkexec" else True
    rc["HERE"], Apt.installed_version = Path(Apt.LIB), staticmethod(lambda: "1.0")
    real_exists, os.path.exists = os.path.exists, lambda q: True
    try:
        check(not Apt.available(), "apt: bez /usr/bin/pkexec sa aktualizácia neponúka, ani keď je iný v PATH")
    finally:
        os.path.isfile, os.path.exists = real_isfile, real_exists
    check("/usr/bin/pkexec" in rc["pkexec_missing"](Apt.MANUAL) and Apt.MANUAL in rc["pkexec_missing"](Apt.MANUAL),
          "apt: chýbajúci pkexec má zrozumiteľné hlásenie s príkazom")
finally:
    shutil.which = real_which

answers = iter([(None, 32), (None, 32), (7, 0)])
check(Update.wait_for_file(lambda: next(answers), seconds=5, pause=0.01) == 7, "zámok inštalátora: chvíľu obsadený súbor sa počká")
for error, kind, what in ((32, Failed, "stále obsadený súbor"), (5, OSError, "iná chyba")):
    try:
        Update.wait_for_file(lambda: (None, error), seconds=0.05, pause=0.01)
        check(False, f"zámok inštalátora: {what} prešiel")
    except kind as problem:
        check(kind is OSError or "antivírus" in str(problem), f"zámok inštalátora: {what} skončí chybou")

with tempfile.TemporaryDirectory() as tmp:
    setup = Path(tmp) / "rsync-commander-9.9-windows-x64-setup.exe"
    setup.write_bytes(b"installer")
    started: list = []
    real_popen, subprocess.Popen = subprocess.Popen, lambda argv, **k: started.append(argv)
    try:
        def refused() -> bool:
            try:
                Update.launch(setup)
            except Failed:
                return True
            return False
        check(refused() and not started, "inštalátor bez známeho súčtu sa nespustí")
        Update.SHA256[str(setup)] = hashlib.sha256(b"installer").hexdigest()
        Update.launch(setup)
        check(len(started) == 1 and started[0][0] == str(setup), "nezmenený inštalátor sa spustí")
        setup.write_bytes(b"swapped!!")
        check(refused() and len(started) == 1, "vymenený inštalátor sa nespustí")
    finally:
        subprocess.Popen = real_popen

if sys.platform == "win32":   # skutočný zámok: zapísať ani zmazať sa nedá, spustiť áno (beží vo Windows CI)
    rc["ON_WINDOWS"] = True
    with tempfile.TemporaryDirectory() as tmp:
        program = Path(tmp) / "setup.exe"
        shutil.copyfile(os.environ["COMSPEC"], program)
        with Update.locked(program):
            for what, attempt in (("zápis", lambda: open(program, "ab").close()), ("zmazanie", program.unlink)):
                try:
                    attempt()
                    check(False, f"zámok inštalátora: {what} prešlo")
                except OSError:
                    check(True, f"zámok inštalátora: {what} sa odmietne")
            done = subprocess.run([str(program), "/c", "exit", "7"], timeout=60)  # console-ok: test
            check(done.returncode == 7, "zámok inštalátora: program sa dá spustiť")
        # Práve skončený program Windows (alebo antivírus) ešte chvíľu drží; po zámku musí ísť zmazať.
        for _ in range(100):
            try:
                program.unlink()
                break
            except OSError:
                time.sleep(0.1)
        check(not program.exists(), "zámok inštalátora: po uvoľnení zámku sa súbor dá zmazať")

print("Všetko prešlo." if not failed else f"Zlyhalo: {failed}")
sys.exit(1 if failed else 0)
