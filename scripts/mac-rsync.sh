#!/bin/zsh
# Zostaví GNU rsync, ktorý sa pribaľuje do macOS appky (Contents/Helpers/rsync). Appka nikdy neprenáša openrsyncom od Applu.
#   ./scripts/mac-rsync.sh           zostaví (alebo vezme z medzipamäte) a vypíše cestu k univerzálnej binárke
#   ./scripts/mac-rsync.sh --package   pre vydanie: krížovo preložená (nevyskúšaná) architektúra je chyba
#   ./scripts/mac-rsync.sh --print-source   vypíše cestu k stiahnutému zdrojovému archívu (na zverejnenie zdrojov, GPL)
# Verzia a SHA-256 sú pripnuté tu. Nová verzia: zmeniť VERSION a SHA256 (podpis overiť: gpg, pozri nižšie) a
# spustiť ./scripts/test.sh. Výsledok je v build/mac-rsync/ a znovu sa nezostavuje, kým sa nezmení tento skript.
# Beží aj samostatne (kópia rsync-macos-build.sh pri zverejnených zdrojoch): archív a kľúč si vezme zo svojho
# priečinka, výsledok dá do ./mac-rsync-build. RSC_RSYNC_OUT=<priečinok> zmení miesto výsledku, MINOS=13.0 najnižší systém.
set -euo pipefail

VERSION=3.5.3
SHA256=5e7bf581746e89bceb8f07ee0737e8e507ce8502a939354a24da1411c4dc8446
# Podpisový kľúč vydaní od 3.5.1 (odtlačok zverejnený na https://rsync.samba.org/download.html).
KEY_FPR=C0E1054505704F757D925AB26A64E8AA2EFBCF5D
URL="https://download.samba.org/pub/rsync/src"

ROOT="${0:A:h:h}"
NAME="rsync-$VERSION"
SELF="${0:A:h}"
if [[ -f "$ROOT/Resources/Info.plist" ]]; then
    OUT="${RSC_RSYNC_OUT:-$ROOT/build/mac-rsync}"
    KEY="$ROOT/packaging/mac-rsync/rsync-release-key.asc"
    PATCH="$ROOT/packaging/mac-rsync/mtime-after-rename.patch"
    MINOS="${MINOS:-$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$ROOT/Resources/Info.plist")}"
else
    OUT="${RSC_RSYNC_OUT:-$PWD/mac-rsync-build}"
    KEY="$SELF/rsync-release-key.asc"
    PATCH="$SELF/mtime-after-rename.patch"
    MINOS="${MINOS:-13.0}"
fi
TARBALL="$OUT/source/$NAME.tar.gz"
# Kľúč medzipamäte: verzia, najnižší systém, obsah tohto skriptu (voľby zostavenia) a záplaty.
STAMP="$VERSION $SHA256 $MINOS $(cat "${0:A}" "$PATCH" | shasum -a 256 | cut -d' ' -f1)"
BIN="$OUT/rsync"

[[ "${1:-}" == "--print-source" ]] && { echo "$TARBALL"; exit 0; }
PACKAGE=0
[[ "${1:-}" == "--package" ]] && PACKAGE=1
hash_of() { shasum -a 256 "$1" | cut -d' ' -f1 }
# Záznam: kľúč, odtlačok hotovej binárky a „cross“, keď sa niektorá architektúra nedala vyskúšať.
if [[ -x "$BIN" && -f "$OUT/stamp" ]]; then
    saved="$(<"$OUT/stamp")"
    current="$STAMP $(hash_of "$BIN")"
    if [[ "$saved" == "$current" || ( "$saved" == "$current cross" && $PACKAGE == 0 ) ]]; then
        echo "$BIN"
        exit 0
    fi
fi

# Všetky hlásenia na stderr: na stdout ide len cesta k výsledku.
exec 3>&1 1>&2
# Zostavenie v novom dočasnom priečinku (cesta bez medzier; configure/make ich neznášajú).
WORK=$(mktemp -d "${TMPDIR:-/tmp}/rsc-mac-rsync.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$OUT/source"
# Samostatný beh: priložený archív.
[[ -f "$TARBALL" || ! -f "$SELF/$NAME.tar.gz" ]] || cp "$SELF/$NAME.tar.gz" "$TARBALL"
CURL=(curl -fsSL --proto '=https' --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 600)
if [[ ! -f "$TARBALL" || "$(shasum -a 256 "$TARBALL" | cut -d' ' -f1)" != "$SHA256" ]]; then
    mkdir "$WORK/download"
    $CURL -o "$WORK/download/$NAME.tar.gz" "$URL/$NAME.tar.gz"
    got=$(shasum -a 256 "$WORK/download/$NAME.tar.gz" | cut -d' ' -f1)
    [[ "$got" == "$SHA256" ]] || { echo "CHYBA: SHA-256 archívu $NAME nesedí ($got, čakal sa $SHA256)."; exit 1; }
    if command -v gpg > /dev/null; then
        # Podpis priložený pri kľúči (overuje sa rovnako): samba.org ho strojom CI občas nevydá.
        if [[ -f "${KEY:h}/$NAME.tar.gz.asc" ]]; then
            cp "${KEY:h}/$NAME.tar.gz.asc" "$WORK/download/"
        else
            $CURL -o "$WORK/download/$NAME.tar.gz.asc" "$URL/$NAME.tar.gz.asc"
        fi
        mkdir -m 700 "$WORK/gnupg"
        gpg --homedir "$WORK/gnupg" --batch --quiet --import "$KEY"
        # (`status` je v zsh len na čítanie.)
        sig=$(gpg --homedir "$WORK/gnupg" --batch --status-fd 1 --verify "$WORK/download/$NAME.tar.gz.asc" "$WORK/download/$NAME.tar.gz") || sig=""
        [[ "$sig" == *"VALIDSIG "*" $KEY_FPR"* ]] || { echo "CHYBA: GPG podpis archívu $NAME neplatí."; exit 1; }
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
crossed=""
for arch in arm64 x86_64; do
    mkdir "$WORK/$arch"
    tar -xzf "$TARBALL" -C "$WORK/$arch" --strip-components 1
    # Jediná naša zmena rsyncu: ovládač FAT32 v macOS 15 stratí pri premenovaní čas súboru (dôvod je v záplate).
    patch -d "$WORK/$arch" -p1 --no-backup-if-mismatch -i "$PATCH"
    triple=${arch/arm64/aarch64}-apple-darwin
    # Keď sa programy tejto architektúry dajú spustiť (Rosetta), configure ich skúša ako natívne; inak krížový preklad.
    cross=(--build=$triple --host=$triple)
    if [[ "$arch" != "$host_arch" ]] && ! /usr/bin/arch -$arch /usr/bin/true 2>/dev/null; then
        if (( PACKAGE )); then
            echo "CHYBA: programy $arch sa tu nedajú spustiť, takže by do vydania šla nevyskúšaná binárka (nainštalujte Rosettu: softwareupdate --install-rosetta)."
            exit 1
        fi
        echo "POZOR: programy $arch sa tu nedajú spustiť – configure nič nevyskúša (krížový preklad)."
        crossed=" cross"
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
echo "$STAMP $(hash_of "$BIN")$crossed" > "$OUT/stamp"
echo "$BIN" >&3
