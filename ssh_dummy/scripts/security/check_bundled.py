#!/usr/bin/env python3
"""Týždenná kontrola programov z MSYS2 pribalených vo Windows inštalátore (rsync, ssh, bsdtar a ich knižnice).

Spúšťa ju .github/workflows/security-check.yml (aj ručne):
    python3 scripts/security/check_bundled.py [--days 8] [--packages súbor.txt]

1. Zoznam balíkov a verzií vezme z posledného vydania (súbor rsync-commander-windows-packages.txt,
   ktorý vzniká pri zostavení inštalátora; lokálne ho dá --packages).
2. Porovná ich s aktuálnymi verziami v MSYS2 (databáza repozitára msys/x86_64).
3. V databáze zraniteľností NVD hľadá CVE zverejnené za posledných `--days` dní pre každý balík.
Výsledok zapíše do súhrnu behu ($GITHUB_STEP_SUMMARY) a do report.md. Kód 2 = našli sa nové CVE
(workflow potom založí issue), 0 = nič nové.
"""
import argparse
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


def bundled(path: str | None) -> tuple[dict[str, str], str]:
    """Balík → verzia z posledného vydania; druhá hodnota je označenie vydania."""
    if path:
        text, tag = open(path, encoding="utf-8", errors="replace").read(), path
    else:
        release = json.loads(subprocess.run(["gh", "api", f"repos/{REPO}/releases/latest"], capture_output=True,
                                            text=True, check=True).stdout)
        tag = release["tag_name"]
        asset = next((a for a in release.get("assets", []) if a["name"] == ASSET), None)
        if asset is None:
            return {}, tag
        text = fetch(asset["browser_download_url"]).decode("utf-8", "replace")
    packages = {}
    for line in text.splitlines():
        match = re.match(r"^([a-z0-9][\w.+-]*) (\S+)(?: –|$)", line.strip())
        if match and not line.startswith(" "):
            packages[match.group(1)] = match.group(2)
    return packages, tag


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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--days", type=int, default=8)
    parser.add_argument("--packages")
    args = parser.parse_args()

    packages, tag = bundled(args.packages)
    lines = [f"# Pribalené programy z MSYS2 vo Windows inštalátore ({tag})", ""]
    if not packages:
        lines.append(f"Posledné vydanie nemá súbor `{ASSET}` – zoznam pribalených balíkov pribudne s ďalším vydaním.")
        write(lines)
        return 0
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
