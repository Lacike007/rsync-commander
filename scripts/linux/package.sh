#!/bin/sh
# Zabalí Rsync Commander pre Linux na inštaláciu na inom počítači. Výsledok je v dist/:
#   rsync-commander-cli_<verzia>_<arch>.deb         jadro + príkaz rscc bez Qt (Debian, Ubuntu…, aj servery)
#   rsync-commander_<verzia>_all.deb                okno (Qt); závisí od rsync-commander-cli
#   rsync-commander-<verzia>-linux-<arch>.tar.gz    pre ostatné distribúcie: rozbaliť a spustiť ./install.sh (bez sudo)
#   SHA256SUMS                                   kontrolné súčty oboch súborov
# Predtým: ./scripts/linux/build.sh (jadro). Balík .deb sa vyrobí, len ak je v systéme dpkg-deb.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ENGINE="$ROOT/build/linux/rsynccommander"
[ -x "$ENGINE" ] || { echo "Najprv zostavte jadro: ./scripts/linux/build.sh" >&2; exit 1; }
VERSION="$(sed -n 's/^VERSION = "\(.*\)"$/\1/p' "$ROOT/linux/rsync_commander.py")"
[ -n "$VERSION" ] || { echo "V linux/rsync_commander.py sa nenašla verzia." >&2; exit 1; }
MACHINE="$(uname -m)"
case "$MACHINE" in x86_64) DEB_ARCH=amd64 ;; aarch64) DEB_ARCH=arm64 ;; *) DEB_ARCH="$MACHINE" ;; esac
DIST="$ROOT/dist"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$DIST"
# Jadro je zostavené s --static-swift-stdlib: obsahuje knižnicu Swiftu, Foundation a ICU. Ich licencie
# (tie isté texty ako vo Windows balíku) idú do .deb aj do tar.gz.
LICENSES="$ROOT/packaging/windows/licenses"
ENGINE_LICENSES="Swift-Apache-2.0-with-Runtime-Library-Exception.txt ICU-Unicode-3.0.txt"
for text in $ENGINE_LICENSES; do
    [ -f "$LICENSES/$text" ] || { echo "Chýba licencia $LICENSES/$text" >&2; exit 1; }
done
# Pevné verzie PySide6 a spol. pre ./install.sh --venv (pozri packaging/linux/requirements.in).
VENV_REQUIREMENTS="$ROOT/packaging/linux/requirements.txt"
[ -f "$VENV_REQUIREMENTS" ] || { echo "Chýba $VENV_REQUIREMENTS" >&2; exit 1; }

# Textual pre dvojpanelové rozhranie rscc (čistý Python, pevné verzie) – stiahne sa raz do build/tui-vendor.
"$ROOT/scripts/tui-vendor.sh"
VENDOR="$ROOT/build/tui-vendor"
MANPAGE="$ROOT/docs/rscc.1"
[ -f "$MANPAGE" ] || { echo "Chýba $MANPAGE (man stránka príkazu rscc)" >&2; exit 1; }

# Súbory appky. Terminálová časť (balík rsync-commander-cli, bez Qt – aj pre servery): jadro, príkaz rscc a preklady.
payload_cli() {
    mkdir -p "$1"
    install -m 755 "$ENGINE" "$1/rsynccommander"
    install -m 644 "$ROOT/linux/rscc.py" "$1/rscc.py"
    install -m 644 "$ROOT/linux/rscc_tui.py" "$1/rscc_tui.py"
    install -m 644 "$ROOT/linux/rsc_devices.py" "$1/rsc_devices.py"
    install -m 644 "$ROOT/linux/rsc_shred.py" "$1/rsc_shred.py"
    install -m 644 "$ROOT/linux/rsc_trash.py" "$1/rsc_trash.py"
    install -m 644 "$ROOT/linux/rsc_wipe.py" "$1/rsc_wipe.py"
    install -m 644 "$ROOT/linux/rsc_label.py" "$1/rsc_label.py"
    install -m 644 "$ROOT/linux/rsc_backup.py" "$1/rsc_backup.py"
    install -m 644 "$ROOT/linux/rsc_paths.py" "$1/rsc_paths.py"
    install -m 644 "$ROOT/linux/rsc_info.py" "$1/rsc_info.py"
    install -m 644 "$ROOT/linux/rsc_mkv.py" "$1/rsc_mkv.py"
    install -m 644 "$ROOT/linux/rsc_toolupdates.py" "$1/rsc_toolupdates.py"
    install -m 644 "$ROOT/linux/rsc_pdf.py" "$1/rsc_pdf.py"
    install -m 644 "$ROOT/linux/rsc_translate.py" "$1/rsc_translate.py"
    install -m 644 "$ROOT/linux/rsc_cloud.py" "$1/rsc_cloud.py"
    install -m 644 "$ROOT/linux/rsc_cloudui.py" "$1/rsc_cloudui.py"
    install -m 644 "$ROOT/linux/rsc_translate_media.py" "$1/rsc_translate_media.py"
    install -m 644 "$ROOT/linux/rsc_transcribe.py" "$1/rsc_transcribe.py"
    install -m 644 "$ROOT/linux/rsc_cast.py" "$1/rsc_cast.py"
    install -m 644 "$ROOT/linux/rscc_mcp.py" "$1/rscc_mcp.py"
    install -m 644 "$ROOT/linux/l10n.json" "$1/l10n.json"
    install -m 644 "$ROOT/linux/tips.json" "$1/tips.json"
    install -m 644 "$ROOT/linux/rsc_tips.py" "$1/rsc_tips.py"
    install -m 644 "$ROOT/linux/features.json" "$1/features.json"
    install -m 644 "$ROOT/linux/rsc_features.py" "$1/rsc_features.py"
    mkdir -p "$1/vendor"
    (cd "$VENDOR" && tar -cf - --exclude .stamp --exclude __pycache__ .) | (cd "$1/vendor" && tar -xf -)
}
# Okno (balík rsync-commander): okno a obrázky ikon obľúbených.
payload_gui() {
    mkdir -p "$1/emoji"
    install -m 644 "$ROOT/linux/rsync_commander.py" "$1/rsync_commander.py"
    install -m 644 "$ROOT"/Resources/Emoji/*.png "$1/emoji/"
    install -m 644 "$ROOT/Resources/Emoji/LICENSE" "$1/emoji/LICENSE"
}
payload() { payload_cli "$1"; payload_gui "$1"; }

# Popis pre Discover / GNOME Softvér (AppStream): názov, autor, licencia, ikona.
# Zoznam vydaní ostane, ako je; chýba v ňom táto verzia (zostavenie pred set-version.sh), pridá sa navrch.
metainfo() {
    if grep -q "<release version=\"$VERSION\"" "$ROOT/linux/rsync-commander.metainfo.xml"; then
        cat "$ROOT/linux/rsync-commander.metainfo.xml"
    else
        awk -v line="    <release version=\"$VERSION\" date=\"$(date +%F)\"/>" \
            '!done && /<release version=/ { print line; done = 1 } { print }' "$ROOT/linux/rsync-commander.metainfo.xml"
    fi
}

desktop_entry() {
    cat <<ENTRY
[Desktop Entry]
Type=Application
Name=Rsync Commander
GenericName=File Manager
GenericName[sk]=Správca súborov
Comment=Two-pane file manager over rsync
Comment[sk]=Dvojpanelový správca súborov nad rsyncom
Exec=$1
Icon=rsync-commander
Terminal=false
Categories=Utility;System;FileTools;FileManager;Qt;
Keywords=rsync;ssh;copy;backup;sync;
StartupWMClass=rsync-commander
ENTRY
}

# --- tar.gz s vlastným inštalátorom ---------------------------------------------------------------
NAME="rsync-commander-$VERSION-linux-$MACHINE"
TREE="$WORK/$NAME"
payload "$TREE/lib"
install -m 644 "$ROOT/docs/icon.png" "$TREE/rsync-commander.png"
install -m 644 "$ROOT/LICENSE" "$TREE/LICENSE"
mkdir -p "$TREE/licenses"
for text in $ENGINE_LICENSES; do install -m 644 "$LICENSES/$text" "$TREE/licenses/$text"; done
install -m 644 "$VENV_REQUIREMENTS" "$TREE/requirements.txt"
install -m 644 "$MANPAGE" "$TREE/rscc.1"
cat > "$TREE/install.sh" <<'INSTALLER'
#!/bin/sh
# Nainštaluje Rsync Commander do domovského priečinka (bez sudo):
#   ~/.local/lib/rsync-commander/   jadro, okno, príkaz rscc a ikony
#   ~/.local/bin/rsync-commander    spúšťač okna
#   ~/.local/bin/rscc               Rsync Commander v termináli (aj ako rsync-commander-cli)
#   položka v menu aplikácií a ikona
#   ./install.sh --cli         len terminálová verzia rscc (bez okna a bez Qt – napr. na server)
#   ./install.sh --venv        PySide6 si stiahne do vlastného priečinka (keď ho distribúcia nemá v balíkoch)
#   ./install.sh --uninstall   všetko odstráni (nastavenia a obľúbené ostanú)
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
LIB="$HOME/.local/lib/rsync-commander"
BIN="$HOME/.local/bin/rsync-commander"
RSCC="$HOME/.local/bin/rscc"
RSCC_LONG="$HOME/.local/bin/rsync-commander-cli"
MAN="$HOME/.local/share/man/man1/rscc.1"
DESKTOP="$HOME/.local/share/applications/rsync-commander.desktop"
ICON="$HOME/.local/share/icons/hicolor/512x512/apps/rsync-commander.png"

if [ "${1:-}" = "--uninstall" ]; then
    rm -rf "$LIB"
    rm -f "$BIN" "$RSCC" "$RSCC_LONG" "$MAN" "$HOME/.local/share/man/man1/rsync-commander-cli.1"
    rm -f "$DESKTOP" "$ICON" "$HOME/.local/share/metainfo/io.github.lacike007.rsynccommander.metainfo.xml"
    AUTOSTART="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/rsync-commander.desktop"   # „Spúšťať po prihlásení“ tejto inštalácie
    if [ -f "$AUTOSTART" ] && grep -qF "$BIN" "$AUTOSTART"; then rm -f "$AUTOSTART"; fi
    command -v update-desktop-database > /dev/null && update-desktop-database -q "$HOME/.local/share/applications" || true
    echo "Odstránené / Removed. Nastavenia: ~/.config/rsync-commander, logy: ~/.local/state/rsynccommander."
    exit 0
fi

# Staršia inštalácia pod pôvodným menom (verzie 2.5 a 2.6) – nastavenia si appka prevezme sama.
rm -rf "$HOME/.local/lib/rs-commander"
rm -f "$HOME/.local/bin/rs-commander" "$HOME/.local/share/applications/rs-commander.desktop" \
      "$HOME/.local/share/icons/hicolor/512x512/apps/rs-commander.png" \
      "$HOME/.local/share/metainfo/io.github.lacike007.rscommander.metainfo.xml"

command -v python3 > /dev/null || { echo "Chýba python3 / python3 is missing." >&2; exit 1; }
"$HERE/lib/rsynccommander" --path-selftest > /dev/null 2>&1 || {
    echo "Jadro sa na tomto systéme nespustí (treba x86_64/arm64 ako pri zabalení, glibc 2.38+ a libcurl)." >&2
    echo "The engine does not run on this system (needs the packaged architecture, glibc 2.38+ and libcurl)." >&2
    exit 1
}

# Terminálová časť: jadro, rscc a jeho man stránka. Inštaluje sa vždy, s --cli len ona.
install_cli() {
    mkdir -p "$LIB/licenses" "$(dirname "$RSCC")" "$(dirname "$MAN")"
    install -m 755 "$HERE/lib/rsynccommander" "$LIB/rsynccommander"
    install -m 644 "$HERE/lib/rscc.py" "$LIB/rscc.py"
    install -m 644 "$HERE/lib/rscc_tui.py" "$LIB/rscc_tui.py"
    install -m 644 "$HERE/lib/rsc_devices.py" "$LIB/rsc_devices.py"
    install -m 644 "$HERE/lib/rsc_shred.py" "$LIB/rsc_shred.py"
    install -m 644 "$HERE/lib/rsc_trash.py" "$LIB/rsc_trash.py"
    install -m 644 "$HERE/lib/rsc_wipe.py" "$LIB/rsc_wipe.py"
    install -m 644 "$HERE/lib/rsc_label.py" "$LIB/rsc_label.py"
    install -m 644 "$HERE/lib/rsc_backup.py" "$LIB/rsc_backup.py"
    install -m 644 "$HERE/lib/rsc_paths.py" "$LIB/rsc_paths.py"
    install -m 644 "$HERE/lib/rsc_info.py" "$LIB/rsc_info.py"
    install -m 644 "$HERE/lib/rsc_mkv.py" "$LIB/rsc_mkv.py"
    install -m 644 "$HERE/lib/rsc_toolupdates.py" "$LIB/rsc_toolupdates.py"
    install -m 644 "$HERE/lib/rsc_pdf.py" "$LIB/rsc_pdf.py"
    install -m 644 "$HERE/lib/rsc_translate.py" "$LIB/rsc_translate.py"
    install -m 644 "$HERE/lib/rsc_cloud.py" "$LIB/rsc_cloud.py"
    install -m 644 "$HERE/lib/rsc_cloudui.py" "$LIB/rsc_cloudui.py"
    install -m 644 "$HERE/lib/rsc_translate_media.py" "$LIB/rsc_translate_media.py"
    install -m 644 "$HERE/lib/rsc_transcribe.py" "$LIB/rsc_transcribe.py"
    install -m 644 "$HERE/lib/rsc_cast.py" "$LIB/rsc_cast.py"
    install -m 644 "$HERE/lib/rscc_mcp.py" "$LIB/rscc_mcp.py"
    install -m 644 "$HERE/lib/l10n.json" "$LIB/l10n.json"
    install -m 644 "$HERE/lib/tips.json" "$LIB/tips.json"
    install -m 644 "$HERE/lib/rsc_tips.py" "$LIB/rsc_tips.py"
    install -m 644 "$HERE/lib/features.json" "$LIB/features.json"
    install -m 644 "$HERE/lib/rsc_features.py" "$LIB/rsc_features.py"
    rm -rf "$LIB/vendor"
    cp -R "$HERE/lib/vendor" "$LIB/vendor"
    install -m 644 "$HERE/LICENSE" "$LIB/LICENSE"
    install -m 644 "$HERE"/licenses/* "$LIB/licenses/"
    for launcher in "$RSCC" "$RSCC_LONG"; do
        printf '#!/bin/sh\nexec python3 "%s/rscc.py" "$@"\n' "$LIB" > "$launcher"
        chmod 755 "$launcher"
    done
    install -m 644 "$HERE/rscc.1" "$MAN"
    ln -sf rscc.1 "$(dirname "$MAN")/rsync-commander-cli.1"
}
if [ "${1:-}" = "--cli" ]; then
    install_cli
    for tool in rsync ssh; do
        command -v "$tool" > /dev/null || echo "Upozornenie / Warning: chýba $tool – nainštalujte ho z balíkov distribúcie."
    done
    echo "Nainštalované / Installed: $RSCC (= $RSCC_LONG), návod / manual: man rscc"
    case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "Poznámka / Note: ~/.local/bin nie je v PATH / is not in PATH." ;; esac
    exit 0
fi

PYTHON=python3
if [ "${1:-}" = "--venv" ]; then
    mkdir -p "$LIB"
    python3 -m venv "$LIB/venv"
    # Presné verzie s kontrolnými súčtami (PySide6 6.5+ s tým, s čím bolo okno vyskúšané).
    "$LIB/venv/bin/pip" install --quiet --require-hashes -r "$HERE/requirements.txt"
    PYTHON="$LIB/venv/bin/python3"
elif [ -x "$LIB/venv/bin/python3" ]; then
    PYTHON="$LIB/venv/bin/python3"
fi
"$PYTHON" -c "import PySide6.QtWidgets" 2> /dev/null || {
    cat >&2 <<'HELP'
Chýba PySide6 (Qt pre Python). Nainštalujte ho z balíkov distribúcie, napr.:
PySide6 (Qt for Python) is missing. Install it from your distribution, e.g.:
  Debian/Ubuntu:  sudo apt install python3-pyside6.qtwidgets python3-pyside6.qtgui python3-pyside6.qtcore python3-cryptography
  Fedora:         sudo dnf install python3-pyside6 python3-cryptography
  Arch:           sudo pacman -S pyside6 python-cryptography
  openSUSE:       sudo zypper install python3-pyside6 python3-cryptography
alebo spustite / or run:  ./install.sh --venv   (stiahne PySide6 cez pip do ~/.local/lib/rsync-commander/venv)
HELP
    exit 1
}
for tool in rsync ssh; do
    command -v "$tool" > /dev/null || echo "Upozornenie / Warning: chýba $tool – nainštalujte ho z balíkov distribúcie."
done
for tool in bsdtar secret-tool; do
    command -v "$tool" > /dev/null || echo "Poznámka / Note: bez $tool budú niektoré funkcie obmedzené (pozri Pomocník → Pomocné nástroje)."
done

# Odporúčané pomocné nástroje: ponúkne ich doinštalovať (len pri inštalácii z terminálu, so súhlasom).
# bsdtar = archívy, secret-tool = heslá v peňaženke, 7z = archívy 7z, heif-convert = fotky HEIC, pdfunite = spájanie PDF,
# tesseract = rýchla akcia Rozpoznať text (OCR).
if [ -t 0 ] && [ "${RSC_NO_TOOLS:-}" != 1 ]; then
    MANAGER="" MISSING=""
    if command -v apt-get > /dev/null; then MANAGER="sudo apt-get install -y"
    elif command -v dnf > /dev/null; then MANAGER="sudo dnf install -y"
    elif command -v pacman > /dev/null; then MANAGER="sudo pacman -S --needed"
    elif command -v zypper > /dev/null; then MANAGER="sudo zypper install"
    fi
    # nástroj:apt:dnf:pacman:zypper (mená balíkov pre zypper ako v scripts/get.sh)
    for pair in bsdtar:libarchive-tools:bsdtar:libarchive:bsdtar secret-tool:libsecret-tools:libsecret:libsecret:libsecret-tools \
                7z:7zip:p7zip-plugins:7zip:7zip heif-convert:libheif-examples:libheif-tools:libheif:libheif1 \
                pdfunite:poppler-utils:poppler-utils:poppler:poppler-tools tesseract:tesseract-ocr:tesseract:tesseract:tesseract-ocr; do
        tool="${pair%%:*}"; rest="${pair#*:}"; apt_pkg="${rest%%:*}"; rest="${rest#*:}"; dnf_pkg="${rest%%:*}"
        rest="${rest#*:}"; pacman_pkg="${rest%%:*}"; zypper_pkg="${rest#*:}"
        command -v "$tool" > /dev/null && continue
        case "$MANAGER" in
            *apt-get*) MISSING="$MISSING $apt_pkg" ;; *dnf*) MISSING="$MISSING $dnf_pkg" ;;
            *pacman*) MISSING="$MISSING $pacman_pkg" ;; *zypper*) MISSING="$MISSING $zypper_pkg" ;;
        esac
    done
    if [ -n "$MANAGER" ] && [ -n "$MISSING" ]; then
        echo "Odporúčané pomocné nástroje chýbajú / Recommended helper tools are missing:$MISSING"
        printf "Doinštalovať ich teraz? / Install them now? [a/y/N] "
        read -r answer || answer=""
        case "$answer" in a|A|y|Y|ano|áno|yes) $MANAGER $MISSING || echo "Nepodarilo sa – spustite neskôr: $MANAGER$MISSING" ;; esac
    fi
fi

install_cli
mkdir -p "$LIB/emoji" "$(dirname "$BIN")" "$(dirname "$DESKTOP")" "$(dirname "$ICON")"
install -m 644 "$HERE/lib/rsync_commander.py" "$LIB/rsync_commander.py"
install -m 644 "$HERE"/lib/emoji/* "$LIB/emoji/"
install -m 644 "$HERE/rsync-commander.png" "$ICON"
mkdir -p "$HOME/.local/share/metainfo"
install -m 644 "$HERE/rsync-commander.metainfo.xml" "$HOME/.local/share/metainfo/io.github.lacike007.rsynccommander.metainfo.xml"
cat > "$BIN" <<LAUNCHER
#!/bin/sh
RSYNCCOMMANDER_ENGINE="$LIB/rsynccommander" exec "$PYTHON" "$LIB/rsync_commander.py" "\$@"
LAUNCHER
chmod 755 "$BIN"
sed "s|^Exec=.*|Exec=\"$BIN\"|" "$HERE/rsync-commander.desktop" > "$DESKTOP"
command -v update-desktop-database > /dev/null && update-desktop-database -q "$HOME/.local/share/applications" || true
command -v gtk-update-icon-cache > /dev/null && gtk-update-icon-cache -q -t "$HOME/.local/share/icons/hicolor" 2> /dev/null || true
echo "Nainštalované / Installed: $BIN (v menu aplikácií ako Rsync Commander)"
echo "V termináli / In the terminal: rscc (man rscc)"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "Poznámka: ~/.local/bin nie je v PATH – spúšťajte z menu alebo celou cestou." ;; esac
INSTALLER
chmod 755 "$TREE/install.sh"
desktop_entry rsync-commander > "$TREE/rsync-commander.desktop"
metainfo > "$TREE/rsync-commander.metainfo.xml"
cat > "$TREE/README.txt" <<TEXT
Rsync Commander $VERSION pre Linux ($MACHINE)

Inštalácia (bez sudo, do ~/.local):   ./install.sh
Len terminál (rscc, bez Qt, server):  ./install.sh --cli
Keď distribúcia nemá PySide6:         ./install.sh --venv
Odinštalovanie:                       ./install.sh --uninstall

Treba: python3, PySide6 (Qt pre Python; pre --cli netreba), rsync, ssh, glibc 2.38 alebo novší (Ubuntu 24.04+, Debian 13+, Fedora 39+).
Odporúčané: bsdtar (archívy), 7z, secret-tool (heslá v peňaženke), gio/gvfs (disky SMB, NFS).
Licencie: LICENSE (MIT); jadro obsahuje knižnicu Swiftu a ICU – texty v priečinku licenses;
Textual a jeho závislosti (lib/vendor, rozhranie rscc) – MIT, Pygments BSD-2-Clause, typing_extensions PSF-2.0,
texty v lib/vendor/*.dist-info.

Install (no sudo, into ~/.local):     ./install.sh
Terminal only (rscc, no Qt, server):  ./install.sh --cli
If your distribution lacks PySide6:   ./install.sh --venv
Uninstall:                            ./install.sh --uninstall
Licenses: LICENSE (MIT); the engine contains the Swift runtime/Foundation and ICU – see the licenses folder;
Textual and its dependencies (lib/vendor, the rscc interface) – MIT, Pygments BSD-2-Clause, typing_extensions
PSF-2.0, texts in lib/vendor/*.dist-info.
TEXT
chmod -R u=rwX,go=rX "$TREE"
tar -C "$WORK" -czf "$DIST/$NAME.tar.gz" --owner=0 --group=0 "$NAME"
echo "Vytvorené: dist/$NAME.tar.gz"

# --- prenosné verzie: bežia priamo z rozbaleného priečinka (aj z USB kľúča), dáta v ./data ------------------------------
#   …-portable.tar.gz       okno aj rscc (okno potrebuje PySide6 z distribúcie)
#   …-cli-portable.tar.gz   len rscc (príkazy aj dvojpanelové rozhranie) a jadro – menšie, stačí python3, rsync a ssh
portable_tree() {  # meno priečinka, gui|cli
    PNAME="$1"
    PTREE="$WORK/$PNAME"
    if [ "$2" = gui ]; then payload "$PTREE/lib"; else payload_cli "$PTREE/lib"; fi
    install -m 644 "$ROOT/packaging/portable.txt" "$PTREE/portable.txt"
    install -m 644 "$ROOT/LICENSE" "$PTREE/LICENSE"
    mkdir -p "$PTREE/licenses"
    for text in $ENGINE_LICENSES; do install -m 644 "$LICENSES/$text" "$PTREE/licenses/$text"; done
    install -m 644 "$MANPAGE" "$PTREE/rscc.1"
    cat > "$PTREE/rscc" <<'LAUNCHER'
#!/bin/sh
# Rsync Commander v termináli – prenosná verzia (stačí python3, rsync a ssh).
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 "$DIR/lib/rscc.py" "$@"
LAUNCHER
    if [ "$2" = gui ]; then
        install -m 644 "$ROOT/docs/icon.png" "$PTREE/rsync-commander.png"
        install -m 644 "$VENV_REQUIREMENTS" "$PTREE/requirements.txt"
        cat > "$PTREE/rsync-commander" <<'LAUNCHER'
#!/bin/sh
# Rsync Commander – prenosná verzia: okno priamo z tohto priečinka (nastavenia a logy v ./data, nič v profile).
# Treba python3 s PySide6 a cryptography (balíky distribúcie, pozri README.txt), rsync a ssh.
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 "$DIR/lib/rsync_commander.py" "$@"
LAUNCHER
        cat > "$PTREE/README.txt" <<'TEXT'
Rsync Commander – portable version for Linux (x86_64)

Runs straight from this folder, also from a USB stick; settings, favorites and logs stay in ./data (see portable.txt).
  ./rsync-commander     the window (needs python3 with PySide6 and cryptography, rsync, ssh)
  ./rscc                in the terminal, also two panes: ./rscc ui (python3, rsync, ssh)
On a FAT32 stick (no "executable" flag): sh ./rsync-commander  or  sh ./rscc
Debian/Ubuntu:  sudo apt install python3-pyside6.qtwidgets python3-pyside6.qtgui python3-pyside6.qtcore python3-cryptography rsync openssh-client
Fedora:         sudo dnf install python3-pyside6 python3-cryptography rsync openssh-clients
Arch:           sudo pacman -S pyside6 python-cryptography rsync openssh
Terminal only, smaller: rsync-commander-<version>-linux-x86_64-cli-portable.tar.gz
Licenses: LICENSE (MIT); the engine contains the Swift runtime/Foundation and ICU – see the licenses folder;
Textual and its dependencies (lib/vendor) – MIT, Pygments BSD-2-Clause, typing_extensions PSF-2.0.
TEXT
    else
        cat > "$PTREE/README.txt" <<'TEXT'
Rsync Commander – portable terminal version for Linux (x86_64)

rscc straight from this folder, also from a USB stick; settings, favorites and logs stay in ./data (see portable.txt).
  ./rscc copy|move|mirror|verify|compare|sum …    commands for scripts and cron (./rscc --help)
  ./rscc ui                                       two panes like Midnight Commander, also over ssh
Needs python3, rsync and ssh (no Qt). On a FAT32 stick (no "executable" flag): sh ./rscc
The window: rsync-commander-<version>-linux-x86_64-portable.tar.gz
Licenses: LICENSE (MIT); the engine contains the Swift runtime/Foundation and ICU – see the licenses folder;
Textual and its dependencies (lib/vendor) – MIT, Pygments BSD-2-Clause, typing_extensions PSF-2.0.
TEXT
    fi
    chmod -R u=rwX,go=rX "$PTREE"
    chmod 755 "$PTREE/rscc"
    if [ "$2" = gui ]; then chmod 755 "$PTREE/rsync-commander"; fi
    # Skúška: rscc z prenosného priečinka zapíše obľúbené do ./data/config, skopíruje súbor cez jadro (log v ./data/logs)
    # a v domove (~/.config, ~/.cache …) nenechá nič.
    CHECK_HOME="$(mktemp -d)"
    # Ako v prihlásenej relácii: pomocný skript pre heslá ssh ide do súkromného priečinka behu ($XDG_RUNTIME_DIR). Bez relácie
    # (ssh, CI) by išiel do ~/.local/share/rsync-commander/run – to opisuje portable.txt.
    CHECK_RUN="$(mktemp -d)"
    chmod 700 "$CHECK_RUN"
    cp -a "$PTREE" "$CHECK_HOME/app"
    if ! HOME="$CHECK_HOME" XDG_RUNTIME_DIR="$CHECK_RUN" XDG_CONFIG_HOME= XDG_DATA_HOME= XDG_CACHE_HOME= XDG_STATE_HOME= "$CHECK_HOME/app/rscc" fav add "$CHECK_HOME/app" --name "package check" > /dev/null \
       || ! HOME="$CHECK_HOME" XDG_RUNTIME_DIR="$CHECK_RUN" XDG_CONFIG_HOME= XDG_DATA_HOME= XDG_CACHE_HOME= XDG_STATE_HOME= RSYNCCOMMANDER_ENGINE= "$CHECK_HOME/app/rscc" copy "$CHECK_HOME/app/LICENSE" "$CHECK_HOME/app/data/copy-check" > /dev/null \
       || [ ! -f "$CHECK_HOME/app/data/config/rsync-commander.ini" ] || [ -z "$(ls "$CHECK_HOME/app/data/logs" 2> /dev/null)" ] \
       || [ -n "$(find "$CHECK_HOME" -mindepth 1 -maxdepth 1 ! -name app)" ]; then
        echo "Prenosná verzia ($2) nezapísala nastavenia a logy do ./data, nekopírovala alebo zapísala do domova." >&2
        rm -rf "$CHECK_HOME" "$CHECK_RUN"
        exit 1
    fi
    rm -rf "$CHECK_HOME" "$CHECK_RUN"
    tar -C "$WORK" -czf "$DIST/$PNAME.tar.gz" --owner=0 --group=0 "$PNAME"
    echo "Vytvorené: dist/$PNAME.tar.gz"
}
portable_tree "rsync-commander-$VERSION-linux-$MACHINE-portable" gui
portable_tree "rsync-commander-$VERSION-linux-$MACHINE-cli-portable" cli

# --- balík .deb -------------------------------------------------------------------------------------
if command -v dpkg-deb > /dev/null; then
    build_deb() {  # priečinok, meno súboru
        if command -v fakeroot > /dev/null; then
            fakeroot dpkg-deb --build "$1" "$DIST/$2" > /dev/null
        else
            dpkg-deb --root-owner-group --build "$1" "$DIST/$2" > /dev/null
        fi
        echo "Vytvorené: dist/$2"
    }

    # --- rsync-commander-cli: jadro + rscc, bez Qt (aj pre servery). Nesie aj zdroj apt repozitára, takže
    # aktualizácie chodia aj tam, kde okno nie je. Do verzie 3.0.1 boli tieto súbory v balíku rsync-commander
    # (preto Replaces/Breaks: apt najprv rozbalí tento balík, ten súbory prevezme, až potom nové okno).
    CLI="$WORK/deb-cli"
    payload_cli "$CLI/usr/lib/rsync-commander"
    mkdir -p "$CLI/etc/apt/sources.list.d" "$CLI/usr/share/keyrings" "$CLI/DEBIAN" "$CLI/usr/bin" \
             "$CLI/usr/share/man/man1" "$CLI/usr/share/doc/rsync-commander-cli"
    install -m 644 "$ROOT/linux/apt/rsync-commander.sources" "$CLI/etc/apt/sources.list.d/rsync-commander.sources"
    install -m 644 "$ROOT/linux/apt/rsync-commander.gpg" "$CLI/usr/share/keyrings/rsync-commander.gpg"
    echo /etc/apt/sources.list.d/rsync-commander.sources > "$CLI/DEBIAN/conffiles"
    printf '#!/bin/sh\nexec python3 /usr/lib/rsync-commander/rscc.py "$@"\n' > "$CLI/usr/bin/rscc"
    chmod 755 "$CLI/usr/bin/rscc"
    ln -s rscc "$CLI/usr/bin/rsync-commander-cli"
    gzip -9n < "$MANPAGE" > "$CLI/usr/share/man/man1/rscc.1.gz"
    ln -s rscc.1.gz "$CLI/usr/share/man/man1/rsync-commander-cli.1.gz"
    for text in $ENGINE_LICENSES; do install -m 644 "$LICENSES/$text" "$CLI/usr/share/doc/rsync-commander-cli/$text"; done
    {
        cat "$ROOT/LICENSE"
        cat <<COPYRIGHT

----------------------------------------------------------------------------------------------------
Third-party code in /usr/lib/rsync-commander/rsynccommander (statically linked with --static-swift-stdlib):

  Swift standard library, Foundation, Dispatch – Apache-2.0 with Runtime Library Exception
    /usr/share/doc/rsync-commander-cli/Swift-Apache-2.0-with-Runtime-Library-Exception.txt
    https://github.com/swiftlang
  ICU (inside Foundation) – Unicode License v3
    /usr/share/doc/rsync-commander-cli/ICU-Unicode-3.0.txt
    https://github.com/unicode-org/icu

Textual and its dependencies for the two-pane terminal interface of rscc (/usr/lib/rsync-commander/vendor/, pure Python):
  textual, rich, markdown-it-py, mdurl, mdit-py-plugins, linkify-it-py, uc-micro-py, platformdirs – MIT;
  Pygments – BSD-2-Clause; typing_extensions – PSF-2.0. Versions and licence texts: /usr/lib/rsync-commander/vendor/*.dist-info
  (pinned in packaging/tui/requirements.txt of the source repository).
COPYRIGHT
    } > "$CLI/usr/share/doc/rsync-commander-cli/copyright"
    # Balík sa vo verziách 2.5 a 2.6 volal inak a mal vlastný zdroj repozitára na adrese, ktorá už neexistuje.
    # Jeho zdroj a kľúč sa po inštalácii odstránia, inak by „apt update“ hlásil chybu.
    cat > "$CLI/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
set -e
if [ "$1" = "configure" ]; then
    rm -f /etc/apt/sources.list.d/rs-commander.sources /usr/share/keyrings/rs-commander.gpg
fi
# Zdroj repozitára odložený pri „apt remove“ (pozri postrm nižšie) sa pri opätovnej inštalácii vráti.
SAVED=/var/lib/rsync-commander/rsync-commander.sources
if [ "$1" = "configure" ] && [ -f "$SAVED" ]; then
    [ -e /etc/apt/sources.list.d/rsync-commander.sources ] || mv "$SAVED" /etc/apt/sources.list.d/rsync-commander.sources
    rm -f "$SAVED"
    rmdir /var/lib/rsync-commander 2> /dev/null || true
fi
exit 0
POSTINST
    # Po „apt remove“ by ostal zdroj repozitára (conffile – dpkg ho pri remove necháva), no kľúč
    # /usr/share/keyrings/rsync-commander.gpg je obyčajný súbor a zmizne – každý „apt update“ by potom hlásil
    # chybu. Preto postrm pri remove zdroj presunie do /var/lib/rsync-commander (nezmaže: dpkg zmazaný conffile
    # pri opätovnej inštalácii sám neobnoví a prišli by sme o aktualizácie aj o úpravy používateľa); postinst ho
    # vráti. Pri purge sa zmaže všetko (zdroj, odložená kópia aj kľúč, keby ostal).
    cat > "$CLI/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
set -e
SOURCES=/etc/apt/sources.list.d/rsync-commander.sources
case "$1" in
    remove)
        if [ -f "$SOURCES" ]; then
            mkdir -p /var/lib/rsync-commander
            mv "$SOURCES" /var/lib/rsync-commander/rsync-commander.sources
        fi
        ;;
    purge)
        rm -f "$SOURCES" /usr/share/keyrings/rsync-commander.gpg
        rm -rf /var/lib/rsync-commander
        ;;
esac
exit 0
POSTRM
    chmod 755 "$CLI/DEBIAN/postinst" "$CLI/DEBIAN/postrm"
    chmod -R u=rwX,go=rX "$CLI/usr" "$CLI/etc"
    SIZE="$(du -sk "$CLI/usr" | cut -f1)"
    cat > "$CLI/DEBIAN/control" <<CONTROL
Package: rsync-commander-cli
Version: $VERSION
Architecture: $DEB_ARCH
Maintainer: Lacike007 <noreply@users.noreply.github.com>
Installed-Size: $SIZE
Depends: python3 (>= 3.9), rsync, openssh-client, libc6 (>= 2.38), libcurl4t64 | libcurl4, libstdc++6
Recommends: libsecret-tools
Suggests: udisks2, exfatprogs, dosfstools, ntfs-3g, btrfs-progs, xfsprogs
Replaces: rsync-commander (<< 3.0.2~), rs-commander
Breaks: rsync-commander (<< 3.0.2~)
Conflicts: rs-commander
Section: utils
Priority: optional
Homepage: https://github.com/Lacike007/rsync-commander
Description: Rsync Commander in the terminal (rscc)
 The rscc command copies, moves, mirrors and verifies files with rsync,
 locally and over SSH, and checks the result with checksums – the same
 engine, favorites and saved servers as the Rsync Commander window, without
 Qt or a desktop, so it fits servers, cron jobs and scripts. Also installed
 as rsync-commander-cli.
CONTROL
    build_deb "$CLI" "rsync-commander-cli_${VERSION}_${DEB_ARCH}.deb"

    # --- rsync-commander: okno (Qt), závisí od rsync-commander-cli tej istej verzie ----------------------
    DEB="$WORK/deb"
    payload_gui "$DEB/usr/lib/rsync-commander"
    mkdir -p "$DEB/usr/share/metainfo" "$DEB/usr/bin" "$DEB/usr/share/applications" \
             "$DEB/usr/share/icons/hicolor/512x512/apps" "$DEB/usr/share/doc/rsync-commander" "$DEB/DEBIAN"
    metainfo > "$DEB/usr/share/metainfo/io.github.lacike007.rsynccommander.metainfo.xml"
    cat > "$DEB/usr/bin/rsync-commander" <<'LAUNCHER'
#!/bin/sh
RSYNCCOMMANDER_ENGINE=/usr/lib/rsync-commander/rsynccommander exec python3 /usr/lib/rsync-commander/rsync_commander.py "$@"
LAUNCHER
    chmod 755 "$DEB/usr/bin/rsync-commander"
    desktop_entry rsync-commander > "$DEB/usr/share/applications/rsync-commander.desktop"
    install -m 644 "$ROOT/docs/icon.png" "$DEB/usr/share/icons/hicolor/512x512/apps/rsync-commander.png"
    {
        cat "$ROOT/LICENSE"
        cat <<COPYRIGHT

----------------------------------------------------------------------------------------------------
The engine (/usr/lib/rsync-commander/rsynccommander) comes in the package rsync-commander-cli;
its third-party licences are in /usr/share/doc/rsync-commander-cli.

Fluent Emoji (/usr/lib/rsync-commander/emoji/*.png) – Microsoft, MIT
    /usr/lib/rsync-commander/emoji/LICENSE
    https://github.com/microsoft/fluentui-emoji
COPYRIGHT
    } > "$DEB/usr/share/doc/rsync-commander/copyright"
    chmod -R u=rwX,go=rX "$DEB/usr"
    SIZE="$(du -sk "$DEB/usr" | cut -f1)"
    cat > "$DEB/DEBIAN/control" <<CONTROL
Package: rsync-commander
Version: $VERSION
Architecture: all
Maintainer: Lacike007 <noreply@users.noreply.github.com>
Installed-Size: $SIZE
Depends: rsync-commander-cli (= $VERSION), python3, python3-pyside6.qtcore, python3-pyside6.qtgui, python3-pyside6.qtwidgets, python3-cryptography
Recommends: libarchive-tools, libsecret-tools, 7zip | p7zip-full, gvfs-backends, gvfs-fuse, libheif-examples, poppler-utils, udisks2, exfatprogs, dosfstools, ntfs-3g
Suggests: tesseract-ocr, tesseract-ocr-slk, ffmpeg, btrfs-progs, xfsprogs
Replaces: rs-commander
Conflicts: rs-commander
Section: utils
Priority: optional
Homepage: https://github.com/Lacike007/rsync-commander
Description: Two-pane file manager over rsync
 Rsync Commander copies, moves, mirrors and verifies files with rsync, locally
 and over SSH, from a two-pane window: transfer queue, folder compare,
 archives as folders, favorites, saved jobs and server passwords kept in the
 system wallet. The terminal command rscc comes with it (package
 rsync-commander-cli).
CONTROL
    build_deb "$DEB" "rsync-commander_${VERSION}_all.deb"
else
    echo "dpkg-deb tu nie je – balíky .deb sa nevyrobili."
fi

(cd "$DIST" && sha256sum rsync-commander*"$VERSION"* > SHA256SUMS)
echo "Kontrolné súčty: dist/SHA256SUMS"
