#!/bin/sh
# Zostaví apt repozitár Rsync Commandera z balíka v dist/ a voliteľne ho zverejní na GitHub Pages.
#
#   ./scripts/linux/package.sh                 najprv balík .deb
#   ./scripts/linux/apt-repo.sh                repozitár do build/apt-site (na kontrolu)
#   ./scripts/linux/apt-repo.sh --publish      a navyše ho nahrá do vetvy gh-pages
#
# Repozitár obsahuje balík, zoznam balíkov podpísaný kľúčom a katalóg AppStream (DEP-11), z ktorého
# Discover a GNOME Softvér berú názov, autora, licenciu a ikonu ešte pred inštaláciou.
# Súkromný podpisový kľúč je v ~/.config/rsync-commander-release/gnupg (alebo v $RSC_APT_GNUPG);
# verejný kľúč je v linux/apt/rsync-commander.gpg a balík .deb ho inštaluje spolu so zdrojom repozitára.
# Kľúč si zálohujte: bez neho sa nové verzie nedajú podpísať tak, aby ich apt u ľudí prijal.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SITE_URL="https://lacike007.github.io/rsync-commander"
REPO="Lacike007/rsync-commander"
GNUPGHOME="${RSC_APT_GNUPG:-$HOME/.config/rsync-commander-release/gnupg}"
export GNUPGHOME
SITE="$ROOT/build/apt-site"
PUBLISH=0
[ "${1:-}" = "--publish" ] && PUBLISH=1

VERSION="$(sed -n 's/^VERSION = "\(.*\)"$/\1/p' "$ROOT/linux/rsync_commander.py")"
DEB="$(ls "$ROOT"/dist/rsync-commander_"$VERSION"_*.deb 2> /dev/null | head -1)"
# Od 3.0.2 dva balíky: rsync-commander (okno) závisí od rsync-commander-cli (jadro + rscc, nesie zdroj repozitára).
CLI_DEB="$(ls "$ROOT"/dist/rsync-commander-cli_"$VERSION"_*.deb 2> /dev/null | head -1)"
[ -n "$DEB" ] && [ -n "$CLI_DEB" ] || { echo "Najprv vyrobte balíky: ./scripts/linux/package.sh" >&2; exit 1; }
KEY="$(gpg --list-secret-keys --with-colons 2> /dev/null | awk -F: '/^fpr/ {print $10; exit}')"
[ -n "$KEY" ] || { echo "Chýba podpisový kľúč v $GNUPGHOME" >&2; exit 1; }
[ "$(gpg --export "$KEY" | sha256sum)" = "$(sha256sum < "$ROOT/linux/apt/rsync-commander.gpg")" ] || {
    echo "Kľúč v $GNUPGHOME nesedí s linux/apt/rsync-commander.gpg" >&2; exit 1; }
dpkg-deb --contents "$CLI_DEB" | grep "etc/apt/sources.list.d/rsync-commander.sources" > /dev/null || {
    echo "Balík $CLI_DEB je starý (bez zdroja repozitára): spustite ./scripts/linux/package.sh" >&2; exit 1; }

rm -rf "$SITE"
POOL="pool/main/r/rsync-commander"
DISTS="dists/stable"
mkdir -p "$SITE/$POOL" "$SITE/$DISTS/main/binary-amd64" "$SITE/$DISTS/main/dep11" \
         "$SITE/media/icons/64x64" "$SITE/media/icons/128x128"
cp "$DEB" "$CLI_DEB" "$SITE/$POOL/"

# Zoznam balíkov
(cd "$SITE" && apt-ftparchive packages pool > "$DISTS/main/binary-amd64/Packages")
gzip -9kn "$SITE/$DISTS/main/binary-amd64/Packages"

# Ikony a katalóg AppStream (DEP-11) z linux/rsync-commander.metainfo.xml
python3 - "$ROOT" "$SITE" "$VERSION" "$SITE_URL" <<'PY'
import gzip, sys, time
import xml.etree.ElementTree as ET
from PySide6.QtCore import Qt
from PySide6.QtGui import QImage
root, site, version, url = sys.argv[1:]
icon = QImage(f"{root}/docs/icon.png")
for size in (64, 128):
    icon.scaled(size, size, Qt.KeepAspectRatio, Qt.SmoothTransformation).save(f"{site}/media/icons/{size}x{size}/rsync-commander.png")
LANG = "{http://www.w3.org/XML/1998/namespace}lang"
c = ET.parse(f"{root}/linux/rsync-commander.metainfo.xml").getroot()
def q(text):
    return "'" + " ".join(text.split()).replace("'", "''") + "'"
def localized(tag):
    out = {}
    for e in c.findall(tag):
        out[e.get(LANG, "C")] = e.text
    return out
desc = {}
for e in c.find("description"):
    lang = e.get(LANG, "C")
    if e.tag == "p":
        html = f"<p>{' '.join(e.text.split())}</p>"
    else:
        html = "<ul>" + "".join(f"<li>{' '.join(li.text.split())}</li>" for li in e) + "</ul>"
    desc[lang] = desc.get(lang, "") + html
lines = ["---", "File: DEP-11", "Version: '1.0'", "Origin: rsync-commander-stable-main", f"MediaBaseUrl: {url}/media",
         "Priority: 100", f"Time: {time.strftime('%Y%m%dT%H%M%S', time.gmtime())}", "---",
         "Type: desktop-application", f"ID: {c.findtext('id')}", "Package: rsync-commander",
         f"ProjectLicense: {c.findtext('project_license')}", "Name:"]
lines += [f"  {k}: {q(v)}" for k, v in localized("name").items()]
lines += ["Summary:"] + [f"  {k}: {q(v)}" for k, v in localized("summary").items()]
lines += ["Description:"] + [f"  {k}: {q(v)}" for k, v in desc.items()]
dev = c.find("developer")
lines += ["Developer:", f"  id: {dev.get('id')}", "  name:", f"    C: {q(dev.findtext('name'))}"]
lines += ["DeveloperName:", f"  C: {q(dev.findtext('name'))}"]
lines += ["Categories:"] + [f"- {e.text}" for e in c.find("categories")]
lines += ["Url:"] + [f"  {e.get('type')}: {e.text}" for e in c.findall("url")]
lines += ["Icon:", "  remote:",
          "  - url: icons/64x64/rsync-commander.png", "    width: 64", "    height: 64",
          "  - url: icons/128x128/rsync-commander.png", "    width: 128", "    height: 128",
          "  stock: rsync-commander"]
lines += ["Launchable:", "  desktop-id:", "  - rsync-commander.desktop"]
lines += ["Provides:", "  binaries:", "  - rsync-commander"]
lines += ["Releases:", f"- version: '{version}'", "  type: stable", f"  unix-timestamp: {int(time.time())}"]
lines += ["ContentRating:", "  oars-1.1: {}"]
text = ("\n".join(lines) + "\n").encode()
# apt hľadá v Release aj nezabalený súbor, inak katalóg preskočí
open(f"{site}/dists/stable/main/dep11/Components-amd64.yml", "wb").write(text)
with gzip.GzipFile(f"{site}/dists/stable/main/dep11/Components-amd64.yml.gz", "wb", mtime=0) as f:
    f.write(text)
PY

# Release a podpisy
(cd "$SITE/$DISTS" && apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="Rsync Commander" \
    -o APT::FTPArchive::Release::Label="Rsync Commander" \
    -o APT::FTPArchive::Release::Suite=stable \
    -o APT::FTPArchive::Release::Codename=stable \
    -o APT::FTPArchive::Release::Architectures=amd64 \
    -o APT::FTPArchive::Release::Components=main \
    -o APT::FTPArchive::Release::Description="Rsync Commander - two-pane file manager over rsync" \
    release . > Release)
gpg --batch --yes --local-user "$KEY" --clearsign -o "$SITE/$DISTS/InRelease" "$SITE/$DISTS/Release"
gpg --batch --yes --local-user "$KEY" --armor --detach-sign -o "$SITE/$DISTS/Release.gpg" "$SITE/$DISTS/Release"
gpgv --keyring "$ROOT/linux/apt/rsync-commander.gpg" "$SITE/$DISTS/InRelease" 2> /dev/null || {
    echo "Podpis repozitára sa nedá overiť verejným kľúčom." >&2; exit 1; }

# Kľúč, zdroj a stránka projektu
cp "$ROOT/linux/apt/rsync-commander.gpg" "$ROOT/linux/apt/rsync-commander.asc" "$ROOT/linux/apt/rsync-commander.sources" "$SITE/"
touch "$SITE/.nojekyll"
# Stránka projektu (site/) je koreň gh-pages: verzia a odtlačok kľúča sa doplnia pri každom vydaní.
"$ROOT/scripts/site/build.sh" "$SITE" "$VERSION" "$KEY"
# gpg-agent, ktorý gpg pri podpise spustil, by inak ostal bežať a držal otvorené spojenie, z ktorého sa skript spustil (ssh).
gpgconf --kill gpg-agent 2> /dev/null || true
echo "Repozitár je v build/apt-site ($(du -sh "$SITE" | cut -f1))."

[ "$PUBLISH" = 1 ] || exit 0

# Zverejnenie: vetva gh-pages má vždy len jeden commit, aby repozitár nerástol so starými balíkmi.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -a "$SITE/." "$WORK/"
git -C "$WORK" init -q -b gh-pages
git -C "$WORK" config user.name "$(git -C "$ROOT" config user.name)"
git -C "$WORK" config user.email "$(git -C "$ROOT" config user.email)"
git -C "$WORK" add -A
git -C "$WORK" commit -q -m "apt repository: rsync-commander $VERSION"
git -C "$WORK" push -q --force "$(git -C "$ROOT" remote get-url origin)" gh-pages:gh-pages
if ! gh api "repos/$REPO/pages" > /dev/null 2>&1; then
    gh api -X POST "repos/$REPO/pages" -f "source[branch]=gh-pages" -f "source[path]=/" > /dev/null 2>&1 &&
        echo "GitHub Pages zapnuté (prvé zverejnenie trvá pár minút)." ||
        echo "GitHub Pages sa nedalo zapnúť cez gh: zapnite ho v Settings → Pages (vetva gh-pages)."
fi
echo "Zverejnené: $SITE_URL"
