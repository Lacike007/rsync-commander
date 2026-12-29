#!/usr/bin/env python3
"""Týždenná kontrola pribalených súčastí: programov z MSYS2 vo Windows inštalátore (rsync, ssh, bsdtar a ich knižnice),
rsyncu pribaleného v macOS appke (verzia pripnutá v scripts/mac-rsync.sh),
pripnutých Python balíkov (packaging/*/requirements.txt, podľa OSV.dev) a pripnutej zostavy whisper.cpp (GitHub advisories).

Spúšťa ju .github/workflows/security-check.yml (aj ručne):
    python3 scripts/security/check_bundled.py [--days 8] [--packages súbor.txt] [--no-extra] | --selftest

1. Zoznam balíkov a verzií vezme z posledného vydania (súbor rsync-commander-windows-packages.txt,
   ktorý vzniká pri zostavení inštalátora; lokálne ho dá --packages).
2. Porovná ich s aktuálnymi verziami v MSYS2 (databáza repozitára msys/x86_64).
3. V databáze zraniteľností NVD hľadá CVE zverejnené za posledných `--days` dní pre každý balík.
4. Pripnuté Python balíky (názov==verzia) pošle do OSV.dev (PyPI) a pripnutú zostavu whisper.cpp porovná s
   publikovanými bezpečnostnými upozorneniami projektu na GitHube; ukáže aj, či existuje novšie vydanie.
Výsledok zapíše do súhrnu behu ($GITHUB_STEP_SUMMARY) a do report.md. Kód 2 = našli sa nové CVE
(workflow potom založí issue), 0 = nič nové.
"""
import argparse
import glob
import io
import json
import os
import re
import subprocess
import sys
import tarfile
import time
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone

REPO = os.environ.get("GITHUB_REPOSITORY", "Lacike007/rsync-commander")
ASSET = "rsync-commander-windows-packages.txt"
# Zoznam z ARM64 zostavenia (tie isté x64 balíky MSYS2, ktoré na ARM64 bežia emulované; verzie sa môžu líšiť, ak sa
# zostavovali v iný deň). Je voliteľný: staršie vydania ho nemajú.
ASSET_ARM64 = "rsync-commander-windows-arm64-packages.txt"
MSYS_DB = "https://repo.msys2.org/msys/x86_64/msys.db"
NVD = "https://services.nvd.nist.gov/rest/json/cves/2.0"
AGENT = {"User-Agent": "rsync-commander-security-check"}

# Balík MSYS2 → produkt v NVD (CPE výrobca:produkt). Bez záznamu sa hľadá podľa kľúčového slova.
CPE = {
    "rsync": "samba:rsync", "openssh": "openbsd:openssh", "libarchive": "libarchive:libarchive", "bsdtar": "libarchive:libarchive",
    "libopenssl": "openssl:openssl", "openssl": "openssl:openssl", "zlib": "zlib:zlib", "libzstd": "facebook:zstandard",
    "liblz4": "lz4_project:lz4", "liblzma": "tukaani:xz", "libbz2": "bzip:bzip2", "heimdal-libs": "heimdal_project:heimdal",
    "libsqlite": "sqlite:sqlite", "libidn2": "gnu:libidn2", "libunistring": "gnu:libunistring", "libiconv": "gnu:libiconv",
    "libintl": "gnu:gettext", "gcc-libs": "gnu:gcc", "bash": "gnu:bash", "coreutils": "gnu:coreutils",
}
KEYWORD = {"msys2-runtime": "cygwin", "libxxhash": "xxhash", "popt": "popt", "libxcrypt": "libxcrypt"}


def fetch(url: str, timeout: int = 60) -> bytes:
    with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=timeout) as response:
        return response.read()


def parse_packages(text: str) -> dict[str, str]:
    packages = {}
    for line in text.splitlines():
        match = re.match(r"^([a-z0-9][\w.+-]*) (\S+)(?: –|$)", line.strip())
        if match and not line.startswith(" "):
            packages[match.group(1)] = match.group(2)
    return packages


def merge_packages(main: dict[str, str], other: dict[str, str]) -> dict[str, str]:
    """Zjednotenie dvoch zoznamov: balík, ktorý je len v jednom, sa pridá; pri rôznych verziách platí staršia
    (kontrola má byť prísnejšia, nie voľnejšia)."""
    merged = dict(main)
    for name, version in other.items():
        if name not in merged or version_key(version) < version_key(merged[name]):
            merged[name] = version
    return merged


def bundled(path: str | None) -> tuple[dict[str, str], str]:
    """Balík → verzia z posledného vydania (x64 aj ARM64 zoznam); druhá hodnota je označenie vydania."""
    if path:
        text, tag = open(path, encoding="utf-8", errors="replace").read(), path
        arm_text = ""
    else:
        release = json.loads(subprocess.run(["gh", "api", f"repos/{REPO}/releases/latest"], capture_output=True,
                                            text=True, check=True).stdout)
        tag = release["tag_name"]
        asset = next((a for a in release.get("assets", []) if a["name"] == ASSET), None)
        if asset is None:
            return {}, tag
        text = fetch(asset["browser_download_url"]).decode("utf-8", "replace")
        arm_asset = next((a for a in release.get("assets", []) if a["name"] == ASSET_ARM64), None)
        arm_text = fetch(arm_asset["browser_download_url"]).decode("utf-8", "replace") if arm_asset else ""
    return merge_packages(parse_packages(text), parse_packages(arm_text)), tag


def msys_versions() -> dict[str, str]:
    raw = subprocess.run(["zstd", "-dc"], input=fetch(MSYS_DB, 120), capture_output=True, check=True).stdout
    versions = {}
    with tarfile.open(fileobj=io.BytesIO(raw)) as archive:
        for member in archive:
            if member.name.endswith("/desc"):
                desc = archive.extractfile(member).read().decode("utf-8", "replace").split("\n")
                fields = {desc[i]: desc[i + 1] for i in range(len(desc) - 1) if desc[i].startswith("%")}
                versions[fields.get("%NAME%", "")] = fields.get("%VERSION%", "")
    return versions


def version_key(version: str) -> list[tuple]:
    """Porovnateľná verzia: „1~10.6p2-3“ → upstream 10.6p2 (bez epochy a vydania balíka MSYS2)."""
    upstream = version.split("~", 1)[-1].split(":", 1)[-1].rsplit("-", 1)[0]
    return [(1, int(p)) if p.isdigit() else (0, p) for p in re.findall(r"\d+|[a-z]+", upstream.lower())]


def affects(cve: dict, product: str, version: str) -> bool | None:
    """Týka sa CVE tejto verzie podľa rozsahov v NVD? None = NVD rozsah neuvádza (treba pozrieť ručne)."""
    have = version_key(version)
    ranges = [m for conf in cve.get("configurations", []) for node in conf.get("nodes", [])
              for m in node.get("cpeMatch", []) if m.get("vulnerable") and f":{product}:" in m.get("criteria", "")]
    if not ranges:
        return None
    for m in ranges:
        exact = m["criteria"].split(":")[5]
        if exact not in ("*", "-") and not any(k.startswith("version") for k in m):
            if version_key(exact) == have:
                return True
            continue
        if "versionStartIncluding" in m and have < version_key(m["versionStartIncluding"]): continue
        if "versionStartExcluding" in m and have <= version_key(m["versionStartExcluding"]): continue
        if "versionEndExcluding" in m and have >= version_key(m["versionEndExcluding"]): continue
        if "versionEndIncluding" in m and have > version_key(m["versionEndIncluding"]): continue
        if any(k.startswith("version") for k in m):
            return True
    return False


def cves(package: str, start: datetime, end: datetime) -> list[dict]:
    params = {"pubStartDate": start.strftime("%Y-%m-%dT%H:%M:%S.000"), "pubEndDate": end.strftime("%Y-%m-%dT%H:%M:%S.000")}
    if package in CPE:
        params["virtualMatchString"] = f"cpe:2.3:a:{CPE[package]}"
    else:
        params["keywordSearch"] = KEYWORD.get(package, package.removeprefix("lib"))
    for attempt in range(3):
        try:
            data = json.loads(fetch(NVD + "?" + urllib.parse.urlencode(params)))
            break
        except Exception:  # noqa: BLE001 – NVD občas odmietne (limit 5 dotazov / 30 s)
            time.sleep(30)
    else:
        return [{"id": "?", "summary": "NVD neodpovedalo", "score": ""}]
    found = []
    for item in data.get("vulnerabilities", []):
        cve = item["cve"]
        text = next((d["value"] for d in cve.get("descriptions", []) if d.get("lang") == "en"), "")
        metrics = cve.get("metrics", {})
        score = next((m[0]["cvssData"].get("baseScore") for k in ("cvssMetricV40", "cvssMetricV31", "cvssMetricV30")
                      if (m := metrics.get(k))), "")
        found.append({"id": cve["id"], "summary": text[:220].replace("|", "/").replace("\n", " ").replace("@", "@\u200b"), "score": score, "cve": cve})
    return found


OSV = "https://api.osv.dev/v1/query"
WHISPER_REPO = "ggml-org/whisper.cpp"
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def post_json(url: str, payload: dict, timeout: int = 60) -> dict:
    request = urllib.request.Request(url, data=json.dumps(payload).encode(), headers={**AGENT, "Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.loads(response.read())


def pinned_wheels(root: str = ROOT) -> dict[str, str]:
    """Názov → verzia z riadkov „name==1.2.3“ v packaging/*/requirements.txt (bez duplicít; hashe a komentáre sa preskočia)."""
    pins: dict[str, str] = {}
    for path in sorted(glob.glob(os.path.join(root, "packaging", "*", "requirements.txt"))):
        for line in open(path, encoding="utf-8", errors="replace"):
            match = re.match(r"^([A-Za-z0-9][A-Za-z0-9._-]*)==([0-9][^\s;\\]*)", line)
            if match:
                pins[re.sub(r"[-_.]+", "-", match.group(1)).lower()] = match.group(2)
    return pins


def whisper_pin(root: str = ROOT) -> str | None:
    """Pripnutá zostava whisper.cpp (napr. b5907) zo zdroja okna."""
    try:
        text = open(os.path.join(root, "linux", "rsync_commander.py"), encoding="utf-8", errors="replace").read()
    except OSError:
        return None
    match = re.search(r"ggml-org/whisper\.cpp/releases/download/(b\d+)/", text)
    return match.group(1) if match else None


def clean(text: str) -> str:
    """Text z OSV / advisory je cudzí: do tela GitHub issue ide len ako obyčajný text. Odstráni sa HTML, odkazy a obrázky Markdownu,
    spätné apostrofy a zvýraznenie; #123 a @meno sa zneškodnia (inak by sa v issue odkazovalo na cudzie issue a označovali ľudia),
    adresy URL sa nezmenia na odkazy a znak | by rozbil tabuľku."""
    text = re.sub(r"[\x00-\x1f\x7f]+", " ", str(text))[:600]
    text = re.sub(r"<[^>]*>?", " ", text)                       # HTML (aj neuzavretá značka)
    text = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", text)       # [text](url) a ![alt](url) → text
    text = re.sub(r"[`*_~\\\[\]<>]", "", text)                  # zvyšný Markdown
    text = text.replace("|", "/").replace("://", ":\u200b//").replace("@", "@\u200b")
    text = re.sub(r"#(?=\w)", "#\u200b", text)
    text = re.sub(r"\bwww\.", "www\u200b.", text)
    return re.sub(r"\s+", " ", text).strip()[:220]


def osv_vulns(name: str, version: str, post=post_json) -> list[dict]:
    """Zraniteľnosti z OSV.dev, ktoré sa týkajú presne tejto verzie balíka z PyPI. Chyba siete = výnimka."""
    data = post(OSV, {"package": {"name": name, "ecosystem": "PyPI"}, "version": version})
    found = []
    for vuln in data.get("vulns", []):
        fixed = sorted({e["fixed"] for a in vuln.get("affected", []) for r in a.get("ranges", []) for e in r.get("events", []) if "fixed" in e})
        found.append({"id": re.sub(r"[^\w.-]", "", str(vuln.get("id", "?"))), "summary": clean(vuln.get("summary") or vuln.get("details") or ""), "fixed": fixed})
    return found


def build_number(tag: str) -> int | None:
    match = re.fullmatch(r"b(\d+)", tag.strip())
    return int(match.group(1)) if match else None


def whisper_affected(range_text: str, pin: str) -> bool | None:
    """Týka sa rozsah z GitHub advisory („< b6000“, „>= b100, < b200“) pripnutej zostavy? None = rozsahu nerozumieme."""
    have = build_number(pin)
    if have is None or not range_text:
        return None
    result = True
    for part in range_text.split(","):
        match = re.fullmatch(r"\s*(<=|>=|<|>|=)\s*(b\d+)\s*", part)
        if not match:
            return None
        bound = build_number(match.group(2))
        ok = {"<": have < bound, "<=": have <= bound, ">": have > bound, ">=": have >= bound, "=": have == bound}[match.group(1)]
        result = result and ok
    return result


def whisper_findings(pin: str, get=fetch) -> tuple[list[dict], list[dict], str | None]:
    """(týka sa pripnutej zostavy, na kontrolu, najnovšie vydanie). Chyba siete = výnimka."""
    advisories = json.loads(get(f"https://api.github.com/repos/{WHISPER_REPO}/security-advisories?per_page=100"))
    hits, review = [], []
    for adv in advisories if isinstance(advisories, list) else []:
        entry = {"id": re.sub(r"[^\w.-]", "", str(adv.get("cve_id") or adv.get("ghsa_id") or "?")), "summary": clean(adv.get("summary") or "")}
        verdicts = [whisper_affected(v.get("vulnerable_version_range") or "", pin) for v in adv.get("vulnerabilities", [])]
        if True in verdicts:
            hits.append(entry)
        elif not verdicts or None in verdicts:
            review.append(entry)
    latest = None
    try:
        latest = json.loads(get(f"https://api.github.com/repos/{WHISPER_REPO}/releases/latest")).get("tag_name")
    except Exception:  # noqa: BLE001 – novšie vydanie je len doplnok
        pass
    return hits, review, latest


RSYNC_SRC = "https://download.samba.org/pub/rsync/src/"


def mac_rsync_pin(root: str = ROOT) -> str | None:
    """Verzia rsyncu pribaleného v macOS appke."""
    try:
        text = open(os.path.join(root, "scripts", "mac-rsync.sh"), encoding="utf-8", errors="replace").read()
    except OSError:
        return None
    match = re.search(r"(?m)^VERSION=(\d+(?:\.\d+)+)$", text)
    return match.group(1) if match else None


def mac_rsync_section(lines: list[str], days: int = 8, root: str = ROOT, get=fetch, find=None) -> tuple[list, bool]:
    """CVE rsyncu v macOS appke a novšie vydanie (to issue nezakladá). Vráti (zhody pre issue, zlyhala kontrola)."""
    pin = mac_rsync_pin(root)
    lines += ["", "# rsync pribalený v macOS appke (scripts/mac-rsync.sh)", ""]
    if pin is None:
        lines.append("Pripnutá verzia sa v zdroji nenašla.")
        return [], True
    failed, latest = False, None
    try:
        names = re.findall(r'href="rsync-(\d+(?:\.\d+)+)\.tar\.gz"', get(RSYNC_SRC).decode("utf-8", "replace"))
        latest = max(names, key=version_key)
    except Exception:  # noqa: BLE001
        failed = True
    end = datetime.now(timezone.utc)
    hits, review = [], []
    for c in (find or cves)("rsync", end - timedelta(days=days), end):
        if c["id"] == "?":
            failed = True
            continue
        verdict = affects(c["cve"], "rsync", pin)
        if verdict:
            hits.append(("rsync (macOS)", c))
        elif verdict is None:
            review.append(c["id"])
    lines.append(f"Pripnuté: {pin}; najnovšie vydanie: {latest or '?'}"
                 + (" (je novšie – zvýšte VERSION a SHA256 a vydajte appku)" if latest and latest != pin else ""))
    if hits:
        lines.append("CVE, ktoré sa týkajú pripnutej verzie: " + ", ".join(c["id"] for _, c in hits))
    if review:
        lines.append("Na ručnú kontrolu (NVD neuvádza rozsah): " + ", ".join(review))
    return hits, failed


def extra_section(lines: list[str], root: str = ROOT, post=post_json, get=fetch) -> tuple[list, bool]:
    """Pripnuté Python balíky a whisper.cpp; pripíše sekcie do `lines`. Vráti (zhody pre issue, zlyhala kontrola)."""
    hits, failed = [], False
    wheels = pinned_wheels(root)
    lines += ["", "# Pripnuté Python balíky (packaging/*/requirements.txt, OSV.dev)", ""]
    if not wheels:
        lines.append("Žiadne pripnuté balíky sa nenašli.")
    else:
        lines += ["| Balík | Pripnutá verzia | Zraniteľnosti (OSV) |", "|---|---|---|"]
    for name, version in sorted(wheels.items()):
        try:
            found = osv_vulns(name, version, post)
        except Exception as error:  # noqa: BLE001
            failed = True
            lines.append(f"| {name} | {version} | OSV neodpovedalo ({type(error).__name__}) |")
            continue
        lines.append(f"| {name} | {version} | {', '.join(v['id'] for v in found) or '–'} |")
        hits += [(name, {"id": v["id"], "score": "", "summary": v["summary"] + (f" (opravené vo {', '.join(v['fixed'])})" if v["fixed"] else "")}) for v in found]
    pin = whisper_pin(root)
    lines += ["", "# whisper.cpp (pripnutá zostava vo Windows okne)", ""]
    if pin is None:
        lines.append("Pripnutá zostava sa v zdroji nenašla.")
        return hits, failed
    try:
        w_hits, w_review, latest = whisper_findings(pin, get)
    except Exception as error:  # noqa: BLE001
        lines.append(f"Pripnuté {pin}: GitHub neodpovedalo ({type(error).__name__}).")
        return hits, True
    lines.append(f"Pripnuté: {pin}; najnovšie vydanie: {latest or '?'}" + (" (je novšie – zvážte posun pinu)" if latest and latest != pin else ""))
    hits += [("whisper.cpp", {"id": a["id"], "score": "", "summary": a["summary"]}) for a in w_hits]
    if w_review:
        lines += ["", "Upozornenia na ručnú kontrolu (rozsah verzií sa nedal vyhodnotiť): " + ", ".join(a["id"] for a in w_review)]
    return hits, failed


def selftest() -> int:
    import tempfile
    failures = []

    def check(name, ok):
        if not ok:
            failures.append(name)
    with tempfile.TemporaryDirectory() as root:
        os.makedirs(os.path.join(root, "packaging", "a"))
        os.makedirs(os.path.join(root, "linux"))
        open(os.path.join(root, "packaging", "a", "requirements.txt"), "w").write(
            "# comment\nPySide6-Essentials==6.12.1 \\\n    --hash=sha256:abc\npywin32_ctypes==0.2.3 \\\n    --hash=sha256:def\n")
        open(os.path.join(root, "linux", "rsync_commander.py"), "w").write('X = "https://github.com/ggml-org/whisper.cpp/releases/download/b5907/"\n')
        check("pins", pinned_wheels(root) == {"pyside6-essentials": "6.12.1", "pywin32-ctypes": "0.2.3"})
        check("whisper pin", whisper_pin(root) == "b5907")
        check("whisper pin missing", whisper_pin(os.path.join(root, "nope")) is None)

        def fake_post(url, payload):
            assert url == OSV and payload["package"]["ecosystem"] == "PyPI"
            if payload["package"]["name"] == "pyside6-essentials":
                return {"vulns": [{"id": "GHSA-xxxx", "summary": "bad | thing @user",
                                   "affected": [{"ranges": [{"events": [{"introduced": "0"}, {"fixed": "6.13.0"}]}]}]}]}
            return {}

        def fake_get(url, timeout=60):
            if url.endswith("releases/latest"):
                return b'{"tag_name": "b6100"}'
            return json.dumps([
                {"cve_id": "CVE-2099-2", "summary": "hit", "vulnerabilities": [{"vulnerable_version_range": "< b6000"}]},
                {"cve_id": "CVE-2099-3", "summary": "fixed", "vulnerabilities": [{"vulnerable_version_range": "< b5000"}]},
                {"ghsa_id": "GHSA-odd", "summary": "odd", "vulnerabilities": [{"vulnerable_version_range": "< 1.7.5"}]},
            ]).encode()
        lines: list[str] = []
        hits, failed = extra_section(lines, root, fake_post, fake_get)
        text = "\n".join(lines)
        check("hits", sorted(h[1]["id"] for h in hits) == ["CVE-2099-2", "GHSA-xxxx"])
        check("not failed", not failed)
        check("fixed version shown", any("opravené vo 6.13.0" in h[1]["summary"] for h in hits))
        check("escaping", any("@\u200buser" in h[1]["summary"] and "|" not in h[1]["summary"] for h in hits))
        check("newer release shown", "b6100" in text and "novšie" in text)
        check("odd range to review", "GHSA-odd" in text)

        def boom(*a, **k):
            raise OSError("offline")
        lines = []
        hits, failed = extra_section(lines, root, boom, boom)
        check("network failure flagged", failed and not hits)

        os.makedirs(os.path.join(root, "scripts"))
        open(os.path.join(root, "scripts", "mac-rsync.sh"), "w").write("#!/bin/zsh\nVERSION=3.5.3\n")
        cve = {"configurations": [{"nodes": [{"cpeMatch": [{"vulnerable": True, "criteria": "cpe:2.3:a:samba:rsync:*:*:*:*:*:*:*:*",
                                                             "versionEndExcluding": "3.5.4"}]}]}]}
        lines = []
        hits, failed = mac_rsync_section(lines, 8, root, lambda url: b'<a href="rsync-3.5.4.tar.gz">', lambda *a: [{"id": "CVE-2099-9", "summary": "x", "score": "", "cve": cve}])
        check("mac rsync pin and CVE", [c["id"] for _, c in hits] == ["CVE-2099-9"] and not failed and "3.5.4" in "\n".join(lines))
        check("mac rsync pin in this tree", mac_rsync_pin() is not None)
    hostile = clean("Fix [click](https://evil.example/x) ![i](http://t.example/p.png) see #123 and @octocat `rm -rf` <img src=x onerror=1> <script>x | **b** www.evil.example")
    check("clean: no links, images, html, backticks",
          not re.search(r"\]\(|!\[|<|>|`|\*\*|\||https?://", hostile) and "click" in hostile)
    check("clean: #123 and @mention neutralised", "#\u200b123" in hostile and "@\u200boctocat" in hostile and "#123" not in hostile and "@octocat" not in hostile)
    check("clean: bare URL is not autolinked", "://" not in hostile and "www." not in hostile)
    check("clean: length capped", len(clean("a" * 1000)) <= 220 and "\n" not in clean("a\nb"))
    x64 = parse_packages("Programs and libraries\nrsync 3.4.1-1 – GPL-3.0\n    https://repo.msys2.org/x\nopenssl 3.5.1-1 – Apache-2.0\n")
    arm = parse_packages("rsync 3.4.1-1 – GPL-3.0\nopenssl 3.5.0-1 – Apache-2.0\nzlib 1.3.1-1 – Zlib\n")
    merged = merge_packages(x64, arm)
    check("packages parsed", x64 == {"rsync": "3.4.1-1", "openssl": "3.5.1-1"})
    check("arm64 list merged (older version wins, extra package added)",
          merged == {"rsync": "3.4.1-1", "openssl": "3.5.0-1", "zlib": "1.3.1-1"} and merge_packages(x64, {}) == x64)
    check("range ok", whisper_affected(">= b100, < b200", "b150") is True and whisper_affected(">= b100, < b200", "b250") is False)
    check("range unknown", whisper_affected("< 1.7.5", "b5907") is None and whisper_affected("", "b1") is None)
    for name in failures:
        print("FAIL", name)
    print("check_bundled selftest:", "FAILED" if failures else "OK")
    return 1 if failures else 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--days", type=int, default=8)
    parser.add_argument("--packages")
    parser.add_argument("--no-extra", action="store_true", help="preskočiť Python balíky a whisper.cpp")
    parser.add_argument("--selftest", action="store_true", help="vnútorné testy bez siete")
    args = parser.parse_args()
    if args.selftest:
        return selftest()

    packages, tag = bundled(args.packages)
    lines = [f"# Pribalené programy z MSYS2 vo Windows inštalátore ({tag})", ""]
    if not packages:
        lines.append(f"Posledné vydanie nemá súbor `{ASSET}` – zoznam pribalených balíkov pribudne s ďalším vydaním.")
        if args.no_extra:
            write(lines)
            return 0
        extra_hits, extra_failed = extra_section(lines)
        mac_hits, mac_failed = mac_rsync_section(lines, args.days)
        extra_hits, extra_failed = extra_hits + mac_hits, extra_failed or mac_failed
        if extra_hits:
            lines += ["", "## Zraniteľnosti pripnutých súčastí", ""] + [f"- **{c['id']}** ({n}): {c['summary']}" for n, c in extra_hits]
        write(lines)
        return 2 if extra_hits else 3 if extra_failed else 0
    current = msys_versions()
    end = datetime.now(timezone.utc)
    start = end - timedelta(days=args.days)
    lines += [f"CVE zverejnené od {start:%Y-%m-%d} do {end:%Y-%m-%d} (NVD). Issue vzniká len pri CVE, ktoré sa podľa",
              "rozsahu verzií v NVD týkajú verzie vo vydaní; ostatné sú tu pre prehľad.", "",
              "| Balík | Vo vydaní | V MSYS2 teraz | Týka sa vydania | Na kontrolu | Už opravené |", "|---|---|---|---|---|---|"]
    hits, review, failed = [], [], False
    for name, version in sorted(packages.items()):
        found = cves(name, start, end)
        time.sleep(7)
        newer = current.get(name, "?")
        hit, check, fixed = [], [], []
        for c in found:
            if c["id"] == "?":
                failed = True
                check.append(c)
                continue
            verdict = affects(c["cve"], CPE[name].split(":")[1], version) if name in CPE else None
            (hit if verdict else check if verdict is None else fixed).append(c)
        ids = lambda cs: ", ".join(c["id"] for c in cs) or "–"  # noqa: E731
        lines.append(f"| {name} | {version} | {newer if newer != version else 'rovnaká'} | {ids(hit)} | {ids(check)} | {len(fixed) or '–'} |")
        hits += [(name, c) for c in hit]
        review += [(name, c) for c in check]

    def entry(name, c):
        return f"- **{c['id']}** ({name}{', CVSS ' + str(c['score']) if c['score'] else ''}): {c['summary']}"
    if hits:
        lines += ["", "## CVE, ktoré sa týkajú verzie vo vydaní", ""] + [entry(*h) for h in hits] + ["",
                  "Ak MSYS2 už má opravenú verziu (stĺpec „V MSYS2 teraz“), stačí vydať novú verziu Rsync Commandera: "
                  "zostavenie vezme najnovšie balíky z MSYS2 a používatelia Windowsu ju dostanú cez aktualizáciu jedným "
                  "klikom. Časť CVE sa týka len servera (sshd, rsync daemon), ktorý appka nepoužíva."]
    if review:
        lines += ["", "## Na kontrolu (NVD neuvádza rozsah verzií alebo ide o zhodu podľa slova)", ""] + [entry(*r) for r in review]
    if not args.no_extra:
        extra_hits, extra_failed = extra_section(lines)
        if extra_hits:
            lines += ["", "## Zraniteľnosti pripnutých súčastí (Python balíky, whisper.cpp)", ""] + [f"- **{c['id']}** ({n}): {c['summary']}" for n, c in extra_hits]
        mac_hits, mac_failed = mac_rsync_section(lines, args.days)
        hits += extra_hits + mac_hits
        failed = failed or extra_failed or mac_failed
    write(lines)
    return 2 if hits else 3 if failed else 0


def write(lines: list[str]) -> None:
    text = "\n".join(lines) + "\n"
    open("report.md", "w", encoding="utf-8").write(text)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        open(summary, "a", encoding="utf-8").write(text)
    print(text)


if __name__ == "__main__":
    sys.exit(main())
