#!/usr/bin/env python3
"""Test verzií pomocných nástrojov a ich aktualizácie (rsc_toolupdates.py) bez Qt a bez siete: čítanie verzií z výstupov, minimá,
správca balíkov z dpkg -S a winget list (falošné príkazy), skladanie príkazov, zaseknutý a chýbajúci nástroj. Nič sa neaktualizuje.
    python3 linux/toolupdates_selftest.py"""
from __future__ import annotations

import os
import stat
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_toolupdates as tu  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    failed += 0 if ok else 1
    print(("ok    " if ok else "FAIL  ") + what)


def parse(name: str, text: str) -> tuple[int, ...]:
    return tu.parse_version(text, tu.SPECS[name].pattern, tu.SPECS[name].reject)


check(tu.valid_package("ghostscript") and tu.valid_package("libfoo+bar-1.2") and not tu.valid_package("evil.deb") and not tu.valid_package("X.DEB")
      and not tu.valid_package("./a.deb") and not tu.valid_package("a/b") and not tu.valid_package("/tmp/x") and not tu.valid_package("-o") and not tu.valid_package(""),
      "valid_package: názov balíka áno, súbor .deb alebo cesta nie")
check(parse("Ghostscript", "10.04.0\n") == (10, 4, 0), "gs --version")
check(parse("rsync", "rsync  version 3.4.1  protocol version 32\nCopyright") == (3, 4, 1), "rsync 3.4.1")
OPEN = "openrsync: protocol version 29\nrsync version 2.6.9 compatible"
check(tu.is_openrsync(OPEN) and not tu.is_openrsync("rsync  version 3.4.1  protocol version 32"), "openrsync sa rozpozná")
check(parse("rsync", OPEN) == (), "openrsync sa nehlási ako rsync 2.6.9 (ktorý by bol „príliš starý“)")
check(parse("rclone", "rclone v1.68.2\n- os/version: darwin 15") == (1, 68, 2) and tu.SPECS["rclone"].minimum == (1, 65), "rclone")
check(parse("qpdf", "qpdf version 11.9.0\nRun") == (11, 9, 0), "qpdf")
check(parse("ffmpeg", "ffmpeg version 7.1.1 Copyright") == (7, 1, 1) and parse("ffmpeg", "ffmpeg version n6.0 x") == (6, 0), "ffmpeg")
check(parse("ffmpeg", "ffmpeg version N-12345-gabcdef Copyright") == (), "ffmpeg z gitu bez čísla = neznáma")
check(parse("7-Zip", "\n7-Zip (z) 24.08 (arm64) : Copyright") == (24, 8) and parse("7-Zip", "7-Zip 23.01 (x64)") == (23, 1), "7-Zip")
check(parse("MKVToolNix", "mkvmerge v85.0 ('Shame For You') 64-bit") == (85, 0), "mkvmerge")
check(parse("tesseract", "tesseract 5.3.4\n leptonica-1.82") == (5, 3, 4), "tesseract")
check(parse("qpdf", "nič") == () and tu.parse_version("1.2", "(") == (), "nezmysel a chybný výraz = ()")
gs = tu.SPECS["Ghostscript"]
check(tu.is_too_old((9, 56, 1), gs.minimum) and not tu.is_too_old((10, 3, 1), gs.minimum) and not tu.is_too_old((10, 4), gs.minimum),
      "minimum Ghostscriptu")
check(not tu.is_too_old((), gs.minimum) and not tu.is_too_old((1,), None), "neznáma verzia a bez minima nie je „príliš stará“")
check(tu.format_version((10, 3, 1)) == "10.3.1", "formát verzie")
import rsc_pdf  # noqa: E402 – chýbajúci import je chyba testu, nie dôvod porovnanie preskočiť
check(gs.minimum == rsc_pdf.GS_MINIMUM, "minimum Ghostscriptu je rovnaké ako pravidlo v rsc_pdf")
check(all(tu.https_only(s.url) for s in tu.SPECS.values()), "všetky stránky sú https")
check(all(__import__("re").compile(s.pattern) for s in tu.SPECS.values()), "všetky výrazy sa dajú preložiť")

# dpkg -S
check(tu.parse_dpkg_search("ghostscript: /usr/bin/gs\n") == "ghostscript", "dpkg -S")
check(tu.parse_dpkg_search("libarchive-tools:amd64: /usr/bin/bsdtar") == "libarchive-tools", "dpkg -S s architektúrou")
check(tu.parse_dpkg_search("dpkg-query: no path found matching pattern /opt/x") is None and tu.parse_dpkg_search("") is None, "dpkg -S bez balíka")
check(tu.parse_dpkg_search("-evil: /usr/bin/gs") is None, "názov balíka začínajúci pomlčkou sa odmietne")


class Done:
    def __init__(self, code, out=""):
        self.returncode, self.stdout = code, out


def fake_dpkg(args, **kwargs):
    assert args[0] == "dpkg" and args[1] == "-S" and kwargs.get("timeout")
    return Done(0, "qpdf: " + args[2] + "\n") if args[2].endswith("/qpdf") else Done(1, "dpkg-query: no path found")


check(tu.apt_package_of("/usr/bin/qpdf", fake_dpkg) == "qpdf", "apt: program z balíka")
check(tu.apt_package_of("/usr/bin/nothing", fake_dpkg) is None, "apt: program bez balíka")
check(tu.apt_package_of("/home/u/bin/qpdf", fake_dpkg) is None, "apt: domovský priečinok nie je z apt")
check(tu.apt_package_of("/snap/bin/qpdf", fake_dpkg) is None, "apt: snap nie je z apt")


def no_dpkg(args, **kwargs):
    raise FileNotFoundError("dpkg")


check(tu.apt_package_of("/usr/bin/qpdf", no_dpkg) is None, "apt: bez dpkg (iná distribúcia) nepadne")
check(tu.apt_run_command("qpdf", "/usr/bin/pkexec") == ["/usr/bin/pkexec", "/usr/bin/apt-get", "install", "--only-upgrade", "--no-remove", "-y", "qpdf"],
      "apt: príkaz pre pkexec (nič sa neodstráni)")
check(tu.apt_update_command("qpdf", "/usr/bin/pkexec")[:1] + ["/usr/bin/apt-get"] + tu.apt_update_command("qpdf", "/usr/bin/pkexec")[2:]
      == tu.apt_run_command("qpdf", "/usr/bin/pkexec") and tu.apt_update_command("qpdf")[:2] == ["pkexec", "apt-get"],
      "apt: zobrazený príkaz je ten, čo sa spustí (pkexec apt-get …, --no-remove)")
check(tu.apt_update_command("a b; rm -rf /") is None and tu.apt_run_command("--version", "/usr/bin/pkexec") is None, "apt: nebezpečný názov sa odmietne")

# winget
WG = "C:\\Users\\a\\AppData\\Local\\Microsoft\\WindowsApps\\winget.exe"
check(tu.winget_listed("Gyan.FFmpeg", WG, lambda a, **k: Done(0, "Name Id\nffmpeg Gyan.FFmpeg 7.1\n")), "winget: nainštalované cez winget")
check(not tu.winget_listed("Gyan.FFmpeg", WG, lambda a, **k: Done(1, "No installed package found matching input criteria.")), "winget: nenájdené")
check(not tu.winget_listed("Gyan.FFmpeg", WG, lambda a, **k: Done(0, "No installed package found matching input criteria.")), "winget: kód 0, ale id vo výpise chýba")
check(not tu.winget_listed("x; calc", WG, lambda a, **k: Done(0, "x; calc")), "winget: nebezpečné id")
check(not tu.winget_listed("Gyan.FFmpeg", WG, no_dpkg), "winget: chýba winget")
cmd = tu.winget_update_command("Gyan.FFmpeg", "/x/winget.exe")
check(cmd == ["/x/winget.exe", "upgrade", "--id", "Gyan.FFmpeg", "-e", "--source", "winget", "--accept-package-agreements",
              "--accept-source-agreements"], "winget: presný príkaz")
check(tu.winget_update_command("--all", "/x/winget.exe") is None and tu.winget_update_command("Gyan.FFmpeg", "winget") is None,
      "winget: nebezpečné id a relatívna cesta sa odmietnu")
check(tu.command_text(["/a b/winget", "upgrade"]) == '"/a b/winget" upgrade', "zobrazenie príkazu s medzerou")

# skutočné spustenie falošných nástrojov (len POSIX)
if os.name == "posix":
    with tempfile.TemporaryDirectory(prefix="rsc-tu-") as folder:
        def make(name: str, body: str) -> str:
            path = os.path.join(folder, name)
            Path(path).write_text("#!/bin/sh\n" + body)
            os.chmod(path, stat.S_IRWXU)
            return path
        old = make("gs", "echo 9.50.1\n")
        check(tu.installed_version(gs, old) == (9, 50, 1) and tu.is_too_old(tu.installed_version(gs, old), gs.minimum), "falošný starý gs")
        check(tu.installed_version(gs, os.path.join(folder, "nope")) == (), "chýbajúci nástroj")
        check(tu.installed_version(gs, make("junk", "echo hello\n")) == (), "nezmysel vo výstupe")
        check(tu.installed_version(gs, make("fail", "exit 3\n")) == (), "nástroj skončí chybou bez výstupu")
        started = time.time()
        check(tu.installed_version(gs, make("slow", "exec sleep 30\n"), timeout=1.0) == () and time.time() - started < 10, "zaseknutý nástroj sa ukončí")
        env_tool = make("gsenv", 'echo "${GS_OPTIONS:-10.5.0}"\n')
        os.environ["GS_OPTIONS"] = "-dSAFER"
        check(tu.installed_version(gs, env_tool) == (10, 5, 0), "GS_* sa gs nepodáva")
        del os.environ["GS_OPTIONS"]
        # tvrdšie spúšťanie: prázdny vstup, súkromný pracovný priečinok, minimálne prostredie
        probe = make("probe", 'echo "10.0.1"; pwd >&2; read x && echo "STDIN:$x" >&2; echo "HOME=$HOME" >&2; echo "PP=${PYTHONPATH:-none}" >&2\n')
        os.environ["PYTHONPATH"] = "/evil"
        out = tu.run_bounded([probe, "--version"], 5)
        del os.environ["PYTHONPATH"]
        check(out.splitlines()[1:2] == ["/"] and "STDIN:" not in out and "PP=none" in out and "HOME=/nonexistent" in out,
              "spustenie: cwd /, prázdny vstup, bez cudzích premenných")
        # nástroj, čo ignoruje SIGTERM a drží rúru cez potomka, nezablokuje čítanie
        stubborn = make("stubborn", "trap '' TERM\n(trap '' TERM; sleep 30) &\nsleep 30\n")
        started = time.time()
        check(tu.installed_version(gs, stubborn, timeout=1.0) == () and time.time() - started < 8, "nástroj ignorujúci SIGTERM sa ukončí (SIGKILL na skupinu)")
        endless = make("endless", "while :; do echo 10.1.0 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; done\n")
        started = time.time()
        big = tu.run_bounded([endless], 5)
        check(len(big) <= tu.OUTPUT_CAP and time.time() - started < 4, "nekonečný výstup sa zastaví na limite")
        # cache aj pre neúspech
        counter = os.path.join(folder, "count")
        counted = make("counted", f'echo x >> "{counter}"\nexit 1\n')
        cache: dict = {}
        tu.installed_version(gs, counted, cache=cache)
        tu.installed_version(gs, counted, cache=cache)
        check(Path(counter).read_text().count("x") == 1, "neúspešné zisťovanie verzie sa v okne zapamätá")
        lookups = tu.LookupCache()
        calls: list[str] = []

        def spy(args, **kwargs):
            calls.append(args[2])
            return Done(0, "qpdf: " + args[2] + "\n")
        qpdf = make("qpdf", "echo 'qpdf version 11.9.0'\n")
        real_prefixes = tu.APT_PREFIXES
        tu.APT_PREFIXES = (os.path.realpath(folder),)
        try:
            first = lookups.gather([(tu.SPECS["qpdf"], qpdf)], run=spy)
            second = lookups.gather([(tu.SPECS["qpdf"], qpdf)], run=spy)
        finally:
            tu.APT_PREFIXES = real_prefixes
        check(first[0].version == (11, 9, 0) and first[0].package == "qpdf" and second[0].package == "qpdf" and len(calls) == 1,
              "dpkg -S a verzia sa na jedno okno pýtajú len raz")
        res = tu.versions_for([(gs, old), (gs, env_tool)])
        check(res == [(9, 50, 1), (10, 5, 0)], "viac nástrojov súbežne, poradie zachované")
        check(tu.versions_for([]) == [], "prázdny zoznam")

print("všetko prešlo" if failed == 0 else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
