#!/bin/sh
# Rsync Commander – inštalácia jedným príkazom / one-line install (Linux, macOS):
#
#   curl -fsSL https://raw.githubusercontent.com/Lacike007/rsync-commander/main/scripts/get.sh | sh
#
# Linux s apt (Ubuntu, Debian, KDE neon, Mint): pridá podpísaný repozitár a nainštaluje balík – ďalšie verzie
#   prídu s aktualizáciami systému.
# Linux s dnf/yum (Fedora, RHEL…), zypper (openSUSE) alebo pacman (Arch): doinštaluje závislosti týmto správcom
#   a appku z tar.gz do ~/.local (balík pre tieto systémy zatiaľ nie je).
# macOS: stiahne appku z posledného vydania, overí SHA-256, uloží ju do /Applications (alebo ~/Applications)
#   a ponúkne novší rsync cez Homebrew.
# Sťahuje len z github.com a lacike007.github.io; súbory overuje podpísaným manifestom vydania (Ed25519, kľúč je
# v tomto skripte; treba OpenSSL 3 alebo python3; bez nich sa skript zastaví, ak nie je RSC_GET_UNVERIFIED=1).
# Na skúšky: RSC_APP_DIR=<priečinok> (macOS, inam než do Applications, bežiaca appka sa nezatvára),
#            RSC_METHOD=tarball (Linux bez apt repozitára), RSC_SKIP_DEPS=1 (bez inštalácie závislostí).
set -eu

REPO="Lacike007/rsync-commander"
PAGES="https://lacike007.github.io/rsync-commander"
RELEASES="https://github.com/$REPO/releases"

say() { printf '%s\n' "$*"; }
fail() { printf 'Chyba / Error: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" > /dev/null 2>&1; }

WORK="$(mktemp -d)"
# Prerušenie (Ctrl+C) skript naozaj ukončí; inak by pokračoval ďalším krokom (napr. zmazal appku bez náhrady).
trap 'rm -rf "$WORK"' EXIT
trap 'exit 130' INT TERM

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    have sudo || SUDO_MISSING=1
    SUDO="sudo"
fi

latest_version() {
    # Číslo posledného vydania z presmerovania …/releases/latest → …/tag/vX.Y.Z (bez API a limitov).
    url="$(curl -fsSIL --proto '=https' -o /dev/null -w '%{url_effective}' "$RELEASES/latest")"
    version="${url##*/tag/v}"
    # Len číslo verzie (napr. 2.7.6) – ide do adries a ciest.
    printf '%s' "$version" | grep -Eq '^[0-9]+(\.[0-9]+){1,3}$' || fail "posledné vydanie sa nenašlo / latest release not found ($url)"
    printf '%s' "$version"
}

download() {
    curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "$2" "$1" || fail "sťahovanie zlyhalo / download failed: $1"
}

sha256_of() {
    if have sha256sum; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

verify() {
    # verify <súbor> <očakávaný súčet>
    [ -n "$2" ] || fail "kontrolný súčet chýba / checksum missing for $(basename "$1")"
    [ "$(sha256_of "$1")" = "$2" ] || fail "kontrolný súčet nesedí / checksum mismatch: $(basename "$1")"
    say "✓ SHA-256 $(basename "$1")"
}

# Verejný kľúč vydavateľa (Ed25519; ten istý nesie appka pre aktualizáciu na Windowse). Je v tomto skripte,
# nie vo vydaní: podvrhnutý súbor vo vydaní spolu s podvrhnutým súčtom tak neprejde.
PUBLIC_KEY='-----BEGIN PUBLIC KEY-----
MCowBQYDK2VwAyEAm7yo6ytXNfbs47UkEVrSAfZFBHmajq7Kk3LAKEbIfVI=
-----END PUBLIC KEY-----'

openssl3() {
    # OpenSSL 3 vie Ed25519; LibreSSL v macOS nie. Hľadá sa v PATH aj v bežných miestach Homebrew.
    for candidate in openssl /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl /opt/homebrew/bin/openssl /usr/local/bin/openssl; do
        if have "$candidate" && "$candidate" version 2> /dev/null | grep -q '^OpenSSL [3-9]'; then
            printf '%s' "$candidate"
            return 0
        fi
    done
    return 1
}

python3_tool() {
    # python3 na čistý Python overovač; na macOS /usr/bin/python3 bez Command Line Tools len otvorí inštalačné okno.
    for candidate in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3; do
        have "$candidate" || continue
        path="$(command -v "$candidate")"
        if [ "$path" = /usr/bin/python3 ] && [ "$(uname -s)" = Darwin ] && ! xcode-select -p > /dev/null 2>&1; then
            continue
        fi
        printf '%s' "$path"
        return 0
    done
    return 1
}

# Čistý Python (bez knižníc): overenie Ed25519 podľa referenčného algoritmu z RFC 8032, pre systémy bez OpenSSL 3.
# Argumenty: verejný kľúč (PEM), podpis (base64), súbor. Skončí s 0 len pri platnom podpise.
write_ed25519_verifier() {
    cat > "$WORK/ed25519_verify.py" << 'PYEOF'
import sys, base64, hashlib
p = 2**255 - 19
q = 2**252 + 27742317777372353535851937790883648493
d = -121665 * pow(121666, p - 2, p) % p
I = pow(2, (p - 1) // 4, p)

def add(P, Q):
    A = (P[1] - P[0]) * (Q[1] - Q[0]) % p
    B = (P[1] + P[0]) * (Q[1] + Q[0]) % p
    C = 2 * P[3] * Q[3] * d % p
    D = 2 * P[2] * Q[2] % p
    E, F, G, H = B - A, D - C, D + C, B + A
    return (E * F % p, G * H % p, F * G % p, E * H % p)

def mul(s, P):
    Q = (0, 1, 1, 0)
    while s > 0:
        if s & 1:
            Q = add(Q, P)
        P = add(P, P)
        s >>= 1
    return Q

def equal(P, Q):
    return (P[0] * Q[2] - Q[0] * P[2]) % p == 0 and (P[1] * Q[2] - Q[1] * P[2]) % p == 0

def decode(b):
    if len(b) != 32:
        return None
    y = int.from_bytes(b, "little")
    sign = y >> 255
    y &= (1 << 255) - 1
    if y >= p:
        return None
    x2 = (y * y - 1) * pow(d * y * y + 1, p - 2, p) % p
    x = pow(x2, (p + 3) // 8, p)
    if (x * x - x2) % p != 0:
        x = x * I % p
    if (x * x - x2) % p != 0:
        return None
    if x == 0 and sign:
        return None
    if x & 1 != sign:
        x = p - x
    return (x, y, 1, x * y % p)

gy = 4 * pow(5, p - 2, p) % p
B = decode(gy.to_bytes(32, "little"))

def main():
    pem = open(sys.argv[1]).read().splitlines()
    der = base64.b64decode("".join(x.strip() for x in pem if not x.startswith("-----")))
    pub = der[-32:]
    sig = base64.b64decode(open(sys.argv[2]).read())
    msg = open(sys.argv[3], "rb").read()
    if len(der) != 44 or len(sig) != 64:
        return 1
    A, R = decode(pub), decode(sig[:32])
    S = int.from_bytes(sig[32:], "little")
    if A is None or R is None or S >= q:
        return 1
    h = int.from_bytes(hashlib.sha512(sig[:32] + pub + msg).digest(), "little") % q
    return 0 if equal(mul(S, B), add(R, mul(h, A))) else 1

sys.exit(main())
PYEOF
}

# signed_sha256 <verzia> <druh: linux|macos> → podpísaný súčet z manifestu vydania. Každé vydanie od 3.0.0 nesie
# súbory pre Linux a macOS v manifeste, takže chýbajúci manifest, súbor v ňom či neplatný podpis inštaláciu
# zastavia – inak by stačilo manifest z vydania zmazať a podpis by sa obišiel. Bez OpenSSL 3 aj bez python3 sa
# podpis nedá overiť: skript sa zastaví, ak si používateľ výslovne nevypýta len kontrolný súčet (RSC_GET_UNVERIFIED=1).
signed_sha256() {
    tool="$(openssl3)" || tool=""
    py=""
    [ -n "$tool" ] || py="$(python3_tool)" || py=""
    if [ -z "$tool" ] && [ -z "$py" ]; then
        if [ "${RSC_GET_UNVERIFIED:-}" = 1 ]; then
            say "– podpis sa nekontroluje (RSC_GET_UNVERIFIED=1), len SHA-256 / signature NOT checked (RSC_GET_UNVERIFIED=1), SHA-256 only" >&2
            return 0
        fi
        {
            say "Chyba / Error: the release signature cannot be checked on this system (neither OpenSSL 3 nor python3 found)."
            say "Podpis vydania sa na tomto systéme nedá overiť (chýba OpenSSL 3 aj python3)."
            say "  - install OpenSSL 3, e.g. on macOS:  brew install openssl@3   (then run this installer again)"
            say "  - or accept the checksum-only check (SHA-256 from the same release, no signature):"
            say "      curl -fsSL https://raw.githubusercontent.com/$REPO/main/scripts/get.sh | RSC_GET_UNVERIFIED=1 sh"
        } >&2
        exit 1
    fi
    curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "$WORK/manifest.json" "$RELEASES/download/v$1/rsync-commander-update.json" 2> /dev/null \
        && curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "$WORK/manifest.sig" "$RELEASES/download/v$1/rsync-commander-update.json.sig" 2> /dev/null \
        || fail "vydanie nemá podpísaný manifest / the release has no signed manifest"
    printf '%s\n' "$PUBLIC_KEY" > "$WORK/public.pem"
    if [ -n "$tool" ]; then
        base64 -d < "$WORK/manifest.sig" > "$WORK/manifest.sig.bin" 2> /dev/null \
            || base64 -D < "$WORK/manifest.sig" > "$WORK/manifest.sig.bin" 2> /dev/null || fail "podpis sa nedá prečítať / unreadable signature"
        "$tool" pkeyutl -verify -rawin -pubin -inkey "$WORK/public.pem" -in "$WORK/manifest.json" -sigfile "$WORK/manifest.sig.bin" > /dev/null 2>&1 \
            || fail "podpis vydania nesedí / release signature is invalid"
    else
        write_ed25519_verifier
        "$py" -I "$WORK/ed25519_verify.py" "$WORK/public.pem" "$WORK/manifest.sig" "$WORK/manifest.json" > /dev/null 2>&1 \
            || fail "podpis vydania nesedí / release signature is invalid"
    fi
    grep -qF "\"version\": \"$1\"" "$WORK/manifest.json" || fail "podpísaný manifest je pre inú verziu / signed manifest is for another version"
    # Súčet z bloku "sha256" (manifest píše update-manifest.sh, jeden kľúč na riadok).
    digest="$(awk -v kind="\"$2\":" '/"sha256": \{/ { block = 1; next } block && /\}/ { block = 0 }
        block && $1 == kind { gsub(/[",]/, "", $2); print $2 }' "$WORK/manifest.json")"
    [ -n "$digest" ] || fail "v podpísanom manifeste chýba súbor pre $2 / the signed manifest lacks the $2 file"
    say "✓ podpis vydania / release signature" >&2
    printf '%s' "$digest"
}

# verify_release <súbor> <súčet zo SHA256SUMS> <podpísaný súčet alebo prázdne>: podpísaný má prednosť.
verify_release() {
    verify "$1" "${3:-$2}"
}

# --- macOS ---------------------------------------------------------------------------------------------

install_mac() {
    version="$(latest_version)"
    say "Rsync Commander $version pre macOS / for macOS"
    download "$RELEASES/download/v$version/RsyncCommander.zip" "$WORK/RsyncCommander.zip"
    download "$RELEASES/download/v$version/RsyncCommander.zip.sha256" "$WORK/zip.sha256"
    signed="$(signed_sha256 "$version" macos)" || exit 1
    verify_release "$WORK/RsyncCommander.zip" "$(cut -d' ' -f1 < "$WORK/zip.sha256")" "$signed"
    ditto -x -k "$WORK/RsyncCommander.zip" "$WORK/app"
    [ -d "$WORK/app/Rsync Commander.app" ] || fail "v archíve nie je appka / app missing in the archive"
    target="${RSC_APP_DIR:-/Applications}"
    [ -w "$target" ] || { target="$HOME/Applications"; mkdir -p "$target"; }
    # Bežiaca appka sa najprv slušne ukončí, potom sa nahradí.
    # Nová appka sa najprv celá skopíruje vedľa a až potom vymení: pri chybe (plný disk) ostane stará.
    ditto "$WORK/app/Rsync Commander.app" "$target/.Rsync Commander.app.new" || { rm -rf "$target/.Rsync Commander.app.new"; fail "kopírovanie zlyhalo / copy failed"; }
    [ -n "${RSC_APP_DIR:-}" ] || osascript -e 'tell application id "local.rsynccommander" to quit' > /dev/null 2>&1 || true
    rm -rf "$target/Rsync Commander.app"
    mv "$target/.Rsync Commander.app.new" "$target/Rsync Commander.app"
    say "Nainštalované / Installed: $target/Rsync Commander.app"
    if have brew; then
        if ! brew list rsync > /dev/null 2>&1; then
            say "Novší rsync (odporúča sa) / A newer rsync (recommended):  brew install rsync"
        fi
    else
        say "Tip: novší rsync cez Homebrew (https://brew.sh) / a newer rsync via Homebrew:  brew install rsync"
    fi
    [ -n "${RSC_APP_DIR:-}" ] || open "$target/Rsync Commander.app" || true
}

# --- Linux ---------------------------------------------------------------------------------------------

install_apt() {
    [ "$(dpkg --print-architecture)" = "amd64" ] || return 1
    [ -z "${SUDO_MISSING:-}" ] || fail "treba sudo / sudo is needed"
    say "Repozitár apt / apt repository: $PAGES"
    download "$PAGES/rsync-commander.gpg" "$WORK/rsync-commander.gpg"
    download "$PAGES/rsync-commander.sources" "$WORK/rsync-commander.sources"
    # Pripnutý SHA-256 súboru s podpisovým kľúčom repozitára (linux/apt/rsync-commander.gpg); iný kľúč sa nenainštaluje.
    [ "$(sha256_of "$WORK/rsync-commander.gpg")" = "830eee5f2795b8cb4965393737724d2c8d96824c90126be1de285b415bad2304" ] \
        || fail "kľúč repozitára nesedí s pripnutým / the repository key does not match the pinned one"
    grep -q "^Signed-By: /usr/share/keyrings/rsync-commander.gpg" "$WORK/rsync-commander.sources" \
        || fail "neočakávaný súbor repozitára / unexpected repository file"
    # Každý krok sa kontroluje (funkcia beží v „install_apt && …“, kde set -e neplatí). Keď balík nejde
    # nainštalovať (napr. starší systém), repozitár sa zase odstráni a skript to povie.
    $SUDO install -m 644 "$WORK/rsync-commander.gpg" /usr/share/keyrings/rsync-commander.gpg || fail "sudo zlyhalo / sudo failed"
    $SUDO install -m 644 "$WORK/rsync-commander.sources" /etc/apt/sources.list.d/rsync-commander.sources || fail "sudo zlyhalo / sudo failed"
    if ! $SUDO apt-get update || ! $SUDO apt-get install -y rsync-commander; then
        $SUDO rm -f /etc/apt/sources.list.d/rsync-commander.sources /usr/share/keyrings/rsync-commander.gpg
        fail "balík sa nepodarilo nainštalovať / the package could not be installed (skúste / try: RSC_METHOD=tarball)"
    fi
    say "Nainštalované / Installed: rsync-commander (aktualizácie s aktualizáciami systému / updates come with system updates)"
}

# install_packages <povinné> <voliteľné> <príkaz správcu>
install_packages() {
    required="$1" optional="$2" manager="$3"
    say "Závislosti / Dependencies: $required"
    # shellcheck disable=SC2086
    $SUDO $manager $required || fail "závislosti sa nepodarilo nainštalovať / dependencies failed"
    for package in $optional; do
        # shellcheck disable=SC2086
        $SUDO $manager "$package" > /dev/null 2>&1 && say "✓ $package" || say "– $package (nenašiel sa / not available)"
    done
}

install_tarball() {
    [ "$(uname -m)" = "x86_64" ] || fail "zatiaľ len x86_64 / x86_64 only for now"
    [ "$(id -u)" -ne 0 ] || fail "spustite ako bežný používateľ, nie root – appka sa inštaluje do ~/.local / run as a normal user, not root"
    version="$(latest_version)"
    name="rsync-commander-$version-linux-x86_64"
    download "$RELEASES/download/v$version/$name.tar.gz" "$WORK/$name.tar.gz"
    download "$RELEASES/download/v$version/SHA256SUMS-linux.txt" "$WORK/SHA256SUMS"
    signed="$(signed_sha256 "$version" linux)" || exit 1
    verify_release "$WORK/$name.tar.gz" "$(grep "  $name.tar.gz\$" "$WORK/SHA256SUMS" | cut -d' ' -f1)" "$signed"
    # Záloha cez Python, keby systémový tar zlyhal (napr. GNU tar pod emuláciou x86_64); filter „data“
    # nepustí cesty mimo priečinka ani špeciálne súbory.
    tar -xzf "$WORK/$name.tar.gz" -C "$WORK" 2> /dev/null || python3 -c '
import sys, tarfile
with tarfile.open(sys.argv[1]) as archive:
    archive.extractall(sys.argv[2], filter="data")' "$WORK/$name.tar.gz" "$WORK" || fail "archív sa nedá rozbaliť / cannot unpack the archive"
    RSC_NO_TOOLS=1 sh "$WORK/$name/install.sh"
}

install_linux() {
    if [ "${RSC_METHOD:-}" != tarball ] && have apt-get && have dpkg; then
        install_apt && return
    fi
    if [ -n "${RSC_SKIP_DEPS:-}" ]; then
        install_tarball
        return
    fi
    [ -z "${SUDO_MISSING:-}" ] || fail "treba sudo / sudo is needed"
    if have dnf || have yum; then
        manager="$(have dnf && echo dnf || echo yum) install -y"
        install_packages "python3 python3-pyside6 python3-cryptography rsync openssh-clients" \
            "bsdtar libsecret p7zip-plugins libheif-tools poppler-utils gvfs-fuse tesseract" "$manager"
    elif have zypper; then
        install_packages "python3 python3-pyside6 python3-cryptography rsync openssh-clients" \
            "bsdtar libsecret-tools 7zip libheif1 poppler-tools gvfs-fuse tesseract-ocr" "zypper --non-interactive install"
    elif have pacman; then
        install_packages "python pyside6 python-cryptography rsync openssh" \
            "libarchive libsecret 7zip libheif poppler gvfs tesseract" "pacman -S --needed --noconfirm"
    else
        say "Správca balíkov sa nenašiel – závislosti (python3, PySide6, rsync, ssh) nainštalujte sami."
        say "No supported package manager – install python3, PySide6, rsync and ssh yourself."
    fi
    install_tarball
}

case "$(uname -s)" in
    Darwin) install_mac ;;
    Linux) install_linux ;;
    *) fail "nepodporovaný systém / unsupported system: $(uname -s) – Windows: $RELEASES/latest" ;;
esac
