#!/bin/sh
# Manifest pre winget (Windows) k vydaniu: vyplní šablóny z packaging/winget (verzia, dátum, SHA-256 inštalátora).
#   ./scripts/release/winget.sh <priečinok vydania> <verzia> [dátum vydania RRRR-MM-DD]
#   → build/winget/manifests/l/Lacike007/RsyncCommander/<verzia>/*.yaml
# Potom pull request do microsoft/winget-pkgs z forku Lacike007/winget-pkgs (vetva rsync-commander-<verzia>),
# ten istý priečinok manifests/l/Lacike007/RsyncCommander/<verzia>. Inštalátor musí byť už zverejnený vo vydaní.
# Bez tretieho argumentu sa dátum zistí z vydania na GitHube (gh): manifest sa môže robiť aj dni po vydaní.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DIR="${1:?použitie: winget.sh <priečinok vydania> <verzia> [RRRR-MM-DD]}"
VERSION="${2:?použitie: winget.sh <priečinok vydania> <verzia> [RRRR-MM-DD]}"
SETUP="$DIR/rsync-commander-$VERSION-windows-x64-setup.exe"
[ -f "$SETUP" ] || { echo "Chýba $SETUP" >&2; exit 1; }
# RSC_NO_ARM64=1 (ako v update-manifest.sh): vydanie bez ARM64, manifest bez jeho inštalátorov.
NO_ARM64="${RSC_NO_ARM64:+1}"
SETUP_ARM64="$DIR/rsync-commander-$VERSION-windows-arm64-setup.exe"
if [ -z "$NO_ARM64" ]; then [ -f "$SETUP_ARM64" ] || { echo "Chýba $SETUP_ARM64" >&2; exit 1; }; fi
sha_of() {
    if command -v sha256sum > /dev/null; then S="$(sha256sum "$1")"; else S="$(shasum -a 256 "$1")"; fi
    echo "${S%% *}" | tr 'a-f' 'A-F'
}
SHA="$(sha_of "$SETUP")"
SHA_ARM64=""
if [ -z "$NO_ARM64" ]; then SHA_ARM64="$(sha_of "$SETUP_ARM64")"; else SHA_ARM64="0"; fi
DATE="${3:-}"
if [ -z "$DATE" ]; then
    DATE="$(gh release view "v$VERSION" -R Lacike007/rsync-commander --json publishedAt -q .publishedAt)" ||
        { echo "Dátum vydania v$VERSION sa nepodarilo zistiť; dajte ho ako tretí argument (RRRR-MM-DD)." >&2; exit 1; }
    DATE="${DATE%%T*}"
fi
case "$DATE" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *) echo "Zlý dátum vydania: „${DATE}“ (treba RRRR-MM-DD; vydanie musí byť zverejnené)" >&2; exit 1 ;;
esac
OUT="$ROOT/build/winget/manifests/l/Lacike007/RsyncCommander/$VERSION"
rm -rf "$OUT"
mkdir -p "$OUT"
for template in "$ROOT"/packaging/winget/*.yaml; do
    sed -e "s/@VERSION@/$VERSION/g" -e "s/@SHA256@/$SHA/g" -e "s/@SHA256_ARM64@/$SHA_ARM64/g" -e "s/@DATE@/$DATE/g" "$template" > "$OUT/$(basename "$template")"
done
if [ -n "$NO_ARM64" ]; then
    # Vyhodí položky „- Architecture: arm64“ (od nej po ďalšiu položku zoznamu alebo riadok bez odsadenia).
    for file in "$OUT"/*.yaml; do
        awk '/^- / { skip = ($0 ~ /^- Architecture: arm64/) } /^[^ -]/ { skip = 0 } !skip' "$file" > "$file.tmp" && mv "$file.tmp" "$file"
    done
fi
if grep -q "@[A-Z0-9]*@" "$OUT"/*.yaml; then echo "Nevyplnené miesto v šablóne" >&2; exit 1; fi
echo "Manifest: $OUT"
