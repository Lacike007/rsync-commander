#!/bin/sh
# Nainštaluje Swift do domovského priečinka oficiálnym inštalátorom swiftly (https://www.swift.org/install/linux/).
# Netreba sudo; knižnice, ktoré Swift potrebuje zo systému, dodá ./scripts/linux/install-deps.sh --build.
set -eu
if [ -x "$HOME/.local/share/swiftly/bin/swift" ] || command -v swift > /dev/null; then
    echo "Swift už je nainštalovaný."
    exit 0
fi
# Pevná verzia swiftly a kontrolný súčet archívu (stiahnutý z download.swift.org 2026-12-10).
# Novšia verzia: https://github.com/swiftlang/swiftly/releases – zmeniť SWIFTLY_VERSION a oba súčty
# (sha256sum swiftly-<verzia>-<arch>.tar.gz z https://download.swift.org/swiftly/linux/).
SWIFTLY_VERSION=1.2.0
ARCH="$(uname -m)"
case "$ARCH" in
    x86_64)  SWIFTLY_SHA256=0b26b568811404374c7d7f07276b6aad4145db5d1893a45f307de6a94ca8d9c3 ;;
    aarch64) SWIFTLY_SHA256=590d855e03807791f1b84aab77471bf7e31f9e3b22151972526077da296ecf96 ;;
    *) echo "swiftly pre architektúru $ARCH nie je – pozri https://www.swift.org/install/linux/" >&2; exit 1 ;;
esac
ARCHIVE="swiftly-$SWIFTLY_VERSION-$ARCH.tar.gz"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
curl -fsSLO "https://download.swift.org/swiftly/linux/$ARCHIVE"
echo "$SWIFTLY_SHA256  $ARCHIVE" | sha256sum -c - > /dev/null || {
    echo "Kontrolný súčet $ARCHIVE nesedí – inštalácia zastavená. / Checksum mismatch, aborting." >&2
    exit 1
}
tar zxf "$ARCHIVE"
# Odvodeniny Ubuntu (KDE neon, Mint, Pop!_OS…) swiftly podľa mena nepozná – povieme mu, z čoho vychádzajú.
PLATFORM=""
. /etc/os-release
case "${ID:-}" in
    ubuntu|debian|fedora|rhel|amzn) ;;
    *)
        case "${UBUNTU_CODENAME:-}" in
            noble) PLATFORM="ubuntu24.04" ;;
            jammy) PLATFORM="ubuntu22.04" ;;
            focal) PLATFORM="ubuntu20.04" ;;
        esac ;;
esac
if [ -n "$PLATFORM" ]; then
    ./swiftly init --assume-yes --quiet-shell-followup --platform "$PLATFORM"
else
    ./swiftly init --assume-yes --quiet-shell-followup
fi
echo
echo "Hotovo. V novom termináli je príkaz swift dostupný; v tomto ho sprístupní:"
echo "  . \"\${SWIFTLY_HOME_DIR:-\$HOME/.local/share/swiftly}/env.sh\""
