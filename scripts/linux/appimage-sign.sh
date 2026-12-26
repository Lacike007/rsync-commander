#!/bin/sh
# Podpíše hotový AppImage (napr. z CI) kľúčom apt repozitára a vyrobí k nemu nový .zsync:
#
#   ./scripts/linux/appimage-sign.sh <priečinok>/rsync-commander-<verzia>-linux-x86_64.AppImage
#
# Podpis ide do pripravených sekcií .sha256_sig a .sig_key (dĺžka súboru sa nemení). AppImageUpdate po stiahnutí overí, že novú
# verziu podpísal ten istý kľúč ako starú – preto sa kľúč medzi vydaniami NESMIE zmeniť a každé vydanie musí byť podpísané.
# Spúšťa sa na Linuxe pred update-manifest.sh (treba gpg, gpgv, zsyncmake; RSC_ZSYNCMAKE = iná cesta). Kľúč je ten istý ako pri
# scripts/linux/apt-repo.sh: ~/.config/rsync-commander-release/gnupg alebo $RSC_APT_GNUPG.
# Prepíše AppImage, .zsync a ich riadky v SHA256SUMS / SHA256SUMS-linux.txt, ak tam sú.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOOL="$ROOT/scripts/linux/appimage_update.py"
PUBLIC="$ROOT/linux/apt/rsync-commander.gpg"
[ $# = 1 ] && [ -f "$1" ] || { echo "Použitie: $0 SÚBOR.AppImage" >&2; exit 2; }
DIR="$(cd "$(dirname "$1")" && pwd)"
NAME="$(basename "$1")"
GNUPGHOME="${RSC_APT_GNUPG:-$HOME/.config/rsync-commander-release/gnupg}"
export GNUPGHOME
ZSYNCMAKE="${RSC_ZSYNCMAKE:-$(command -v zsyncmake || true)}"
[ -n "$ZSYNCMAKE" ] && [ -x "$ZSYNCMAKE" ] || { echo "Chýba zsyncmake (balík zsync)." >&2; exit 1; }
KEY="$(gpg --list-secret-keys --with-colons 2> /dev/null | awk -F: '/^fpr/ {print $10; exit}')"
[ -n "$KEY" ] || { echo "Chýba podpisový kľúč v $GNUPGHOME" >&2; exit 1; }
WORK="$(mktemp -d)"
# gpg-agent by inak ostal bežať a držal otvorené spojenie, z ktorého sa skript spustil (ssh).
trap 'rm -rf "${WORK:?}"; gpgconf --kill gpg-agent 2> /dev/null || true' EXIT
gpg --export "$KEY" > "$WORK/key.gpg"
cmp -s "$WORK/key.gpg" "$PUBLIC" || { echo "Kľúč v $GNUPGHOME nesedí s linux/apt/rsync-commander.gpg" >&2; exit 1; }

# Podpisuje sa text: SHA-256 (hex) súboru s vynulovanými sekciami podpisu.
python3 -I "$TOOL" digest "$DIR/$NAME" > "$WORK/digest"
gpg --batch --yes --local-user "$KEY" --armor --detach-sign -o "$WORK/digest.asc" "$WORK/digest"
gpg --armor --export "$KEY" > "$WORK/key.asc"
python3 -I "$TOOL" sign "$DIR/$NAME" "$WORK/signed" "$WORK/digest.asc" "$WORK/key.asc"
# Overenie z hotového súboru: podpis a súčet sa z neho čítajú nanovo, kľúč je ten zverejnený.
python3 -I "$TOOL" digest "$WORK/signed" > "$WORK/digest.check"
python3 -I "$TOOL" show "$WORK/signed" .sha256_sig > "$WORK/check.asc"
gpgv --keyring "$PUBLIC" "$WORK/check.asc" "$WORK/digest.check" 2> "$WORK/gpgv.log" || { cat "$WORK/gpgv.log" >&2; exit 1; }

# Čas súboru ostáva (zapisuje sa do hlavičky .zsync).
touch -r "$DIR/$NAME" "$WORK/signed"
chmod 755 "$WORK/signed"
mkdir "$WORK/out"
mv "$WORK/signed" "$WORK/out/$NAME"
(cd "$WORK/out" && "$ZSYNCMAKE" -u "$NAME" -o "$NAME.zsync" "$NAME")
python3 -I "$TOOL" check "$WORK/out/$NAME" "$WORK/out/$NAME.zsync" "$PUBLIC" > /dev/null
cp -p "$WORK/out/$NAME" "$WORK/out/$NAME.zsync" "$DIR/"
for sums in SHA256SUMS SHA256SUMS-linux.txt; do
    [ -f "$DIR/$sums" ] || continue
    { grep -v -e "  $NAME\$" -e "  $NAME.zsync\$" "$DIR/$sums" || true; (cd "$DIR" && sha256sum "$NAME" "$NAME.zsync"); } > "$WORK/sums"
    cp "$WORK/sums" "$DIR/$sums"
done
echo "Podpísané a overené ($KEY): $DIR/$NAME"
