#!/bin/sh
# Manifest pre winget (Windows) k vydaniu: vyplní šablóny z packaging/winget (verzia, dátum, SHA-256 inštalátora).
#   ./scripts/release/winget.sh <priečinok vydania> <verzia>
#   → build/winget/manifests/l/Lacike007/RsyncCommander/<verzia>/*.yaml
# Potom pull request do microsoft/winget-pkgs z forku Lacike007/winget-pkgs (vetva rsync-commander-<verzia>),
# ten istý priečinok manifests/l/Lacike007/RsyncCommander/<verzia>. Inštalátor musí byť už zverejnený vo vydaní.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIR="${1:?použitie: winget.sh <priečinok vydania> <verzia>}"
VERSION="${2:?použitie: winget.sh <priečinok vydania> <verzia>}"
SETUP="$DIR/rsync-commander-$VERSION-windows-x64-setup.exe"
[ -f "$SETUP" ] || { echo "Chýba $SETUP" >&2; exit 1; }
if command -v sha256sum > /dev/null; then SHA="$(sha256sum "$SETUP")"; else SHA="$(shasum -a 256 "$SETUP")"; fi
SHA="$(echo "${SHA%% *}" | tr 'a-f' 'A-F')"
OUT="$ROOT/build/winget/manifests/l/Lacike007/RsyncCommander/$VERSION"
rm -rf "$OUT"
mkdir -p "$OUT"
for template in "$ROOT"/packaging/winget/*.yaml; do
    sed -e "s/@VERSION@/$VERSION/g" -e "s/@SHA256@/$SHA/g" -e "s/@DATE@/$(date +%Y-%m-%d)/g" "$template" > "$OUT/$(basename "$template")"
done
if grep -q "@[A-Z0-9]*@" "$OUT"/*.yaml; then echo "Nevyplnené miesto v šablóne" >&2; exit 1; fi
echo "Manifest: $OUT"
