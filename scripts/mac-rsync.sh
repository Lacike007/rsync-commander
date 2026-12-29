#!/bin/zsh
# Zostaví GNU rsync, ktorý sa pribaľuje do macOS appky (Contents/Helpers/rsync). Appka nikdy neprenáša openrsyncom od Applu.
#   ./scripts/mac-rsync.sh           zostaví (alebo vezme z medzipamäte) a vypíše cestu k univerzálnej binárke
#   ./scripts/mac-rsync.sh --print-source   vypíše cestu k stiahnutému zdrojovému archívu (na zverejnenie zdrojov, GPL)
# Verzia a SHA-256 sú pripnuté tu. Nová verzia: zmeniť VERSION a SHA256 (podpis overiť: gpg, pozri nižšie) a
# spustiť ./scripts/test.sh. Výsledok je v build/mac-rsync/ a znovu sa nezostavuje, kým sa nezmení tento skript.
set -euo pipefail

VERSION=3.5.3
SHA256=5e7bf581746e89bceb8f07ee0737e8e507ce8502a939354a24da1411c4dc8446
# Podpisový kľúč vydaní od 3.5.1 (odtlačok zverejnený na https://rsync.samba.org/download.html).
KEY_FPR=C0E1054505704F757D925AB26A64E8AA2EFBCF5D
URL="https://download.samba.org/pub/rsync/src"

ROOT="${0:A:h:h}"
OUT="$ROOT/build/mac-rsync"
NAME="rsync-$VERSION"
TARBALL="$OUT/source/$NAME.tar.gz"
MINOS=$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$ROOT/Resources/Info.plist")
# Kľúč medzipamäte: verzia, najnižší systém a obsah tohto skriptu (voľby zostavenia).
STAMP="$VERSION $SHA256 $MINOS $(shasum -a 256 "${0:A}" | cut -d' ' -f1)"
BIN="$OUT/rsync"

[[ "${1:-}" == "--print-source" ]] && { echo "$TARBALL"; exit 0; }
if [[ -x "$BIN" && -f "$OUT/stamp" && "$(<"$OUT/stamp")" == "$STAMP" ]]; then
    echo "$BIN"
    exit 0
fi

# Všetky hlásenia na stderr: na stdout ide len cesta k výsledku.
exec 3>&1 1>&2
# Zostavenie v novom dočasnom priečinku (cesta bez medzier; configure/make ich neznášajú).
WORK=$(mktemp -d "${TMPDIR:-/tmp}/rsc-mac-rsync.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$OUT/source"
if [[ ! -f "$TARBALL" || "$(shasum -a 256 "$TARBALL" | cut -d' ' -f1)" != "$SHA256" ]]; then
    mkdir "$WORK/download"
    # Staršie vydania server presúva do old-versions.
    curl -fsSL --proto '=https' -o "$WORK/download/$NAME.tar.gz" "$URL/$NAME.tar.gz" \
        || curl -fsSL --proto '=https' -o "$WORK/download/$NAME.tar.gz" "${URL%/src}/old-versions/$NAME.tar.gz"
    got=$(shasum -a 256 "$WORK/download/$NAME.tar.gz" | cut -d' ' -f1)
    [[ "$got" == "$SHA256" ]] || { echo "CHYBA: SHA-256 archívu $NAME nesedí ($got, čakal sa $SHA256)."; exit 1; }
    if command -v gpg > /dev/null; then
        curl -fsSL --proto '=https' -o "$WORK/download/$NAME.tar.gz.asc" "$URL/$NAME.tar.gz.asc"
        mkdir -m 700 "$WORK/gnupg"
        gpg --homedir "$WORK/gnupg" --batch --quiet --import "$ROOT/packaging/mac-rsync/rsync-release-key.asc"
        status=$(gpg --homedir "$WORK/gnupg" --batch --status-fd 1 --verify "$WORK/download/$NAME.tar.gz.asc" "$WORK/download/$NAME.tar.gz")
        [[ "$status" == *"VALIDSIG "*" $KEY_FPR"* ]] || { echo "CHYBA: GPG podpis archívu $NAME neplatí."; exit 1; }
        gpgconf --homedir "$WORK/gnupg" --kill all 2>/dev/null || true
        echo "GPG podpis $NAME overený."
    else
        echo "gpg nie je nainštalované: archív $NAME sa overil len podľa pripnutého SHA-256."
    fi
    mv "$WORK/download/$NAME.tar.gz" "$TARBALL"
fi

# Čisté prostredie: hlavičky a knižnice z Homebrew sa nesmú dostať do binárky.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
unset CPPFLAGS LDFLAGS LIBRARY_PATH CPATH PKG_CONFIG_PATH CFLAGS SDKROOT 2>/dev/null || true
export MACOSX_DEPLOYMENT_TARGET=$MINOS
host_arch=$(uname -m)
slices=()
for arch in arm64 x86_64; do
    mkdir "$WORK/$arch"
    tar -xzf "$TARBALL" -C "$WORK/$arch" --strip-components 1
    triple=${arch/arm64/aarch64}-apple-darwin
    # Keď sa programy tejto architektúry dajú spustiť (Rosetta), configure ich skúša ako natívne; inak krížový preklad.
    cross=(--build=$triple --host=$triple)
    if [[ "$arch" != "$host_arch" ]] && ! /usr/bin/arch -$arch /usr/bin/true 2>/dev/null; then
        echo "POZOR: programy $arch sa tu nedajú spustiť – configure nič nevyskúša (krížový preklad)."
        cross=(--host=$triple)
    fi
    echo "Zostavujem rsync $VERSION ($arch, macOS $MINOS)…"
    (
        cd "$WORK/$arch"
        ./configure "${cross[@]}" \
            CC="clang -arch $arch -mmacosx-version-min=$MINOS" \
            CXX="clang++ -arch $arch -mmacosx-version-min=$MINOS" \
            CFLAGS="-O2 -ffile-prefix-map=$WORK/$arch=." \
            --with-included-popt --with-included-zlib --disable-md2man \
            --disable-openssl --disable-xxhash --disable-zstd --disable-lz4 --disable-idn \
            --disable-roll-simd --disable-roll-asm --disable-md5-asm \
            > configure.out 2>&1 || { tail -40 configure.out; exit 1; }
        make -j$(sysctl -n hw.ncpu) rsync > make.out 2>&1 || { tail -40 make.out; exit 1; }
        strip rsync
    )
    slices+=("$WORK/$arch/rsync")
done
lipo -create "${slices[@]}" -output "$WORK/rsync"

# Len systémové knižnice: inak by appka na cudzom Macu rsync nespustila.
foreign=$(otool -arch all -L "$WORK/rsync" | grep '^[[:space:]]' | awk '{print $1}' | grep -vE '^(/usr/lib/|/System/)' || true)
[[ -z "$foreign" ]] || { echo "CHYBA: rsync potrebuje nesystémové knižnice: $foreign"; exit 1; }
# Podpis (lipo a strip ho zneplatnia); appka ho pri balení nahradí svojím.
codesign --force --sign - "$WORK/rsync"
# Schopnosti, o ktoré sa appka opiera (-A, -X, --iconv, hardlinky).
info=$("$WORK/rsync" --version)
for need in "version $VERSION" " ACLs" "xattrs" " iconv" "hardlinks" "symtimes"; do
    [[ "$info" == *"$need"* ]] || { echo "CHYBA: zostavenému rsyncu chýba „$need“:\n$info"; exit 1; }
done
[[ "$info" != *"no ACLs"* && "$info" != *"no xattrs"* && "$info" != *"no iconv"* ]] || { echo "CHYBA: chýbajúca schopnosť:\n$info"; exit 1; }

cp "$WORK/arm64/COPYING" "$OUT/COPYING"
cp "$WORK/arm64/popt/COPYING" "$OUT/COPYING.popt"
cp "$WORK/rsync" "$BIN.new"
mv -f "$BIN.new" "$BIN"
echo "$STAMP" > "$OUT/stamp"
echo "$BIN" >&3
