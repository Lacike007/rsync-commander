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
    return tu.parse_version(text, tu.SPECS[name].pattern)


check(parse("Ghostscript", "10.04.0\n") == (10, 4, 0), "gs --version")
check(parse("rsync", "rsync  version 3.4.1  protocol version 32\nCopyright") == (3, 4, 1), "rsync 3.4.1")
check(parse("rsync", "openrsync: protocol version 29\nrsync version 2.6.9 compatible") == (2, 6, 9), "openrsync nezmätie")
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
try:
    import rsc_pdf
    check(gs.minimum == rsc_pdf.GS_MINIMUM, "minimum Ghostscriptu je rovnaké ako pravidlo v rsc_pdf")
except ImportError:
    pass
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
check(tu.apt_update_command("qpdf") == ["sudo", "apt", "install", "--only-upgrade", "qpdf"], "apt: zobrazený príkaz")
check(tu.apt_run_command("qpdf", "/usr/bin/pkexec") == ["/usr/bin/pkexec", "/usr/bin/apt-get", "install", "--only-upgrade", "-y", "qpdf"],
      "apt: príkaz pre pkexec")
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
        res = tu.versions_for([(gs, old), (gs, env_tool)])
        check(res == [(9, 50, 1), (10, 5, 0)], "viac nástrojov súbežne, poradie zachované")
        check(tu.versions_for([]) == [], "prázdny zoznam")

print("všetko prešlo" if failed == 0 else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
