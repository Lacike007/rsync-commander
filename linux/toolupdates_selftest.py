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


if sys.platform == "win32":
    print("preskočené: apt: program z balíka (apt je len na Linuxe; cesta /usr/bin vo Windowse nie je z balíka)")
    check(tu.apt_package_of("/usr/bin/qpdf", fake_dpkg) is None, "Windows: nič sa nehlási ako balík apt")
else:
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
# Od Pythonu 3.13 na Windowse „/x“ bez písmena disku nie je úplná cesta.
WINGET = "C:\\x\\winget.exe" if os.name == "nt" else "/x/winget.exe"
cmd = tu.winget_update_command("Gyan.FFmpeg", WINGET)
check(cmd == [WINGET, "upgrade", "--id", "Gyan.FFmpeg", "-e", "--source", "winget", "--accept-package-agreements",
              "--accept-source-agreements"], "winget: presný príkaz")
check(tu.winget_update_command("--all", WINGET) is None and tu.winget_update_command("Gyan.FFmpeg", "winget") is None,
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
else:
    print("preskočené: skutočné spustenie falošných nástrojov (falošné programy sú shell skripty) (len POSIX)")

# --- novšie verzie: týždenný plán, apt, winget, uložený výsledok ---------------------------------------------------------
NOW = 1_800_000_000.0
check(tu.weekly_due(None, NOW) and tu.weekly_due(0, NOW) and tu.weekly_due("x", NOW) and tu.weekly_due(float("nan"), NOW)
      and tu.weekly_due(-5, NOW) and tu.weekly_due(True, NOW), "týždenne: neznámy čas poslednej kontroly = spustiť")
check(not tu.weekly_due(NOW - 3600, NOW) and not tu.weekly_due(NOW - 6.99 * 86400, NOW) and tu.weekly_due(NOW - 7 * 86400, NOW)
      and tu.weekly_due(NOW - 30 * 86400, NOW), "týždenne: najviac raz za 7 dní")
check(tu.weekly_due(NOW + 10 * 86400, NOW) and not tu.weekly_due(NOW + 60, NOW), "týždenne: hodiny späť = spustiť, malý posun nie")

POLICY = """ghostscript:
  Installed: 9.55.0~dfsg1-0ubuntu5.9
  Candidate: 9.55.0~dfsg1-0ubuntu5.10
  Version table:
 *** 9.55.0~dfsg1-0ubuntu5.9 500
        500 http://archive.ubuntu.com/ubuntu jammy-updates/main amd64 Packages
"""
check(tu.parse_apt_policy(POLICY) == ("9.55.0~dfsg1-0ubuntu5.9", "9.55.0~dfsg1-0ubuntu5.10"), "apt policy: nainštalovaná a kandidát")
check(tu.parse_apt_policy("qpdf:\n  Installed: (none)\n  Candidate: 11.1\n") == (None, "11.1"), "apt policy: (none)")
check(tu.parse_apt_policy("") == (None, None) and tu.parse_apt_policy("N: Unable to locate package x") == (None, None), "apt policy: nezmysel")
check(tu.parse_apt_policy("  Installed: -evil\n  Candidate: a b\n") == (None, None), "apt policy: nebezpečná verzia sa zahodí")
check(tu.parse_apt_policy("x\n" * 5000 + "  Installed: 1\n") == (None, None), "apt policy: obrovský výstup, hlavička je len na začiatku")
check(tu.apt_upstream("1:9.55.0~dfsg1-0ubuntu5.10") == "9.55.0~dfsg1" and tu.apt_upstream("2.1") == "2.1" and tu.apt_upstream("a;b") == "",
      "apt: verzia na zobrazenie bez epochy a revízie")


def fake_rc(policy, compare_code):
    seen = []

    def run(command, timeout, cap=0, env=None):
        seen.append((command, env))
        if command[0] == "apt-cache":
            return (0, policy) if policy is not None else (100, "E: no")
        return compare_code, ""
    run.seen = seen
    return run


rc = fake_rc(POLICY, 0)
check(tu.apt_latest("ghostscript", rc) == tu.Latest("newer", "9.55.0~dfsg1"), "apt: je novšia verzia")
check(rc.seen[0][0] == ["apt-cache", "policy", "ghostscript"] and rc.seen[0][1].get("LC_ALL") == "C" and "PYTHONPATH" not in rc.seen[0][1],
      "apt: bez shellu, bez root, prostredie C")
check(tu.apt_latest("ghostscript", fake_rc(POLICY, 1)) == tu.Latest("current"), "apt: kandidát nie je novší (pin) = aktuálne")
check(tu.apt_latest("ghostscript", fake_rc(POLICY, None)) == tu.UNKNOWN, "apt: porovnanie sa nepodarilo = nedá sa zistiť")
check(tu.apt_latest("ghostscript", fake_rc("x:\n  Installed: 1\n  Candidate: 1\n", 1)) == tu.Latest("current"), "apt: rovnaké verzie = aktuálne")
check(tu.apt_latest("ghostscript", fake_rc(None, 0)) == tu.UNKNOWN and tu.apt_latest("-o", fake_rc(POLICY, 0)) == tu.UNKNOWN, "apt: chyba a zlý názov")
check(tu.apt_latest("x", lambda *a, **k: (_ for _ in ()).throw(FileNotFoundError())) == tu.UNKNOWN, "apt: chýba apt-cache nepadne")

WGTABLE = """Name        Id                       Version  Available  Source
-----------------------------------------------------------------
Ghostscript ArtifexSoftware.GhostScript 10.03.1  10.04.0    winget
1 upgrades available.
"""
check(tu.parse_winget_upgrade(WGTABLE, "ArtifexSoftware.GhostScript") == tu.Latest("newer", "10.04.0"), "winget: je novšia verzia")
check(tu.parse_winget_upgrade("FFmpeg Gyan.FFmpeg < 6.0 7.1.1 winget", "Gyan.FFmpeg") == tu.Latest("newer", "7.1.1"), "winget: „<“ pred verziou")
check(tu.parse_winget_upgrade("Nebola nájdená aktualizácia.\nŽiadna novšia verzia.", "Gyan.FFmpeg") is None, "winget: bez riadka s id (iný jazyk)")
check(tu.parse_winget_upgrade("x Gyan.FFmpeg 7.1 winget", "Gyan.FFmpeg") is None, "winget: riadok bez stĺpca Dostupná")
check(tu.parse_winget_upgrade("a Gyan.FFmpeg 8.0 7.0 winget", "Gyan.FFmpeg") == tu.Latest("current"), "winget: dostupná nie je novšia")
check(tu.parse_winget_upgrade("a Gyan.FFmpeg 1.0 " + "9" * 500 + " w", "Gyan.FFmpeg") is None, "winget: obrovské číslo verzie sa nezobrazí")
check(tu.parse_winget_upgrade("x\n" * 100000 + WGTABLE, "ArtifexSoftware.GhostScript") is None, "winget: obrovský výstup – číta sa len začiatok")
for code, expect in ((0, tu.Latest("current")), (tu.WINGET_NO_UPGRADE, tu.Latest("current")), (1, tu.UNKNOWN), (None, tu.UNKNOWN),
                     (-1978335189, tu.Latest("current"))):
    check(tu.winget_latest("Gyan.FFmpeg", WINGET, lambda c, t, cap=0, env=None, code=code: (code, "Nenájdené"),) == expect, f"winget: kód {code} bez riadka")
seen_env = {}
check(tu.winget_latest("ArtifexSoftware.GhostScript", WINGET, lambda c, t, cap=0, env=None: seen_env.update(env or {}) or (0, WGTABLE))
      == tu.Latest("newer", "10.04.0") and "PYTHONPATH" not in seen_env, "winget: výsledok a minimálne prostredie")
check(tu.winget_latest("x; calc", WG, lambda *a, **k: (0, "")) == tu.UNKNOWN and tu.winget_latest("Gyan.FFmpeg", "winget", lambda *a, **k: (0, "")) == tu.UNKNOWN,
      "winget: nebezpečné id a relatívna cesta")

entries = [{"name": "a", "apt_package": "ghostscript"}, {"name": "b"}, {"name": "c", "apt_package": "qpdf"}]
if not tu.ON_WINDOWS:
    out = tu.latest_for(entries, run_rc=fake_rc(POLICY, 0))
    check(out["a"].kind == "newer" and out["b"] == tu.UNKNOWN and out["c"].kind == "newer", "latest_for: ručne nainštalovaný = nedá sa zistiť")
    check(tu.latest_for([{"name": "z", "apt_package": "q"}], run_rc=lambda *a, **k: 1 / 0) == {"z": tu.UNKNOWN}, "latest_for: výnimka nezhodí kontrolu")
check(tu.latest_for([]) == {}, "latest_for: prázdny zoznam")

stored = tu.serialize_latest({"Ghostscript": tu.Latest("newer", "10.4.0"), "qpdf": tu.Latest("current")}, {"Ghostscript": "10.3.1", "qpdf": "11.9.0"}, NOW)
when, results, installed_then = tu.parse_latest(stored)
check(when == NOW and results["Ghostscript"] == tu.Latest("newer", "10.4.0") and installed_then["qpdf"] == "11.9.0", "uložený výsledok: tam a späť")
check(tu.visible_latest(results, installed_then, "Ghostscript", "10.3.1").kind == "newer", "uložený výsledok platí pre tú istú verziu")
check(tu.visible_latest(results, installed_then, "Ghostscript", "10.4.0") == tu.UNKNOWN and tu.visible_latest(results, installed_then, "Ghostscript", "") == tu.UNKNOWN,
      "uložený výsledok po aktualizácii neklame")
check(tu.parse_latest("nezmysel") == (0.0, {}, {}) and tu.parse_latest(None) == (0.0, {}, {}) and tu.parse_latest('{"tools": 5}') == (0.0, {}, {})
      and tu.parse_latest("x" * 200000) == (0.0, {}, {}), "uložený výsledok: poškodené údaje")
check(tu.parse_latest('{"checked": 1, "tools": {"a": {"kind": "newer", "version": "<script>"}, "b": {"kind": "evil"}, "c": {"kind": "current"}}}')[1]
      == {"c": tu.Latest("current")}, "uložený výsledok: cudzia verzia a druh sa zahodia")

# --- minimá z podpísaného manifestu ------------------------------------------------------------------------------------
check(tu.PUBLIC_KEY == "9bbca8eb2b5735f6ece3b524115ad201f64504799a8eaeca9372c02846c87d52", "verejný kľúč manifestu")
KEYS = {"ghostscript", "qpdf", "ffmpeg", "7zip", "mkvtoolnix", "libreoffice", "tesseract", "rsync", "rclone"}
check(set(tu.TOOL_IDS) == KEYS, "id nástrojov v manifeste")
check(all(name in tu.SPECS or name == "LibreOffice" for name in tu.TOOL_IDS.values()), "každé id vedie na známy nástroj")
good = {"ghostscript": {"min": "10.4.0", "reason_sk": "diera v gs", "reason_en": "hole in gs", "block": True},
        "ffmpeg": {"min": "7.1"}, "rclone": {"min": "1.70", "block": True}}
mins = tu.parse_tool_minimums(good)
check(mins["ghostscript"] == tu.Minimum((10, 4, 0), "diera v gs", "hole in gs", True) and mins["ffmpeg"] == tu.Minimum((7, 1)), "minimá: platný záznam")
check(mins["rclone"].block is False, "minimá: block len pri nástrojoch otvárajúcich cudzie súbory (rclone je len upozornenie)")
check(tu.parse_tool_minimums({"evil-tool": {"min": "9"}, "../x": {"min": "1"}}) == {}, "minimá: neznáme id sa zahodí")
for bad in ("10.4.0.0.1", "10..4", "v10.4", "10.4-beta", "", "١٠.٤", "99999.1", " 10.4", "10.4\n", None, 10.4, ["10"]):
    check(tu.parse_tool_minimums({"ghostscript": {"min": bad}}) == {}, f"minimá: zlé číslo {bad!r}")
check(tu.parse_tool_minimums({"ghostscript": {"min": "10.4", "reason_sk": "x" * 161, "reason_en": "<b>x</b>"}})["ghostscript"].reason_sk == ""
      and tu.parse_tool_minimums({"ghostscript": {"min": "10.4", "reason_en": "<b>x</b>"}})["ghostscript"].reason_en == ""
      and tu.parse_tool_minimums({"ghostscript": {"min": "10.4", "reason_en": "a\x1b[31mb"}})["ghostscript"].reason_en == ""
      and tu.parse_tool_minimums({"ghostscript": {"min": "10.4", "reason_en": 5}})["ghostscript"].reason_en == "", "minimá: dôvod len obyčajný text do 160 znakov")
check(tu.parse_tool_minimums({"ghostscript": {"min": "10.4", "block": "true"}})["ghostscript"].block is False, "minimá: block musí byť pravda")
for junk in (None, 5, "x", [], [1, 2], {"ghostscript": "10.4"}, {"ghostscript": [1]}):
    check(tu.parse_tool_minimums(junk) == {}, f"minimá: nezmysel {junk!r}")
check(len(tu.parse_tool_minimums({f"k{i}": {"min": "1"} for i in range(500)})) == 0, "minimá: obrovský zoznam s neznámymi id")
# slučovanie: len zvyšuje
check(tu.merge_minimum("ghostscript", (10, 3, 1), mins)[0] == (10, 4, 0), "minimum sa zvýši")
check(tu.merge_minimum("ghostscript", (10, 3, 1), {"ghostscript": tu.Minimum((9, 0))}) == ((10, 3, 1), None), "pokus o ZNÍŽENIE sa ignoruje")
check(tu.merge_minimum("ghostscript", (10, 3, 1), {"ghostscript": tu.Minimum((10, 3, 1), block=True)}) == ((10, 3, 1), None), "rovnaké minimum nič nemení")
check(tu.merge_minimum("qpdf", None, mins) == (None, None) and tu.merge_minimum("ffmpeg", None, mins)[0] == (7, 1), "bez zabudovaného minima platí manifest")
tu.set_manifest_minimums(mins)
check(tu.blocking_minimum("ghostscript", (10, 3, 1)) == (10, 4, 0) and tu.blocking_minimum("ffmpeg", (1,)) == (1,),
      "blokuje sa len pri block=true")
check(tu.reason_text(mins["ghostscript"], "sk") == "diera v gs" and tu.reason_text(mins["ghostscript"], "en") == "hole in gs"
      and tu.reason_text(tu.Minimum((1,), reason_en="only en"), "sk") == "only en", "dôvod v jazyku appky")
check(tu.session_warning("ffmpeg", (7, 0)) is not None and tu.session_warning("ffmpeg", (7, 0)) is None, "upozornenie pri použití len raz za beh")
check(tu.session_warning("ghostscript", (10, 5, 0), (10, 3, 1)) is None and tu.session_warning("qpdf", (1,)) is None, "bez upozornenia, keď je verzia dosť nová")
tu.set_manifest_minimums(None)
check(tu.blocking_minimum("ghostscript", (10, 3, 1)) == (10, 3, 1), "bez manifestu platí zabudované minimum")

# Ed25519: vektory z RFC 8032 (vlastné overenie) a skutočný podpis z openssl
RFC = [("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", "",
        "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"),
       ("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c", "72",
        "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00")]
import base64 as _b64  # noqa: E402
for key_hex, message, sig_hex in RFC:
    sig = bytes.fromhex(sig_hex)
    check(tu._ed25519_verify(bytes.fromhex(key_hex), sig, bytes.fromhex(message)) is True, "ed25519 (RFC 8032): správny podpis")
    check(tu._ed25519_verify(bytes.fromhex(key_hex), sig, bytes.fromhex(message) + b"x") is False
          and tu._ed25519_verify(bytes.fromhex(key_hex), sig[:-1] + bytes([sig[-1] ^ 1]), bytes.fromhex(message)) is False, "ed25519 (RFC 8032): zmenený text či podpis")
    check(tu.verify_signature(bytes.fromhex(message), _b64.b64encode(sig), key_hex), "verify_signature (RFC 8032)")
IDENT = bytes([1]) + bytes(31)
NEG_ZERO = bytes([1]) + bytes(30) + bytes([0x80])
check(tu._decode_point(NEG_ZERO) is None and tu._decode_point(IDENT) == (0, 1), "ed25519: x = 0 so znamienkovým bitom 1 sa odmietne")
check(tu._ed25519_verify(IDENT, IDENT + bytes(32), b"x") is False and tu._ed25519_verify(IDENT, IDENT + bytes(32), b"") is False,
      "ed25519: A = R = identita, S = 0 sa odmietne")
check(tu._ed25519_verify(NEG_ZERO, IDENT + bytes(32), b"x") is False, "ed25519: kľúč s x = 0 a znamienkom 1 sa odmietne")
ORDER2 = (tu._P - 1).to_bytes(32, "little")   # (0, -1): bod rádu 2
check(tu._decode_point(ORDER2) == (0, tu._P - 1) and tu._ed25519_verify(ORDER2, ORDER2 + bytes(32), b"x") is False
      and tu._ed25519_verify(bytes.fromhex(RFC[0][0]), ORDER2 + bytes(32), b"") is False, "ed25519: bod malého rádu sa odmietne")
check(not tu.verify_signature(b"", b"!!!", RFC[0][0]) and not tu.verify_signature(b"", _b64.b64encode(b"x" * 63), RFC[0][0])
      and not tu.verify_signature(b"", _b64.b64encode(bytes(64)), "zz"), "verify_signature: nezmyselný podpis a kľúč")

import shutil  # noqa: E402
# Podpis ed25519 (-rawin) vie až OpenSSL 3. Na stroji môže byť v PATH aj starý 1.1.1 (bežec GitHubu po aktualizácii Homebrew).
openssl = next((tool for tool in ("/opt/homebrew/opt/openssl@3/bin/openssl", "/usr/local/opt/openssl@3/bin/openssl", shutil.which("openssl"))
                if tool and os.access(tool, os.X_OK) and not subprocess.run([tool, "version"], capture_output=True, text=True).stdout.startswith(("OpenSSL 1.", "LibreSSL"))), None)


def openssl_pair(folder: str):
    key = os.path.join(folder, "k.pem")
    subprocess.run([openssl, "genpkey", "-algorithm", "ed25519", "-out", key], check=True, capture_output=True)
    der = subprocess.run([openssl, "pkey", "-in", key, "-pubout", "-outform", "DER"], check=True, capture_output=True).stdout
    return key, der[-32:].hex()


def openssl_sign(folder: str, key: str, data: bytes) -> bytes:
    src, out = os.path.join(folder, "m"), os.path.join(folder, "s")
    Path(src).write_bytes(data)
    done = subprocess.run([openssl, "pkeyutl", "-sign", "-rawin", "-inkey", key, "-in", src, "-out", out], capture_output=True, text=True)
    if done.returncode:   # bez textu chyby sa zlyhanie v CI nedá vysvetliť
        version = subprocess.run([openssl, "version", "-a"], capture_output=True, text=True).stdout
        raise RuntimeError(f"openssl pkeyutl: kód {done.returncode}: {done.stderr[-1500:]}\n{version}")
    return _b64.b64encode(Path(out).read_bytes())


import json as _json  # noqa: E402
if openssl:
    with tempfile.TemporaryDirectory(prefix="rsc-tu-sign-") as folder:
        try:
            key_file, pub = openssl_pair(folder)
            other_key, other_pub = None, None
        except (subprocess.CalledProcessError, OSError):
            key_file = None
        if key_file:
            def manifest_bytes(version="3.6.0", minimums=None, app="rsync-commander"):
                data = {"app": app, "version": version, "files": {}, "sha256": {}}
                if minimums is not None:
                    data["tool_minimums"] = minimums
                return (_json.dumps(data, indent=1) + "\n").encode()
            m = manifest_bytes(minimums=good)
            sig = openssl_sign(folder, key_file, m)
            check(tu.verify_signature(m, sig, pub), "openssl podpis sedí (vlastné aj cryptography overenie)")
            got = tu.minimums_from_manifest(m, sig, pub)
            check(got is not None and got[0] == "3.6.0" and got[1]["ghostscript"].version == (10, 4, 0), "manifest s platným podpisom: minimá sa prečítajú")
            check(tu.minimums_from_manifest(m + b" ", sig, pub) is None, "zmenený manifest = podpis nesedí = žiadne minimá")
            check(tu.minimums_from_manifest(m, sig, "00" * 32) is None and tu.minimums_from_manifest(m, sig, tu.PUBLIC_KEY) is None, "cudzí kľúč = žiadne minimá")
            bad = manifest_bytes(app="other")
            check(tu.minimums_from_manifest(bad, openssl_sign(folder, key_file, bad), pub) is None, "manifest inej appky sa odmietne")
            old = manifest_bytes(version="not-a-version")
            check(tu.minimums_from_manifest(old, openssl_sign(folder, key_file, old), pub) is None, "zlé číslo verzie vydania sa odmietne")
            plain = manifest_bytes()
            check(tu.minimums_from_manifest(plain, openssl_sign(folder, key_file, plain), pub) == ("3.6.0", {}), "manifest bez tool_minimums = žiadne minimá (staré vydania)")
            # sťahovanie: https, aktuálnejší manifest vyhrá, starší sa neprijme
            def served(manifest, signature):
                def fetch(url, limit):
                    if url.endswith(".sig"):
                        return signature
                    if url.endswith("update.json"):
                        return manifest
                    raise AssertionError(url)
                return fetch
            fetch_new = served(m, sig)
            packed = tu.refresh_minimums("https://x/releases", fetch_new, None, pub)
            check(packed is not None and tu.unpack_manifest(packed, pub)[1]["ghostscript"].block, "obnovenie: stiahnuté a uložené")
            older = manifest_bytes(version="3.5.0", minimums={})
            check(tu.refresh_minimums("https://x/releases", served(older, openssl_sign(folder, key_file, older)), packed, pub) is None,
                  "obnovenie: starší manifest minimá neznižuje")
            check(tu.refresh_minimums("https://x/releases", served(m, b"AAAA"), packed, pub) is None
                  and tu.refresh_minimums("https://x/releases", lambda u, l: 1 / 0, packed, pub) is None, "obnovenie: zlý podpis a chyba siete")
            check(tu.unpack_manifest(packed, pub) is not None and tu.unpack_manifest(packed.replace('"m": "', '"m": "AA'), pub) is None
                  and tu.unpack_manifest("{}", pub) is None and tu.unpack_manifest(None, pub) is None and tu.unpack_manifest("x" * 300000, pub) is None,
                  "uložený manifest sa overí znova; upravený sa zahodí")
            # upravený uložený text s nižšími minimami nepomôže: podpis by nesedel
            tampered = _json.loads(packed)
            tampered["m"] = _b64.b64encode(manifest_bytes(minimums={"ghostscript": {"min": "1"}})).decode()
            check(tu.unpack_manifest(_json.dumps(tampered), pub) is None, "podvrhnutý uložený manifest sa zahodí")
else:
    print("preskočené: openssl nie je k dispozícii (podpisy)")


# --- Vlastná cesta k pomocnému programu (rsc_paths.custom_tool): kontrola cesty a použitie v každom hľadaní programu -------------
import json as _tp_json  # noqa: E402
import shutil as _tp_shutil  # noqa: E402
import rsc_paths as _rp  # noqa: E402
import rsc_cast as _cast  # noqa: E402
import rsc_cloud as _cloud  # noqa: E402
import rsc_info as _info  # noqa: E402
import rsc_transcribe as _transcribe  # noqa: E402
import rsc_translate as _translate  # noqa: E402

if sys.platform == "win32":
    check(_rp._on_network("\\\\server\\share\\ffmpeg.exe") and _rp._on_network("//server/share/x.exe"), "Windows: cesta UNC je sieťová")
    print("preskočené: vlastné cesty (POSIX časť)")
else:
    _tp = Path(tempfile.mkdtemp(prefix="rsc-toolpaths-"))
    _tp.chmod(0o755)

    def _fake(folder: str, name: str, mode: int = 0o755) -> str:
        directory = _tp / folder
        directory.mkdir(parents=True, exist_ok=True)
        directory.chmod(0o755)
        path = directory / name
        path.write_text("#!/bin/sh\necho 1\n")
        path.chmod(mode)
        return str(path)

    def _use(mapping: dict | None) -> None:
        _rp.set_settings_reader(lambda key: _tp_json.dumps(mapping) if mapping is not None and key == "toolPaths" else None)

    _saved_reader = _rp._reader[0]
    try:
        _use({})
        good = _fake("good", "ffmpeg")
        check(_rp.tool_path_problem("ffmpeg", good) is None, "vlastná cesta: platný súbor")
        check(_rp.tool_path_problem("ffmpeg", "good/ffmpeg") == "cesta musí byť úplná (absolútna)", "vlastná cesta: relatívna sa odmietne")
        check(_rp.tool_path_problem("ffmpeg", str(_tp / "good" / "none")) == "súbor neexistuje", "vlastná cesta: chýbajúci súbor")
        check("obyčajný súbor" in str(_rp.tool_path_problem("ffmpeg", str(_tp / "good"))), "vlastná cesta: priečinok (alebo balík .app) sa odmietne")
        plain = _fake("plain", "ffmpeg", 0o644)
        check(_rp.tool_path_problem("ffmpeg", plain) == "súbor nie je spustiteľný", "vlastná cesta: nespustiteľný súbor")
        check(_rp.tool_path_problem("ffmpeg", _fake("wrong", "curl")) == "názov súboru nezodpovedá programu", "vlastná cesta: zlé meno súboru")
        with __import__("unittest.mock", fromlist=["patch"]).patch.object(_rp, "_private_group", lambda *a, **k: False):   # stroj môže mať súkromnú skupinu: test na nej nezávisí
            check(_rp.tool_path_problem("ffmpeg", _fake("g", "ffmpeg", 0o775)) is not None, "vlastná cesta: súbor zapisovateľný pre skupinu")
        _world = _fake("w", "ffmpeg")
        os.chmod(os.path.dirname(_world), 0o777)
        check(_rp.tool_path_problem("ffmpeg", _world) is not None, "vlastná cesta: priečinok zapisovateľný pre všetkých")
        (_tp / "loose").mkdir()
        os.chmod(_tp / "loose", 0o777)
        os.symlink(good, _tp / "loose" / "ffmpeg")
        check(_rp.tool_path_problem("ffmpeg", str(_tp / "loose" / "ffmpeg")) is not None, "vlastná cesta: odkaz vo voľnom priečinku")
        check(_rp.tool_path_problem("ffmpeg", good, uid=os.getuid() + 4321) is not None, "vlastná cesta: súbor cudzieho používateľa")
        check(_rp.tool_path_problem("nonsense", good) == "neznámy nástroj", "vlastná cesta: neznámy nástroj")
        check(_cloud._usable is _rp.trusted_executable and _cloud.ADMIN_GID == _rp.ADMIN_GID, "kontrola dôveryhodnosti je jedna (rsc_cloud ju len preberá)")

        # Každé hľadanie programu: bez nastavenia ako doteraz, s platnou cestou ju vráti, s neplatnou sa vráti k bežnému hľadaniu
        os.environ.pop("RSC_GS", None)
        _bin = {"ffmpeg": good, "ffprobe": _fake("good", "ffprobe"), "whisper-cli": _fake("wh", "whisper-cli"), "rclone": _fake("rc", "rclone"),
                "ollama": _fake("ol", "ollama"), "git": _fake("gt", "git"), "soffice": _fake("lo", "soffice"), "gs": _fake("gsd", "gs"),
                "qpdf": _fake("qp", "qpdf"), "pdftoppm": _fake("pp", "pdftoppm"), "pdftotext": _fake("pp", "pdftotext"),
                "tesseract": _fake("te", "tesseract"), "7z": _fake("sz", "7zz"), "mkvmerge": _fake("mk", "mkvmerge"), "pdfunite": _fake("pp", "pdfunite")}
        finders = {
            "ffmpeg": [lambda: rsc_pdf.which_safe("ffmpeg"), lambda: _cast.find_tool("ffmpeg"), lambda: _transcribe.find_tool("ffmpeg")],
            "ffprobe": [lambda: _cast.find_tool("ffprobe"), lambda: _transcribe.find_tool("ffprobe")],
            "whisper-cli": [lambda: _transcribe.find_tool("whisper-cli"), lambda: _transcribe.find_tool("whisper-cpp"), lambda: rsc_pdf.which_safe("whisper-cli")],
            "rclone": [lambda: _cloud.find_rclone()], "ollama": [lambda: _translate.find_ollama()],
            "git": [lambda: _info.find_git(rsc_pdf.which_safe)],
            "soffice": [lambda: _cast.find_tool("soffice"), lambda: rsc_pdf.which_safe("libreoffice")],
            "gs": [lambda: rsc_pdf.ghostscript_tool(), lambda: rsc_pdf.which_safe("gs")],
            "qpdf": [lambda: rsc_pdf.which_safe("qpdf")], "pdftoppm": [lambda: _cast.find_tool("pdftoppm"), lambda: rsc_pdf.which_safe("pdftoppm")],
            "pdftotext": [lambda: rsc_pdf.which_safe("pdftotext")], "tesseract": [lambda: rsc_pdf.which_safe("tesseract")],
            "7z": [lambda: rsc_pdf.which_safe("7zz")], "mkvmerge": [lambda: rsc_pdf.which_safe("mkvmerge")], "pdfunite": [lambda: rsc_pdf.which_safe("pdfunite")],
        }
        try:
            import rscc_tui as _tui  # noqa: E402 – potrebuje „rich“; bez neho sa táto skúška preskočí
            import rscc as _core  # noqa: E402
            _tui.core = _core   # inak ho nastaví až spustenie rozhrania (rscc_tui.run)
            finders["ffprobe"].append(lambda: _tui.find_ffprobe())
        except ImportError:
            print("preskočené: rscc_tui.find_ffprobe (chýba rich)")
        for tool, funcs in finders.items():
            _use({})
            before = [f() for f in funcs]
            _use({tool: _bin[tool]})
            check(all(f() == _bin[tool] for f in funcs), f"vlastná cesta: každé hľadanie ({tool}) vráti nastavenú cestu")
            _use({tool: plain if tool == "ffmpeg" else _fake("bad-" + tool, "x" + tool, 0o755)})
            check([f() for f in funcs] == before, f"vlastná cesta: neplatná ({tool}) sa nepoužije, hľadá sa ako doteraz")
            _use({})
            check([f() for f in funcs] == before, f"vlastná cesta: bez nastavenia ({tool}) je výsledok rovnaký")
        # Spoločník: ffprobe vedľa ffmpeg, mkvextract vedľa mkvmerge
        _use({"ffmpeg": good})
        check(_rp.custom_tool("ffprobe") == _bin["ffprobe"] and _cast.find_tool("ffprobe") == _bin["ffprobe"], "vlastná cesta: ffprobe z priečinka ffmpeg")
        _fake("mk", "mkvextract")
        _use({"mkvmerge": _bin["mkvmerge"]})
        check(_rp.custom_tool("mkvextract") == str(_tp / "mk" / "mkvextract"), "vlastná cesta: mkvextract z priečinka mkvmerge")
        _use({"qpdf": _bin["qpdf"]})
        check(_rp.custom_tool("mkvextract") is None and _rp.custom_tool("ffprobe") is None, "vlastná cesta: spoločník bez hlavného programu sa nehľadá")
        # Stav a zmena nastavenia
        _use({"ffmpeg": plain})
        check(_rp.custom_status("ffmpeg") == (None, "súbor nie je spustiteľný"), "vlastná cesta: stav neplatnej cesty nesie dôvod")
        _use({"ffmpeg": good, "rclone": _bin["rclone"]})
        packed, reason = _rp.changed_tool_paths("qpdf", _bin["qpdf"])
        check(reason is None and _tp_json.loads(packed) == {"ffmpeg": good, "rclone": _bin["rclone"], "qpdf": _bin["qpdf"]}, "vlastná cesta: pridanie nechá ostatné cesty")
        check(_rp.changed_tool_paths("qpdf", plain) == (None, "názov súboru nezodpovedá programu"), "vlastná cesta: neplatná sa neuloží")
        packed, reason = _rp.changed_tool_paths("ffmpeg", None)
        check(reason is None and _tp_json.loads(packed) == {"rclone": _bin["rclone"]}, "vlastná cesta: vrátenie predvoleného")
        _rp.set_settings_reader(lambda key: "toto nie je JSON")
        check(_rp.tool_paths() == {} and _rp.custom_tool("ffmpeg") is None, "vlastná cesta: pokazené nastavenie sa ticho ignoruje")
        _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": 5, "nonsense": good, "gs": ""}))
        check(_rp.tool_paths() == {}, "vlastná cesta: cudzie kľúče a nesprávne hodnoty sa vynechajú")

        # rscc: číta nastavenie, `rscc tools path` ho mení len cez príkaz; MCP ho zmeniť nevie
        import rscc  # noqa: E402
        check(_rp._reader[0] is not None, "rscc nastaví zdroj nastavení pre vlastné cesty")
        rscc.Settings._cache = {"toolPaths": _tp_json.dumps({"ffmpeg": good})}
        _rp.set_settings_reader(rscc.Settings.value)
        check(_rp.custom_tool("ffmpeg") == good, "rscc: vlastná cesta sa číta z nastavení okna")
        saved: list = []
        _real_write = rscc.Settings.write_text
        rscc.Settings.write_text = staticmethod(lambda key, value: saved.append((key, value)))
        try:
            import contextlib as _ctx, io as _io
            with _ctx.redirect_stdout(_io.StringIO()), _ctx.redirect_stderr(_io.StringIO()):
                check(rscc.cmd_tools(["path", "qpdf", _bin["qpdf"]]) == rscc.EXIT_OK and saved and saved[-1][0] == "toolPaths"
                      and _tp_json.loads(saved[-1][1]) == {"ffmpeg": good, "qpdf": _bin["qpdf"]}, "rscc tools path TOOL CESTA uloží platnú cestu")
                count = len(saved)
                check(rscc.cmd_tools(["path", "qpdf", plain]) == rscc.EXIT_FAILED and len(saved) == count, "rscc tools path: neplatná cesta sa neuloží")
                check(rscc.cmd_tools(["path", "ffmpeg", "--reset"]) == rscc.EXIT_OK and _tp_json.loads(saved[-1][1]) == {}, "rscc tools path TOOL --reset")
                check(rscc.cmd_tools(["path"]) == rscc.EXIT_OK and rscc.cmd_tools(["path", "--json"]) == rscc.EXIT_OK, "rscc tools path vypíše zoznam")
                for bad in (["path", "nonsense", good], ["path", "ffmpeg"], ["list"], []):
                    try:
                        rscc.cmd_tools(bad)
                        check(False, f"rscc tools: zlé použitie {bad}")
                    except rscc.UsageError:
                        check(True, f"rscc tools: zlé použitie {bad}")
        finally:
            rscc.Settings.write_text = _real_write
            rscc.Settings._cache = None
        mcp_source = (Path(__file__).resolve().parent / "rscc_mcp.py").read_text(encoding="utf-8")
        check(all(word not in mcp_source for word in ("toolPaths", "cmd_tools", "write_text", "changed_tool_paths", "set_tool_path")),
              "MCP: nastavenie vlastných ciest sa cez MCP zmeniť nedá")
        check("tools" in rscc.COMMANDS and "tools path" in rscc.help_text("tools") and "rscc tools" in rscc.help_text("main"), "rscc: príkaz tools je v pomoci")
    finally:
        _rp.set_settings_reader(_saved_reader)
        _tp_shutil.rmtree(_tp, ignore_errors=True)


# --- Vlastná cesta, druhé kolo: články cesty, súkromná skupina, pokazené nastavenie, INI, disk bez vlastníkov, Windows (len na Windowse) ------
import threading  # noqa: E402
import unittest.mock as _mock  # noqa: E402

if sys.platform != "win32":
    _t2 = Path(tempfile.mkdtemp(prefix="rsc-toolpaths2-"))
    _t2.chmod(0o755)

    def _f2(folder: str, name: str, mode: int = 0o755) -> str:
        directory = _t2 / folder
        directory.mkdir(parents=True, exist_ok=True)
        directory.chmod(0o755)
        path = directory / name
        path.write_text("#!/bin/sh\necho 1\n")
        path.chmod(mode)
        return str(path)

    _saved_reader2 = _rp._reader[0]
    try:
        _ff = _f2("trusted", "ffmpeg")
        # M1: odkazy na priečinky v ľubovoľnej hĺbke
        (_t2 / "P").mkdir()
        os.symlink(_t2 / "trusted", _t2 / "P" / "bin")
        os.chmod(_t2 / "P", 0o777)
        _via = _rp.trust_problem(str(_t2 / "P" / "bin" / "ffmpeg"))
        check(_via is not None and str(_t2 / "P") in _rp.render(_via), "odkaz na priečinok vo voľnom priečinku sa odmietne a dôvod pomenuje priečinok")
        check(_rp.tool_path_problem("ffmpeg", str(_t2 / "P" / "bin" / "ffmpeg")) is not None, "vlastná cesta: P/bin/ffmpeg cez voľný priečinok sa odmietne")
        (_t2 / "N1").mkdir()
        (_t2 / "N2").mkdir()
        os.symlink(_t2 / "N2", _t2 / "N1" / "a")
        os.symlink(_t2 / "trusted", _t2 / "N2" / "b")
        check(_rp.trust_problem(str(_t2 / "N1" / "a" / "b" / "ffmpeg")) is None, "vnorené odkazy na priečinky v bežných priečinkoch prejdú")
        os.chmod(_t2 / "N2", 0o777)
        check(_rp.trust_problem(str(_t2 / "N1" / "a" / "b" / "ffmpeg")) is not None, "vnorený odkaz na priečinok vo voľnom priečinku sa odmietne")
        os.chmod(_t2 / "N2", 0o755)
        (_t2 / "L").mkdir()
        os.symlink(_t2 / "L" / "two", _t2 / "L" / "one")
        os.symlink(_t2 / "L" / "one", _t2 / "L" / "two")
        check(_rp.trust_problem(str(_t2 / "L" / "one" / "ffmpeg")) is not None, "slučka odkazov sa odmietne (bez zacyklenia)")
        _tmpdir = Path("/tmp") / f"rsc-toolpaths2-{os.getpid()}"
        _tmpdir.mkdir()
        (_tmpdir / "ffmpeg").write_text("#!/bin/sh\n")
        (_tmpdir / "ffmpeg").chmod(0o755)
        check(_rp.trust_problem(str(_tmpdir / "ffmpeg")) is None and _rp.trust_problem(_ff) is None, "/tmp, /var (odkazy systému) prejdú")
        _tp_shutil.rmtree(_tmpdir, ignore_errors=True)
        for _brew in ("/opt/homebrew/bin/ffmpeg", "/opt/homebrew/bin/qpdf", "/usr/local/bin/ffmpeg"):
            if os.path.islink(_brew):
                check(_rp.trust_problem(_brew) is None, f"Homebrew odkaz {_brew} prejde")
                break
        check(_rp.trust_problem("/bin/ls") is None, "systémový program prejde (/bin/ls)")
        # M2: súkromná skupina (umask 002); dôvody pomenujú prvok
        _gw = _f2("gw", "ffmpeg", 0o775)
        os.chmod(_t2 / "gw", 0o775)
        with _mock.patch.object(_rp, "_private_group", lambda *a, **k: False):   # nezávisle od súkromnej skupiny stroja
            _gw_problem = _rp.trust_problem(_gw)
        check(_gw_problem is not None and _gw_problem.element in (os.path.realpath(str(_t2 / "gw")), os.path.realpath(_gw)), "dôvod pomenuje priečinok alebo súbor")
        with _mock.patch.object(_rp, "_private_group", lambda gid, me: True):
            check(_rp.trust_problem(_gw) is None, "súkromná skupina: priečinok aj súbor 775 prejdú")
        with _mock.patch.object(_rp, "_private_group", lambda gid, me: False):
            check(_rp.trust_problem(_gw) is not None, "nesúkromná skupina: 775 sa odmietne")
        os.chmod(_t2 / "gw", 0o755)
        os.chmod(_gw, 0o666)
        with _mock.patch.object(_rp, "_private_group", lambda gid, me: True):
            check(_rp.trust_problem(_gw) is not None, "súbor zapisovateľný pre všetkých sa neprijme ani so súkromnou skupinou")
        # Súkromná skupina: pozitívny dôkaz z lokálnych súborov (adresárová služba = nie je súkromná); na macOS nikdy
        _pw = "root:x:0:0:r:/root:/bin/sh\nanna:x:1000:1000:A:/home/anna:/bin/sh\nbob:x:1001:1001:B:/home/bob:/bin/sh\n"
        _gr = "root:x:0:\nanna:x:1000:\nbob:x:1001:\n"
        with _mock.patch.object(_rp, "IS_MAC", False), _mock.patch.object(_rp, "ON_WINDOWS", False):
            check(_rp._private_group(1000, 1000, _pw, _gr), "súkromná skupina: názov = moje meno, gid = moja primárna, nikto iný")
            check(not _rp._private_group(1000, 1000, _pw, "anna:x:1000:bob\n"), "skupina s ďalším členom nie je súkromná")
            check(not _rp._private_group(1000, 1000, _pw + "carol:x:1002:1000::/h:/bin/sh\n", _gr), "skupinu ako primárnu má aj iný používateľ")
            check(not _rp._private_group(1000, 1000, _pw, "users:x:1000:\n"), "skupina s iným menom než používateľ nie je súkromná")
            check(not _rp._private_group(1000, 1000, "root:x:0:0:r:/root:/bin/sh\n", _gr), "používateľ nie je v lokálnom passwd (LDAP/SSSD) = nie je súkromná")
            check(not _rp._private_group(1000, 1000, _pw, "root:x:0:\n"), "skupina nie je v lokálnom group (adresárová služba) = nie je súkromná")
            check(not _rp._private_group(1000, 1000, _pw, _gr + "anna2:x:1000:\n"), "dva riadky skupiny s rovnakým gid = nie je súkromná")
            check(not _rp._private_group(1001, 1000, _pw, _gr), "cudzia primárna skupina nie je súkromná")
            check(not _rp._private_group(1000, 1000, None, None) or os.path.exists("/etc/passwd"), "chýbajúce lokálne súbory = nie je súkromná")
        with _mock.patch.object(_rp, "IS_MAC", True):
            check(not _rp._private_group(1000, 1000, _pw, _gr), "macOS: súkromné skupiny neexistujú (staff je spoločná)")
        # M3: pokazené nastavenie nikdy nevyhodí výnimku
        for _bad in ("[" * 200000, "[" * 60000, "x" * 70000, '{"ffmpeg": ' + "[" * 50000, "null", "5", '{"ffmpeg": {"path": 5}}'):
            _rp.set_settings_reader(lambda key, _b=_bad: _b)
            check(_rp.tool_paths() == {} and _rp.custom_tool("ffmpeg") is None and _rp.custom_for_name("ffmpeg") is None, f"pokazené nastavenie ({_bad[:12]!r}…) = žiadne cesty")
        def _boom(key):
            raise RuntimeError("zdroj nastavení padol")
        _rp.set_settings_reader(_boom)
        check(_rp.tool_paths() == {} and _rp.custom_tool("ffmpeg") is None, "zdroj nastavení, ktorý vyhodí výnimku = žiadne cesty")
        _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": "/x/\ud800"}))
        check(_rp.custom_tool("ffmpeg") is None and _rp.custom_status("ffmpeg")[1] is not None, "osamelý surrogát v ceste = neplatná cesta, nie výnimka")
        check(_rp.tool_path_problem("ffmpeg", "/x/\ud800y") == _rp.R_CHARS and _rp.trust_problem("/x/\ud800y") is not None, "osamelý surrogát: dôvod, nie UnicodeEncodeError")
        check(_rp.tool_path_problem("ffmpeg", "/" + "a" * 5000) == _rp.R_LONG, "príliš dlhá cesta")
        for _ch in ("\n", "\u2028", "\u2029", "\x85", "\x00", "\x1c"):
            check(_rp.tool_path_problem("ffmpeg", _ff + _ch) == _rp.R_CHARS, f"riadiaci znak {_ch!r} v ceste sa odmietne")
        import rscc as _rscc2  # noqa: E402
        import contextlib as _ctx2, io as _io2  # noqa: E402
        with _ctx2.redirect_stdout(_io2.StringIO()), _ctx2.redirect_stderr(_io2.StringIO()):
            _real_write2 = _rscc2.Settings.write_text
            _rscc2.Settings.write_text = staticmethod(lambda key, value: None)
            try:
                check(_rscc2.cmd_tools(["path", "ffmpeg", os.fsdecode(b"/x\xff")]) == _rscc2.EXIT_FAILED, "rscc tools path s neplatným UTF-8 = čistá chyba")
            finally:
                _rscc2.Settings.write_text = _real_write2
        # L1: JSON čisto ASCII; INI okružná cesta cez zapisovač rscc aj jeho čítanie
        _rp.set_settings_reader(lambda key: None)
        _weird = str(_t2 / "ť zvláštna , ; % \\ é \" mapa")
        os.makedirs(_weird, exist_ok=True)
        os.chmod(_weird, 0o755)
        _wf = os.path.join(_weird, "ffmpeg")
        Path(_wf).write_text("#!/bin/sh\n")
        os.chmod(_wf, 0o755)
        _packed, _why = _rp.changed_tool_paths("ffmpeg", _wf)
        check(_why is None and _packed.isascii() and _tp_json.loads(_packed) == {"ffmpeg": _wf}, "JSON s divnými znakmi je čisto ASCII a vráti sa nezmenený")
        _ini = _t2 / "cfg" / "rsync-commander.conf"
        _ini.parent.mkdir()
        _ini.write_text("[General]\nfoo=1\n[Other]\nbar=2\n", encoding="utf-8")
        _rscc2.write_qt_ini_value(_ini, "toolPaths", _packed)
        _real_ini = _rscc2.qt_ini_path
        _rscc2.qt_ini_path = lambda portable_too=True: _ini
        _real_on_mac = _rscc2.ON_MAC
        _real_on_win = _rscc2.ON_WINDOWS
        _rscc2.ON_MAC = False
        _rscc2.ON_WINDOWS = False
        try:
            _rscc2.Settings._cache = None
            _read = _rscc2.Settings.value("toolPaths")
            check(_read == _packed and _tp_json.loads(_read) == {"ffmpeg": _wf} and _rscc2.Settings.value("foo") == "1", "INI: zápis a čítanie rscc vrátia ten istý JSON aj s úvodzovkami, ; , % a \\")
        finally:
            _rscc2.qt_ini_path = _real_ini
            _rscc2.ON_MAC, _rscc2.ON_WINDOWS = _real_on_mac, _real_on_win
            _rscc2.Settings._cache = None
        # L9: práva súboru, odkaz na INI, dočasný súbor
        _ini.chmod(0o640)
        _rscc2.write_qt_ini_value(_ini, "x", "1")
        check(stat.S_IMODE(_ini.stat().st_mode) == 0o640 and not list(_ini.parent.glob("*.rscc-*")), "INI: pôvodné práva ostanú a dočasný súbor nezostane")
        _target = _t2 / "cfg" / "real.conf"
        _target.write_text("[General]\na=1\n", encoding="utf-8")
        _link = _t2 / "cfg" / "link.conf"
        os.symlink(_target, _link)
        _rscc2.write_qt_ini_value(_link, "b", "2")
        check(_link.is_symlink() and "b=" in _target.read_text(encoding="utf-8"), "INI: odkaz sa nenahradí, zapíše sa do cieľa")
        _spy_modes: list = []
        _real_open = os.open
        def _spy_open(path, flags, mode=0o777, *a, **k):
            if ".rscc-" in str(path):
                _spy_modes.append((flags & os.O_EXCL, mode))
            return _real_open(path, flags, mode, *a, **k)
        with _mock.patch("os.open", _spy_open):
            _rscc2.write_qt_ini_value(_ini, "y", "1")
        check(_spy_modes and _spy_modes[0] == (os.O_EXCL, 0o600), "INI: dočasný súbor vzniká s O_EXCL a právami 0600")
        # L8: dlho bežiaci proces uvidí zmenu najneskôr o 5 s; čítanie je bezpečné pre vlákna a pri chybe ostanú staré hodnoty
        _S = _rscc2.Settings
        _real_read = _S._read
        _reads: list = []
        _source = {"values": {"toolPaths": "{}", "foo": "1"}, "ok": True}
        _S._read = staticmethod(lambda: (_reads.append(1), (dict(_source["values"]), _source["ok"]))[1])
        try:
            _S._cache = {"toolPaths": "{}", "foo": "1"}
            _S._loaded = time.monotonic() - 10
            _source["values"] = {"toolPaths": "{\"ffmpeg\": \"/n\"}", "foo": "1"}
            check(_S.value("toolPaths") == "{\"ffmpeg\": \"/n\"}" and len(_reads) == 1, "rscc: toolPaths sa po 5 s načíta znova")
            _reads.clear()
            check(_S.value("toolPaths") == "{\"ffmpeg\": \"/n\"}" and not _reads, "rscc: čerstvé nastavenie sa nenačítava znova")
            _S._loaded = time.monotonic() - 10
            _source["ok"], _source["values"] = False, {}
            check(_S.value("toolPaths") == "{\"ffmpeg\": \"/n\"}" and _S.value("foo") == "1", "rscc: zlyhané opakované čítanie nevymaže staré hodnoty")
            _source["ok"] = True
            # vlákna: veľa čitateľov a vynútené opakované čítania – nikdy výnimka ani prázdna odpoveď
            _source["values"] = {"toolPaths": "{}", "foo": "1"}
            _S._cache = {"toolPaths": "{}", "foo": "1"}
            _S._loaded = time.monotonic()
            _errors: list = []
            _stop = threading.Event()
            def _reader_thread():
                try:
                    while not _stop.is_set():
                        if _S.value("foo") != "1" or _S.value("toolPaths") is None:
                            _errors.append("prázdna odpoveď")
                            return
                except Exception as problem:  # noqa: BLE001
                    _errors.append(repr(problem))
            _threads = [threading.Thread(target=_reader_thread) for _ in range(8)]
            for _thread in _threads:
                _thread.start()
            for _ in range(300):
                _S._loaded = time.monotonic() - 10   # vynúti opakované čítanie
                time.sleep(0.0005)
            _stop.set()
            for _thread in _threads:
                _thread.join()
            check(not _errors, f"rscc: čitatelia z viacerých vlákien pri opakovaných čítaniach nedostanú výnimku ani prázdnu odpoveď ({_errors[:1]})")
        finally:
            _S._read = _real_read
            _S._cache = None
            _S._loaded = 0.0
        # L4: disk bez vlastníkov súborov (vymeniteľný) – vstrekovaný detektor
        _rp.set_settings_reader(lambda key: None)
        _saved_det = _rp.no_owner_detector[0]
        _rp.no_owner_detector[0] = lambda real: True
        try:
            check(_rp.tool_path_problem("ffmpeg", _ff) == _rp.R_NOOWNERS and _rp.R_NOOWNERS.startswith("Disk bez vlastníkov"), "disk bez vlastníkov súborov alebo sieťový disk sa odmietne s vlastným dôvodom")
        finally:
            _rp.no_owner_detector[0] = _saved_det
        check(_rp.tool_path_problem("ffmpeg", _ff) is None, "bežný disk: detektor nič nehlási")
        _mi = _t2 / "mountinfo"
        _mi.write_text("20 1 8:1 / / rw - ext4 /dev/sda1 rw\n40 20 8:17 / /media/anna/KL\\040UC rw - exfat /dev/sdb1 rw\n41 20 0:50 / /mnt/share rw - cifs //x/y rw\n")
        check(_rp._linux_fstype("/media/anna/KL UC/bin/ffmpeg", str(_mi)) == "exfat" and _rp._linux_fstype("/home/a/x", str(_mi)) == "ext4"
              and _rp._linux_fstype("/mnt/share/x", str(_mi)) == "cifs" and "exfat" in _rp.NO_OWNER_FS and "ext4" not in _rp.NO_OWNER_FS, "Linux: typ disku z mountinfo (aj s medzerou v mene)")
        _mi2 = _t2 / "mountinfo2"
        _mi2.write_text("20 1 8:1 / / rw - ext4 /dev/sda1 rw\n"
                        "30 20 0:40 / /mnt/a rw - fuse.sshfs u@h:/ rw\n31 20 0:41 / /mnt/b rw - fuse.ceph-fuse ceph rw\n32 20 0:42 / /mnt/c rw - fuse.glusterfs g rw\n"
                        "33 20 0:43 / /mnt/d rw - fuse x rw\n34 20 0:44 / /mnt/e rw - fuse.gocryptfs g rw\n35 20 0:45 / /mnt/f rw - fuseblk /dev/sdb1 rw\n"
                        "36 20 0:46 / /mnt/g rw - fuse.unknown-thing u rw\n37 20 0:47 / /mnt/h rw - overlay o rw\n")
        _kinds = {point: _rp._linux_fstype(point + "/x", str(_mi2)) for point in ("/mnt/a", "/mnt/b", "/mnt/c", "/mnt/d", "/mnt/e", "/mnt/f", "/mnt/g", "/mnt/h", "/home")}
        _verdicts_fs = {point: _rp.fs_without_owners(kind) for point, kind in _kinds.items()}
        check(_verdicts_fs == {"/mnt/a": True, "/mnt/b": True, "/mnt/c": True, "/mnt/d": True, "/mnt/e": False, "/mnt/f": True, "/mnt/g": True, "/mnt/h": False, "/home": False},
              f"Linux FUSE: každé fuse/fuse.* je bez vlastníkov, okrem miestnych (gocryptfs…) {_verdicts_fs}")
        if sys.platform == "darwin":
            _info = _rp._mac_statfs("/tmp")
            check(_info is not None and _info[1] in ("apfs", "hfs") and not _info[0] & 0x00200000, f"macOS: statfs /tmp = {_info}")
        # Spoločník preberá potvrdenie hlavného programu; neočakávaná výnimka z kontroly = všeobecný dôvod, nie výnimka
        _sib = Path(_ff).with_name("ffprobe")
        _sib.write_text("#!/bin/sh\n")
        _sib.chmod(0o755)
        _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": {"path": _ff, "shared": True}}))
        check(_rp.custom_shared("ffmpeg") and _rp.custom_shared("ffprobe") and _rp.custom_tool("ffprobe") == str(_sib), "spoločník ffprobe preberá potvrdenie „zdieľané“ od ffmpeg")
        _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": _ff}))
        check(not _rp.custom_shared("ffprobe"), "spoločník bez potvrdenia hlavného programu nie je „zdieľaný“")
        import ctypes as _ct
        def _explode(*args, **kwargs):
            raise _ct.ArgumentError("zlý argument")
        with _mock.patch.object(_rp, "_check", _explode):
            _res = _rp.choose_tool_path("ffmpeg", _ff)
            check(_res[0] is None and _res[1] == _rp.R_UNTRUSTED and _rp.changed_tool_paths("ffmpeg", _ff)[0] is None, "neočakávaná výnimka z kontroly = všeobecný dôvod, nikdy výnimka")
        with _mock.patch.object(_rp, "trust_problem", _explode):
            check(_rp.tool_path_problem("ffmpeg", _ff) == _rp.R_UNTRUSTED, "tool_path_problem: výnimka z kontroly = všeobecný dôvod")
        _packed3, _why3, _used3 = _rp.choose_tool_path("ffmpeg", _ff)
        check(_why3 is None and _used3 == _ff and _tp_json.loads(_packed3) == {"ffmpeg": _ff} and _rp.choose_tool_path("ffmpeg", _ff, resolved=True)[0] == _packed3, "choose_tool_path: vyhodnotená cesta sa vráti a potvrdenie s `resolved` dá to isté")
        # Zoznam súborových systémov a macOS
        check(all(name in _rp.NO_OWNER_FS for name in ("virtiofs", "vboxsf", "fuse.vmhgfs-fuse", "prl_fs", "fuse.gvfsd-fuse", "fuse.rclone", "davfs", "fuse.davfs2",
                                                       "ceph", "glusterfs", "lustre", "afs", "cifs", "nfs4", "exfat", "fuse.sshfs")) and "ext4" not in _rp.NO_OWNER_FS and "apfs" not in _rp.NO_OWNER_FS,
              "zoznam súborových systémov bez vlastníkov/sieťových")
        check(_rp.R_NOOWNERS.endswith("na miestny disk.") and "vymeniteľný" not in _rp.R_NOOWNERS and "domovsk" not in _rp.R_NOOWNERS, "dôvod pre disk bez vlastníkov: miestny disk, nie domovský priečinok")
        if sys.platform == "darwin":
            _info2 = _rp._mac_statfs("/")
            check(_info2 is not None and _info2[0] & _rp.MNT_LOCAL and not _rp._default_no_owner("/"), f"macOS: koreňový disk je miestny a má vlastníkov {_info2}")
            _fake_ro = lambda path: (0x00000001, "smbfs")   # noqa: E731 – nie miestny
            with _mock.patch.object(_rp, "_mac_statfs", _fake_ro):
                check(_rp._default_no_owner("/x"), "macOS: disk bez MNT_LOCAL je sieťový")
            with _mock.patch.object(_rp, "_mac_statfs", lambda path: (0x00001000 | _rp.MNT_IGNORE_OWNERSHIP, "msdos")):
                check(_rp._default_no_owner("/x"), "macOS: MNT_IGNORE_OWNERSHIP = bez vlastníkov")
            with _mock.patch.object(_rp, "_mac_statfs", lambda path: (0x00001000, "apfs")):
                check(not _rp._default_no_owner("/x"), "macOS: miestny APFS je v poriadku")
        # Odkaz ležiaci na disku bez vlastníkov (alebo sieťovom) sa odmietne, aj keď cieľ je na miestnom disku
        _nl = _t2 / "netlink"
        _nl.mkdir()
        os.symlink(_ff, _nl / "ffmpeg")
        os.symlink(_nl / "ffmpeg", _t2 / "chain-to-netlink")
        _rp.no_owner_detector[0] = lambda real: real.endswith("/netlink")
        try:
            check(_rp.trust_problem(str(_nl / "ffmpeg")) == _rp.R_NOOWNERS and _rp.trust_problem(str(_t2 / "chain-to-netlink")) == _rp.R_NOOWNERS
                  and _rp.trust_problem(_ff) is None, "odkaz (aj uprostred reťaze) na disku bez vlastníkov sa odmietne, cieľ sám prejde")
        finally:
            _rp.no_owner_detector[0] = _saved_det
        _rp.no_owner_detector[0] = lambda real: real.endswith("/ffmpeg")
        try:
            check(_rp.trust_problem(_ff) == _rp.R_NOOWNERS and not _rp.trusted_executable(_ff),
                  "obyčajný súbor na disku bez vlastníkov sa odmietne aj pri automatickom hľadaní")
        finally:
            _rp.no_owner_detector[0] = _saved_det
        check(_rp.trusted_executable(_ff), "ten istý súbor na bežnom disku prejde")

        # ACL: pravidlo nad záznamami (všade), Linux s náhradným čítaním, macOS so skutočným chmod +a
        _me, _all = os.getuid(), _rp.MAC_ACL_DANGEROUS
        def _entry(rights, tag=_rp.MAC_ACL_ALLOW, inherit=False, kind="group", number=12):
            return (tag, inherit, rights, kind, number)
        _others = _rp._mac_acl_allows_others
        check(all(_others([_entry(1 << bit)], _me, True) for bit in (2, 4, 5, 6, 12, 13)), "ACL: povolenie zápisu pre everyone")
        check(not _others([_entry(sum(1 << bit for bit in (1, 3, 7, 8, 9, 10, 11))), _entry(_all, tag=_rp.MAC_ACL_DENY), _entry(_all, inherit=True)], _me, False),
              "ACL: čítanie, zápis atribútov, zamietnutie a len-dedenie nevadia")
        check(not _others([_entry(_all, kind="user", number=_me), _entry(_all, kind="user", number=0)], _me, False), "ACL: ja a root smú")
        check(not _others([_entry(_all, number=80)], _me, True) and _others([_entry(_all, number=80)], _me, False)
              and _others([_entry(_all, kind="user", number=80)], _me, True) and _others([_entry(_all, kind=None, number=0)], _me, True),
              "ACL: admin len tam, kde sa mu už verí; nezistiteľný záznam je nedôveryhodný")
        def _acl_fails(*args):
            raise OSError(5, "io")
        with _mock.patch.object(_rp, "mac_acl_of", [_acl_fails]), _mock.patch.object(_rp, "linux_acl_of", [_acl_fails]), _mock.patch.object(_rp, "IS_MAC", True):
            check(_rp.trust_problem(_ff) == _rp.R_UNTRUSTED, "ACL sa nedá prečítať = nedôveryhodné")
        _gwf = _f2("posix", "ffmpeg", 0o775)
        os.chmod(_t2 / "posix", 0o755)
        with _mock.patch.object(_rp, "IS_MAC", False), _mock.patch.object(_rp, "_private_group", lambda gid, me: True):
            with _mock.patch.object(_rp, "linux_acl_of", [lambda path: False]):
                check(_rp.trust_problem(_gwf) is None, "Linux: súkromná skupina bez ACL prejde")
            with _mock.patch.object(_rp, "linux_acl_of", [lambda path: path == os.path.realpath(_gwf)]):
                check(_rp.trust_problem(_gwf) == _rp.R_FILE, "Linux: ACL na súbore so zápisom pre skupinu ruší výnimku")
            os.chmod(_t2 / "posix", 0o775)
            with _mock.patch.object(_rp, "linux_acl_of", [lambda path: path == os.path.realpath(str(_t2 / "posix"))]):
                check(_rp.trust_problem(_gwf) == _rp.R_DIR, "Linux: ACL na priečinku so zápisom pre skupinu ruší výnimku")
            os.chmod(_t2 / "posix", 0o755)
            os.chmod(_gwf, 0o755)
            # len testovaný súbor a jeho priečinok: nadradené priečinky testu môžu mať podľa umask (002) zápis pre skupinu
            with _mock.patch.object(_rp, "linux_acl_of", [lambda path: path in (os.path.realpath(_gwf), os.path.realpath(str(_t2 / "posix")))]):
                check(_rp.trust_problem(_gwf) is None, "Linux: ACL bez zápisu pre skupinu (maska) nevadí")
        if sys.platform == "darwin":
            _af = _f2("acl/bin", "ffmpeg")
            _ad = str(_t2 / "acl" / "bin")
            def _chmod_acl(*args):
                return subprocess.run(["/bin/chmod", *args], capture_output=True).returncode == 0
            check(_rp.trust_problem(_af) is None, "ACL: súbor bez ACL prejde")
            for _what, _target_path, _rule in (("súbore", _af, "everyone allow write"), ("súbore (append)", _af, "everyone allow append"),
                                              ("súbore (chown)", _af, "everyone allow chown"), ("súbore (skupina admin)", _af, "group:admin allow write"),
                                              ("priečinku (add_file)", _ad, "everyone allow add_file"), ("priečinku (delete_child)", _ad, "everyone allow delete_child"),
                                              ("priečinku (writesecurity)", _ad, "group:staff allow writesecurity"),
                                              ("vzdialenejšom priečinku", str(_t2 / "acl"), "everyone allow add_subdirectory")):
                _added = _chmod_acl("+a", _rule, _target_path)
                check(_added and _rp.trust_problem(_af) is not None and _rp.tool_path_problem("ffmpeg", _af) is not None, f"ACL na {_what} sa odmietne")
                _chmod_acl("-N", _target_path)
            import getpass as _getpass
            for _what, _target_path, _rule in (("zamietnutie", _ad, "everyone deny delete"), ("čítanie", _af, "everyone allow read"),
                                              ("len na dedenie", _ad, "everyone allow add_file,only_inherit,file_inherit"),
                                              ("admin na mojom priečinku", _ad, "group:admin allow add_file"), ("ja", _af, f"user:{_getpass.getuser()} allow write")):
                _added = _chmod_acl("+a", _rule, _target_path)
                check(_added and _rp.trust_problem(_af) is None, f"ACL {_what} prejde")
                _chmod_acl("-N", _target_path)
            os.symlink(_af, _t2 / "acl-link")
            check(_chmod_acl("-h", "+a", "everyone allow delete", str(_t2 / "acl-link")) and _rp.trust_problem(str(_t2 / "acl-link")) is not None,
                  "ACL na samotnom odkaze sa odmietne")
            import pwd as _pwd
            _home_acl = _rp._mac_acl(_pwd.getpwuid(_me).pw_dir)   # skutočný domovský priečinok (len čítanie)
            check(not _rp._mac_acl_allows_others(_home_acl, _me, False), "bežné „everyone deny delete“ na domovskom priečinku nevadí")
        # L5: whisper
        check("whisper" not in _rp.TOOL_NAMES["whisper-cli"] and _rp.custom_for_name("whisper") is None, "whisper-cli neprijme meno „whisper“ (openai-whisper)")
    finally:
        _rp.set_settings_reader(_saved_reader2)
        _tp_shutil.rmtree(_t2, ignore_errors=True)
else:
    print("preskočené: vlastné cesty podľa POSIX práv a odkazov (Windows nemá POSIX práva súborov; Windows má vlastný oddiel nižšie) (len POSIX)")


# Diferenciálna tabuľka: rovnaké prípady a verdikty ako v Sources/RsyncCommander/ToolPathsTests.swift (pathVerdict); zmena pravidla znakov
# alebo dĺžky sa musí urobiť v oboch jazykoch a v oboch tabuľkách naraz.
_VERDICTS = [
    ("/usr/bin/ffmpeg", "ok"), ("/opt/my folder/ffmpeg", "ok"), ("/a/\u0301b/c", "ok"), ("/a\u200db", "ok"), ("/a\u200cb", "ok"), ("/a\u00adb", "ok"),
    ("/a\ufe0fb", "ok"), ("/a\u0627\u200c\u0628", "ok"), ("/a\u00a0b", "ok"), ("/a\u00a1b", "ok"), ("/a\u2065b", "ok"), ("/a\u206ab", "ok"),
    ("/a\u202fb", "ok"), ("/a\U0001f600b", "ok"),
    ("/a\u202eb", "chars"), ("/a\u202ab", "chars"), ("/a\u202bb", "chars"), ("/a\u202cb", "chars"), ("/a\u202db", "chars"),
    ("/a\u200eb", "chars"), ("/a\u200fb", "chars"), ("/a\u061cb", "chars"), ("/a\u2066b", "chars"), ("/a\u2069b", "chars"),
    ("/a\u2028b", "chars"), ("/a\u2029b", "chars"), ("/a\nb", "chars"), ("/a\x00b", "chars"), ("/a\x1fb", "chars"), ("/a\x7fb", "chars"),
    ("/a\x85b", "chars"), ("/a\x9fb", "chars"), ("/a\tb", "chars"),
    ("/" + "a" * 4095, "ok"), ("/" + "a" * 4096, "long"), ("/" + "\u00e9" * 2047, "ok"), ("/" + "\u00e9" * 2048, "long"),
    ("/" + "\U0001f600" * 1023, "ok"), ("/" + "\U0001f600" * 1024, "long"), ("/" + "a" * 5000 + "\n", "long"),
]
_verdicts_bad = [(text[:20], want, _rp.path_verdict(text)) for text, want in _VERDICTS if _rp.path_verdict(text) != want]
check(not _verdicts_bad, f"znaky a dĺžka cesty: diferenciálna tabuľka {len(_VERDICTS)} prípadov {_verdicts_bad[:3]}")
check(_rp.path_verdict("/a\ud800b") == "chars", "znaky: osamelý surrogát (len Python)")
check(_rp._byte_length("é") == 2 and _rp._byte_length("\U0001f600") == 4 and _rp._byte_length("\ud800") == 3, "dĺžka sa počíta v bajtoch UTF-8")

# NULL DACL, podmienené a neznáme ACE, vnorené zátvorky
_ADMIN500 = "S-1-5-21-1-2-3-500"
check(not _rp.sddl_grants_shared_write("O:LAD:(A;;FA;;;LA)(A;;FA;;;SY)", me=_ADMIN500), "SDDL: LA je vstavaný Administrátor = ja, keď moje SID končí -500")
check(_rp.sddl_grants_shared_write("O:LAD:(A;;FA;;;SY)", me="S-1-5-21-1-2-3-1001") and _rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;LA)", me="S-1-5-21-1-2-3-1001")
      and _rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;LA)") and _rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;LG)", me=_ADMIN500),
      "SDDL: LA pre iného používateľa (a iné skratky pre Administrátora) sa neuznáva")
check(_rp.sddl_grants_shared_write("O:BAD:NO_ACCESS_CONTROL", me="S-1-5-21-1-2-3-1001"), "SDDL: NULL DACL (NO_ACCESS_CONTROL) = všetci = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAG:SY", me="S-1-5-21-1-2-3-1001"), "SDDL: chýbajúci DACL = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAD:(XA;;FA;;;S-1-5-21-1-2-3-1002;(Member_of{SID(BA)}))", me="S-1-5-21-1-2-3-1001"), "SDDL: podmienené povoľovacie ACE (XA) pre cudzie SID = zdieľané")
check(not _rp.sddl_grants_shared_write("O:BAD:(XA;;FA;;;BA;(Member_of{SID(BU)}))(A;;FA;;;SY)", me="S-1-5-21-1-2-3-1001"), "SDDL: podmienené ACE pre správcov je v poriadku")
check(not _rp.sddl_grants_shared_write("O:BAD:(XD;;FA;;;WD;(Member_of{SID(BU)}))(D;;FA;;;WD)(OD;;FA;;;WD)(A;;FA;;;SY)", me="S-1-5-21-1-2-3-1001"), "SDDL: zamietacie ACE (D, OD, XD) sa ignorujú")
check(_rp.sddl_grants_shared_write("O:BAD:(ZZ;;FA;;;S-1-5-21-1-2-3-1002)", me="S-1-5-21-1-2-3-1001"), "SDDL: neznámy povoľovací typ ACE pre cudzie SID = zdieľané")
check(not _rp.sddl_grants_shared_write("O:BAD:(ZZ;;FA;;;BA)", me="S-1-5-21-1-2-3-1001"), "SDDL: neznámy typ ACE pre dôveryhodné SID je v poriadku")
check(_rp.sddl_grants_shared_write("O:BAD:(A;;FA;;)", me="S-1-5-21-1-2-3-1001"), "SDDL: poškodené ACE bez SID = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAD:(A;;0xZZ;;;WD)", me="S-1-5-21-1-2-3-1001"), "SDDL: nečitateľná maska práv = zdieľané")
_M = "S-1-5-21-1-2-3-1001"
check(_rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;SY)S:(AU;;FA;;;WD)", me=_M), "SDDL: neželaná časť S: (nebola požadovaná) = zdieľané (zlyhá do zatvoreného)")
check(_rp.sddl_grants_shared_write("O:BAG:SYD:(A;;FA;;;SY)", me=_M), "SDDL: neželaná časť G: = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;SY", me=_M), "SDDL: nevyvážené zátvorky (chýba „)“) = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;SY))", me=_M), "SDDL: prebytočná „)“ = zdieľané")
check(_rp.sddl_grants_shared_write('O:BAD:(XA;;FA;;;BA;(Member_of{SID("BU)}))', me=_M), "SDDL: neuzavretá úvodzovka = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;SY)junk(A;;FA;;;SY)", me=_M), "SDDL: text medzi ACE = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAD:(A;;FA;;;SY)x", me=_M), "SDDL: text za ACE = zdieľané")
check(_rp.sddl_grants_shared_write("O:BAD:Q(A;;FA;;;SY)", me=_M), "SDDL: neznáme príznaky DACL = zdieľané")
check(_rp.sddl_grants_shared_write("garbage", me=_M) and _rp.sddl_grants_shared_write("", me=_M), "SDDL: nezmysel alebo prázdne = zdieľané")
check(not _rp.sddl_grants_shared_write("O:BAD:PAIAR(A;OICI;FA;;;SY)(A;;FA;;;BA)", me=_M), "SDDL: príznaky PAI a AR sú v poriadku")
check(not _rp.sddl_grants_shared_write('O:BAD:(XA;;FA;;;BA;(Member_of{SID(")(")}))(A;;FA;;;SY)', me=_M), "SDDL: zátvorky v úvodzovkách podmieneného ACE sa nepočítajú")
check(_rp.sddl_grants_shared_write('O:BAD:(XA;;FA;;;S-1-5-21-1-2-3-1002;(Member_of{SID("(")}))', me=_M), "SDDL: podmienené ACE s „(“ v úvodzovkách pre cudzie SID = zdieľané")
check(_rp.sddl_grants_shared_write('O:BAD:(A;;FA;;;SY)(XA;;FA;;;WD;(@Resource.x == ")"))', me=_M), "SDDL: „)“ v úvodzovkách nezavrie ACE predčasne; Everyone s FA = zdieľané")
# passwd/group: len ASCII číslice, CRLF, orezané medzery členov
with _mock.patch.object(_rp, "IS_MAC", False), _mock.patch.object(_rp, "ON_WINDOWS", False):
    _pw2 = "anna:x:1000:1000:A:/h:/bin/sh\r\n"
    check(_rp._private_group(1000, 1000, _pw2, "anna:x:1000: anna \r\n"), "passwd/group: CRLF a medzery okolo členov nevadia")
    check(not _rp._private_group(1000, 1000, "anna:x:+1000:1000:A:/h:/bin/sh\n", "anna:x:1000:\n"), "passwd: „+1000“ nie je platné uid")
    check(not _rp._private_group(1000, 1000, "anna:x:1000:\u0661\u0660\u0660\u0660:A:/h:/bin/sh\n", "anna:x:1000:\n"), "passwd: ne-ASCII číslice nie sú gid")
    check(not _rp._private_group(1000, 1000, "anna:x:1000:12345678901:A:/h:/bin/sh\n", "anna:x:1000:\n"), "passwd: viac než 10 číslic nie je gid")
    check(not _rp._private_group(1000, 1000, _pw2, "anna:x:\uff11\uff10\uff10\uff10:\n"), "group: celošírkové číslice nie sú gid")
# gid z príliš veľkého súboru sa nečíta
# SDDL a pravidlá pre Windows (čisté ladenie reťazcov, beží všade)
_ME = "S-1-5-21-111-222-333-1001"
_OTHER = "S-1-5-21-111-222-333-1002"
_DOM_USERS = "S-1-5-21-111-222-333-513"
_O = "O:BA"
check(_rp.sddl_grants_shared_write(_O + "D:(A;;FA;;;" + _OTHER + ")", me=_ME), "SDDL: iný používateľ s FA = zdieľané")
check(_rp.sddl_grants_shared_write(_O + "D:(A;;0x1301bf;;;" + _DOM_USERS + ")", me=_ME), "SDDL: Domain Users s modify = zdieľané")
check(_rp.sddl_grants_shared_write(_O + "D:(A;;FA;;;AU)", me=_ME) and _rp.sddl_grants_shared_write(_O + "D:(A;;GW;;;WD)", me=_ME)
      and _rp.sddl_grants_shared_write(_O + "D:(A;;GA;;;BU)", me=_ME) and _rp.sddl_grants_shared_write(_O + "D:(A;;FW;;;IU)", me=_ME), "SDDL: Authenticated Users/Everyone/Users/Interactive")
check(_rp.sddl_grants_shared_write(_O + "D:(A;;FA;;;" + _OTHER + ")", me=_OTHER) is False, "SDDL: ACE pre mňa samého je dôveryhodná")
check(not _rp.sddl_grants_shared_write("O:" + _ME + "D:(A;;FA;;;SY)(A;;FA;;;BA)(A;;FA;;;" + _ME + ")", me=_ME), "SDDL: vlastník aj plné práva len ja, SYSTEM a správcovia = dôveryhodné")
check(_rp.sddl_grants_shared_write("O:" + _OTHER + "D:(A;;FA;;;SY)(A;;FA;;;BA)", me=_ME), "SDDL: vlastník je iný používateľ = zdieľané")
check(_rp.sddl_grants_shared_write("D:(A;;FA;;;SY)", me=_ME), "SDDL: bez vlastníka v údaji = zdieľané (nečitateľné)")
check(not _rp.sddl_grants_shared_write(_O + "D:PAI(A;OICIIO;GA;;;CO)(A;OICIIO;GA;;;AU)(A;;FA;;;SY)", me=_ME), "SDDL: ACE len na dedenie (IO), aj CREATOR OWNER, sa na objekt nevzťahuje")
check(not _rp.sddl_grants_shared_write("O:S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464D:PAI(A;;0x1301bf;;;S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464)(A;;0x1200a9;;;BU)(A;;0x1200a9;;;AC)", me=_ME),
      "SDDL: System32 – vlastník TrustedInstaller, Users len čítajú = dôveryhodné")
check(not _rp.sddl_grants_shared_write(_O + "D:PAI(A;;FA;;;SY)(A;;FA;;;BA)(A;;0x1200a9;;;BU)", me=_ME), "SDDL: len čítanie pre Users")
check(not _rp.sddl_grants_shared_write(_O + "D:(A;;0x120089;;;AU)(A;;0x100;;;WD)", me=_ME), "SDDL: čítanie a zápis atribútov (0x100) nie je nebezpečný zápis")
check(_rp.sddl_grants_shared_write(_O + "D:(A;;0x10;;;WD)", me=_ME) and _rp.sddl_grants_shared_write(_O + "D:(A;;0x40000;;;" + _OTHER + ")", me=_ME)
      and _rp.sddl_grants_shared_write(_O + "D:(A;;WO;;;WD)", me=_ME) and _rp.sddl_grants_shared_write(_O + "D:(A;;SD;;;WD)", me=_ME), "SDDL: zápis EA, WRITE_DAC, WRITE_OWNER, delete")
check(_rp.sddl_grants_shared_write(_O + "D:(A;;0x40;;;WD)", me=_ME) and not _rp.sddl_grants_shared_write(_O + "D:(A;;0x40;;;WD)", _rp._FILE_WRITE_BITS, _ME),
      "SDDL: zmazanie potomka sa počíta len pri priečinku")
check(_rp.sddl_grants_shared_write(None) and _rp.sddl_grants_shared_write("O:BAG:SY"), "SDDL: nečitateľné alebo bez DACL = zdieľané")
check(_rp.sddl_grants_shared_write(_O + "D:(D;;FA;;;WD)(A;;FA;;;S-1-5-11)", me=_ME), "SDDL: zamietacie ACE sa ignorujú, povoľovacie platí")
check(_rp.normalize_sid("sy") == "S-1-5-18" and _rp.normalize_sid("BA") == "S-1-5-32-544" and _rp.normalize_sid("S-1-5-18") == "S-1-5-18", "SID: aliasy sa zjednotia")
check(_rp._rights_mask("FA") == 0x1F01FF and _rp._rights_mask("FW") == 0x120116 and _rp._rights_mask("FR") == 0x120089 and _rp._rights_mask("FX") == 0x1200A0
      and _rp._rights_mask("GW") == 0x40000000 and _rp._rights_mask("WD") == 0x40000 and _rp._rights_mask("DT") == 0x40 and _rp._rights_mask("CC") == 0x1
      and _rp._rights_mask("LC") == 0x4 and _rp._rights_mask("SD") == 0x10000, "SDDL: tabuľka písmenových práv")
_good = lambda p: "O:BAD:(A;;FA;;;SY)(A;;FA;;;BA)"   # noqa: E731
_bad_parent = lambda p: "O:BAD:(A;;FA;;;SY)(A;;FA;;;WD)" if p == "/w/loose" else "O:BAD:(A;;FA;;;SY)"   # noqa: E731
check(_rp.windows_shared_writable("/w/loose/t.exe", sddl_of=_good, me=_ME) is False and _rp.windows_shared_writable("/w/loose/t.exe", sddl_of=_bad_parent, me=_ME) is True,
      "ACL: súbor aj každý nadradený priečinok")
_owner_parent = lambda p: "O:" + _OTHER + "D:(A;;FA;;;SY)" if p == "/w" else "O:BAD:(A;;FA;;;SY)"   # noqa: E731
check(_rp.windows_shared_writable("/w/loose/t.exe", sddl_of=_owner_parent, me=_ME) is True, "ACL: vlastník nadradeného priečinka je iný používateľ = zdieľané")
# Vlastná cesta vo Windowse: vyrieši sa RAZ a vykoná sa presne tá overená (na POSIX so skutočnými odkazmi a nahradenými Windows funkciami)
if sys.platform != "win32":
    _wt = Path(tempfile.mkdtemp(prefix="rsc-winresolve-"))
    _saved_win = (_rp.ON_WINDOWS, _rp.tool_path_problem, _rp._drive_type, _rp._on_network, _rp.windows_shared_writable, _rp._in_trusted_roots, _rp.realpath_of[0], _rp._reader[0])
    try:
        (_wt / "A" / "B").mkdir(parents=True)
        (_wt / "A" / "B" / "ffmpeg.exe").write_bytes(b"MZ")
        os.symlink(_wt / "A", _wt / "Link")      # „spojenie“ na priečinok
        _calls = []
        def _counting(path):
            _calls.append(path)
            return os.path.realpath(path)
        _real_tpp = _rp.tool_path_problem
        _rp.ON_WINDOWS = True
        _rp._drive_type = lambda drive: 3
        _rp._on_network = lambda path: False
        _rp.windows_shared_writable = lambda real, sddl_of=None, me=None: False
        _rp._in_trusted_roots = lambda real: False
        _rp.realpath_of[0] = _counting
        _rp.tool_path_problem = lambda tool, path, uid=None, accepted=False, stored=False, resolved=None: _rp._windows_own(tool, path, accepted, stored, resolved if resolved is not None else [])
        _real_exe = os.path.realpath(str(_wt / "A" / "B" / "ffmpeg.exe"))
        _via_link = str(_wt / "Link" / "B" / "ffmpeg.exe")
        _packed, _why = _rp.changed_tool_paths("ffmpeg", _via_link)
        check(_why is None and _tp_json.loads(_packed) == {"ffmpeg": _real_exe}, "výber cez spojenie ukladá cieľ (skutočnú cestu), nie cestu cez spojenie")
        _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": _via_link}))
        _rp._acl_cache.clear()
        _status = _rp.custom_status("ffmpeg")
        check(_status[0] is None and _status[1] == _rp.R_LINK and _rp.custom_tool("ffmpeg") is None, "uložená cesta cez spojenie je neplatná („vyberte ju znova“)")
        _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": _real_exe}))
        _rp._acl_cache.clear()
        _calls.clear()
        _status = _rp.custom_status("ffmpeg")
        check(_status == (_real_exe, None) and len(_calls) == 1, f"uložená skutočná cesta platí, vráti sa presne overený reťazec a realpath sa zavolal raz ({len(_calls)}×)")
        _calls.clear()
        _used, _reason = _rp._check("ffmpeg", _real_exe, None, False, True)
        check(_used == _real_exe and _reason is None and len(_calls) == 1, "overený == vrátený, jedno riešenie cesty na použitie")
        # spojenie vytvorené neskôr na predkovi uloženej cesty (priečinok premenovaný, na jeho mieste spojenie)
        os.rename(_wt / "A" / "B", _wt / "A" / "B2")
        os.symlink(_wt / "A" / "B2", _wt / "A" / "B")
        _rp._acl_cache.clear()
        _status = _rp.custom_status("ffmpeg")
        check(_status[0] is None and _status[1] == _rp.R_LINK, "spojenie vytvorené neskôr na predkovi uloženej cesty = neplatná")
        # spoločník (mkvextract k mkvmerge) sa tiež rieši raz a musí ležať v priečinku bez odkazu
        os.unlink(_wt / "A" / "B")
        os.rename(_wt / "A" / "B2", _wt / "A" / "B")
        (_wt / "A" / "B" / "ffprobe.exe").write_bytes(b"MZ")
        _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": _real_exe}))
        _rp._acl_cache.clear()
        _calls.clear()
        check(_rp.custom_status("ffprobe") == (os.path.realpath(str(_wt / "A" / "B" / "ffprobe.exe")), None) and len(_calls) == 1, "spoločník: jedna vyriešená cesta, vráti sa tá istá")
        check(_rp.R_LINK == "cesta teraz vedie cez odkaz – vyberte ju znova", "text dôvodu o odkaze")
    finally:
        (_rp.ON_WINDOWS, _rp.tool_path_problem, _rp._drive_type, _rp._on_network, _rp.windows_shared_writable, _rp._in_trusted_roots, _rp.realpath_of[0], _reader_saved) = _saved_win
        _rp._reader[0] = _reader_saved
        _rp._acl_cache.clear()
        _tp_shutil.rmtree(_wt, ignore_errors=True)

# Windows: skúšky ACL a pravidiel pre vlastnú cestu (spúšťajú sa len na Windowse)
if sys.platform == "win32":
    import subprocess as _sp
    _w = Path(tempfile.mkdtemp(prefix="rsc-tp-win-"))
    try:
        _exe = _w / "ffmpeg.exe"
        _exe.write_bytes(b"MZ")
        _noext = _w / "ffmpeg"
        _noext.write_bytes(b"MZ")
        _profile_tool = _exe
        check(_rp.tool_path_problem("ffmpeg", str(_noext)) == _rp.R_EXE, "Windows: bez .exe sa odmietne")
        check(_rp.tool_path_problem("ffmpeg", "\\\\server\\share\\ffmpeg.exe") == _rp.R_NETWORK, "Windows: UNC sa odmietne")
        check(_rp.tool_path_problem("ffmpeg", "\\\\?\\UNC\\server\\share\\ffmpeg.exe") == _rp.R_NETWORK, "Windows: \\\\?\\UNC sa odmietne ako sieť")
        check(_rp.tool_path_problem("ffmpeg", "\\\\?\\" + str(_exe)) in (None, _rp.R_SHARED) , "Windows: \\\\?\\C:\\… sa normalizuje")
        check(_rp.tool_path_problem("ffmpeg", "ffmpeg.exe") == _rp.R_RELATIVE, "Windows: relatívna cesta")
        _sddl = _rp._windows_sddl(str(_exe))
        check(isinstance(_sddl, str) and "D:" in _sddl and "O:" in _sddl, f"skutočné ACL a vlastník sa prečítajú: {_sddl}")
        _my = _rp._current_sid()
        print("  moje SID:", _my)
        check(bool(_my) and _my.startswith("S-1-5-"), "Windows: SID prihláseného používateľa sa zistí cez token")
        print("  ACL scratch:", _sddl)
        # Scratch leží v profile (tam sa ACL nečíta), preto sa tu profil „vypne“, aby sa skúšalo pravidlo pre cesty mimo neho (napr. D:\\tools)
        _real_trusted = _rp._in_trusted_roots
        _rp._in_trusted_roots = lambda real: False
        try:
            _rp._acl_cache.clear()
            check(_rp.windows_shared_writable(str(_exe)) is False, "Windows: priečinok v profile bez cudzieho zápisu nie je zdieľaný (ACL: súbor aj nadradené priečinky)")
            check(_rp.tool_path_problem("ffmpeg", str(_exe)) is None, "Windows: mimo Program Files, ale bez cudzieho zápisu sa prijme bez otázky")
            _sp.run(["icacls", str(_w), "/grant", "*S-1-5-11:(OI)(CI)(M)"], capture_output=True)
            _rp._acl_cache.clear()
            print("  ACL po grant:", _rp._windows_sddl(str(_w)))
            check(_rp.windows_shared_writable(str(_exe)) is True and _rp.tool_path_problem("ffmpeg", str(_exe)) == _rp.R_SHARED, "Windows: priečinok s Authenticated Users (M) je zdieľaný, pýta sa")
            check(_rp.tool_path_problem("ffmpeg", str(_exe), accepted=True) is None, "Windows: potvrdená cesta sa prijme")
            _packed, _why = _rp.changed_tool_paths("ffmpeg", str(_exe))
            _ok_packed, _ok_why = _rp.changed_tool_paths("ffmpeg", str(_exe), accept_shared=True)
            check(_why == _rp.R_SHARED and _ok_why is None and _tp_json.loads(_ok_packed)["ffmpeg"] == {"path": os.path.realpath(str(_exe)), "shared": True}, "Windows: najprv otázka, potom uložené potvrdenie {path, shared}")
            _rp.set_settings_reader(lambda key: _ok_packed)
            check(_rp.custom_tool("ffmpeg") == os.path.realpath(str(_exe)) and _rp.custom_shared("ffmpeg"), "Windows: potvrdená vlastná cesta sa používa a je označená ako zdieľaná")
            _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": str(_exe)}))
            _rp._acl_cache.clear()
            check(_rp.custom_tool("ffmpeg") is None and _rp.custom_status("ffmpeg")[1] == _rp.R_SHARED, "Windows: nepotvrdená zdieľaná cesta (obyčajný reťazec) sa nepoužije")
            _rp.set_settings_reader(lambda key: None)
            # Druhý lokálny účet (štandardný používateľ rsctest): priečinok, do ktorého môže zapisovať, je zdieľaný
            _sp.run(["icacls", str(_w), "/remove", "*S-1-5-11"], capture_output=True)
            _rp._acl_cache.clear()
            check(_rp.windows_shared_writable(str(_exe)) is False, "Windows: po odobratí Authenticated Users je priečinok znova nezdieľaný")
            _granted = _sp.run(["icacls", str(_w), "/grant", "rsctest:(OI)(CI)(M)"], capture_output=True, text=True)
            print("  icacls rsctest:", _granted.stdout.strip().splitlines()[-1:] or _granted.stderr.strip())
            if _granted.returncode == 0:
                print("  ACL po grant rsctest:", _rp._windows_sddl(str(_w)))
                check(_rp.windows_shared_writable(str(_exe)) is True and _rp.tool_path_problem("ffmpeg", str(_exe)) == _rp.R_SHARED, "Windows: priečinok zapisovateľný pre druhý lokálny účet (rsctest) je zdieľaný")
                _sp.run(["icacls", str(_w), "/remove", "rsctest"], capture_output=True)
            # Spojenie (junction, mklink /J): pri výbere sa uloží cieľ; neskôr vytvorené spojenie na predkovi uloženej cesty = neplatná
            _target = _w / "real"
            _target.mkdir()
            (_target / "ffmpeg.exe").write_bytes(b"MZ")
            _junction = _w / "bin"
            _made = _sp.run(["cmd", "/c", "mklink", "/J", str(_junction), str(_target)], capture_output=True, text=True)
            _via = str(_junction / "ffmpeg.exe")
            _real_target = os.path.realpath(str(_target / "ffmpeg.exe"))
            _rp._acl_cache.clear()
            _packed, _why = _rp.changed_tool_paths("ffmpeg", _via, accept_shared=True)
            check(_made.returncode == 0 and _why is None and _tp_json.loads(_packed)["ffmpeg"] in (_real_target, {"path": _real_target, "shared": True}), f"Windows: výber cez spojenie ukladá cieľ: {_packed}")
            _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": _via}))
            _rp._acl_cache.clear()
            check(_rp.custom_status("ffmpeg") == (None, _rp.R_LINK), "Windows: uložená cesta cez spojenie je neplatná")
            _stored_dir = _w / "stored"
            _stored_dir.mkdir()
            (_stored_dir / "ffmpeg.exe").write_bytes(b"MZ")
            _stored_path = os.path.realpath(str(_stored_dir / "ffmpeg.exe"))
            _rp.set_settings_reader(lambda key: _tp_json.dumps({"ffmpeg": {"path": _stored_path, "shared": True}}))
            _rp._acl_cache.clear()
            check(_rp.custom_status("ffmpeg") == (_stored_path, None), "Windows: uložená skutočná cesta platí a vráti sa tá istá")
            os.rename(str(_stored_dir), str(_w / "stored-old"))
            _sp.run(["cmd", "/c", "mklink", "/J", str(_stored_dir), str(_w / "stored-old")], capture_output=True)
            _rp._acl_cache.clear()
            check(_rp.custom_status("ffmpeg") == (None, _rp.R_LINK), "Windows: priečinok premenovaný a na jeho mieste spojenie = neplatná")
            _sp.run(["cmd", "/c", "rmdir", str(_stored_dir)], capture_output=True)
            _sp.run(["cmd", "/c", "rmdir", str(_junction)], capture_output=True)
            _rp.set_settings_reader(lambda key: None)
        finally:
            _rp._in_trusted_roots = _real_trusted
        _public = r"C:\Users\Public\x.exe"
        print("  Public SDDL:", _rp._windows_sddl(r"C:\Users\Public"), "→ zdieľané:", _rp.windows_shared_writable(_public))
        check(_rp.windows_shared_writable(_public) is True, "Windows: C:\\Users\\Public je zapisovateľný pre Users/Everyone = zdieľaný")
        check(_rp.windows_shared_writable(os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32", "cmd.exe")) is False, "Windows: systémový program (System32) nie je zdieľaný")
        check(_rp._drive_type("C:") == 3 and _rp._on_network("\\\\srv\\s\\a.exe") and not _rp._on_network(str(_exe)), "Windows: typ disku C: je pevný, UNC je sieť")
    finally:
        _tp_shutil.rmtree(_w, ignore_errors=True)

print("všetko prešlo" if failed == 0 else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
