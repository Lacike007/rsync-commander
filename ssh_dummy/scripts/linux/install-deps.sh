#!/bin/sh
# Nainštaluje, čo Rsync Commander na Linuxe potrebuje (Debian, Ubuntu, KDE neon – apt).
#   ./scripts/linux/install-deps.sh            čo treba na beh
#   ./scripts/linux/install-deps.sh --build    navyše, čo treba na zostavenie a testy (okrem Swiftu, pozri nižšie)
#   ./scripts/linux/install-deps.sh --gui      navyše, čo treba pre okno v Qt (PySide6), dialóg na heslo a úložisko hesiel
#   ./scripts/linux/install-deps.sh --all      všetko naraz (beh + okno + zostavenie)
#   ./scripts/linux/install-deps.sh --check    nič neinštaluje, len vypíše, čo chýba (dá sa spojiť s ostatnými)
#   --yes                                      nepýta sa na potvrdenie (pre skripty a CI)
set -eu

BUILD=0; GUI=0; CHECK=0; YES=0
for arg in "$@"; do
    case "$arg" in
        --build) BUILD=1 ;;
        --gui) GUI=1 ;;
        --all) BUILD=1; GUI=1 ;;
        --check) CHECK=1 ;;
        --yes) YES=1 ;;
        *) echo "Neznámy prepínač: $arg" >&2; exit 2 ;;
    esac
done

command -v apt-get > /dev/null || { echo "Tento skript vie len apt (Debian, Ubuntu, KDE neon)." >&2; exit 1; }

# Beh: jadro appky a nástroje, ktoré volá.
#   rsync, openssh-client   prenosy a servery
#   libarchive-tools        bsdtar: archívy zip, tar.*, 7z, rar, cab, lha, cpio, deb, rpm ako priečinky
#   p7zip-full              7z: archívy arj a záloha, keď bsdtar archív neprečíta
RUNTIME="rsync openssh-client libarchive-tools p7zip-full"
# Zostavenie a testy: knižnice, ktoré potrebuje Swift, a nástroje testov (zsh, zip, bzip2, python3 a python3-venv pre rscc a jeho Textual).
BUILD_PACKAGES="zsh zip bzip2 git python3 python3-venv binutils libc6-dev libgcc-13-dev libstdc++-13-dev libcurl4-openssl-dev libxml2-dev libsqlite3-dev libncurses-dev libpython3-dev libz3-dev zlib1g-dev pkg-config tzdata unzip gnupg2"

# Okno: Qt pre Python, ksshaskpass (dialóg ssh na heslo v KDE), secret-tool (heslá v KWallet / GNOME Keyring),
# libheif-examples (fotky HEIC v rýchlych akciách), poppler-utils (spájanie PDF).
GUI_PACKAGES="python3-pyside6.qtcore python3-pyside6.qtgui python3-pyside6.qtwidgets python3-cryptography ksshaskpass libsecret-tools libheif-examples poppler-utils"

PACKAGES="$RUNTIME"
[ "$GUI" = 1 ] && PACKAGES="$PACKAGES $GUI_PACKAGES"
[ "$BUILD" = 1 ] && PACKAGES="$PACKAGES $BUILD_PACKAGES"

MISSING=""
for package in $PACKAGES; do
    dpkg -s "$package" > /dev/null 2>&1 || MISSING="$MISSING $package"
done

if [ -z "$MISSING" ]; then
    echo "Balíky: všetko potrebné je nainštalované."
else
    echo "Chýbajúce balíky:$MISSING"
    if [ "$CHECK" = 0 ]; then
        SUDO=""; [ "$(id -u)" = 0 ] || SUDO="sudo"
        if [ "$YES" = 0 ]; then
            printf "Nainštalovať cez apt? [a/N] "
            read -r answer
            case "$answer" in a|A|y|Y) ;; *) echo "Nič som neinštaloval."; exit 0 ;; esac
        fi
        # Plná cesta: na KDE neon je pred ním v ceste obal /usr/sbin/apt-get, a pravidlo sudo
        # povolené len pre /usr/bin/apt-get by sa naň nevzťahovalo.
        APT=apt-get; [ -x /usr/bin/apt-get ] && APT=/usr/bin/apt-get
        $SUDO "$APT" update -qq
        # shellcheck disable=SC2086
        $SUDO "$APT" install -y -qq $MISSING
    fi
fi

if [ "$BUILD" = 1 ] && ! command -v swift > /dev/null && [ ! -x "$HOME/.local/share/swiftly/bin/swift" ]; then
    cat <<'NOTE'

Swift v apt nie je. Možnosti:
  1. Nainštalovať ho do domovského priečinka (bez sudo):  ./scripts/linux/install-swift.sh
     a potom zostaviť:  ./scripts/linux/build.sh
  2. Nič neinštalovať: hotový program pre Linux zostavuje GitHub Actions (artefakt „rsynccommander-linux“
     pri každom behu testov) a dá sa zostaviť aj v Dockeri:  ./scripts/linux/build.sh --docker
NOTE
fi
