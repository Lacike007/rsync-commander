#!/bin/sh
# Nainštaluje Rsync Commander pre Linux do domovského priečinka (bez sudo):
#   ~/.local/lib/rsync-commander/   jadro rsynccommander, okno rsync_commander.py a ikony obľúbených
#   ~/.local/bin/rsync-commander    spúšťač
#   položka v menu aplikácií a ikona
# Predtým: ./scripts/linux/install-deps.sh --gui  (balíky)  a  ./scripts/linux/build.sh  (jadro).
#   ./scripts/linux/install.sh --uninstall   všetko to zase odstráni (nastavenia a obľúbené ostanú)
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LIB="$HOME/.local/lib/rsync-commander"
BIN="$HOME/.local/bin/rsync-commander"
DESKTOP="$HOME/.local/share/applications/rsync-commander.desktop"
ICON="$HOME/.local/share/icons/hicolor/512x512/apps/rsync-commander.png"

if [ "${1:-}" = "--uninstall" ]; then
    rm -rf "$LIB"
    rm -f "$BIN" "$DESKTOP" "$ICON" "$HOME/.local/share/metainfo/io.github.lacike007.rsynccommander.metainfo.xml"
    AUTOSTART="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/rsync-commander.desktop"   # „Spúšťať po prihlásení“ tejto inštalácie
    if [ -f "$AUTOSTART" ] && grep -qF "$BIN" "$AUTOSTART"; then rm -f "$AUTOSTART"; fi
    command -v update-desktop-database > /dev/null && update-desktop-database -q "$HOME/.local/share/applications" || true
    echo "Odstránené. Nastavenia a obľúbené sú v ~/.config/rsync-commander, logy v ~/.local/state/rsynccommander."
    exit 0
fi

[ -x "$ROOT/build/linux/rsynccommander" ] || { echo "Najprv zostavte jadro: ./scripts/linux/build.sh" >&2; exit 1; }
python3 -c "import PySide6.QtWidgets" 2> /dev/null || { echo "Chýba PySide6: ./scripts/linux/install-deps.sh --gui" >&2; exit 1; }

# Staršia inštalácia pod pôvodným menom (verzie 2.5 a 2.6) – nastavenia si appka prevezme sama.
rm -rf "$HOME/.local/lib/rs-commander"
rm -f "$HOME/.local/bin/rs-commander" "$HOME/.local/share/applications/rs-commander.desktop" \
      "$HOME/.local/share/icons/hicolor/512x512/apps/rs-commander.png" \
      "$HOME/.local/share/metainfo/io.github.lacike007.rscommander.metainfo.xml"

mkdir -p "$LIB" "$(dirname "$BIN")" "$(dirname "$DESKTOP")" "$(dirname "$ICON")"
install -m 755 "$ROOT/build/linux/rsynccommander" "$LIB/rsynccommander"
install -m 644 "$ROOT/linux/rsync_commander.py" "$LIB/rsync_commander.py"
install -m 644 "$ROOT/linux/rsc_devices.py" "$LIB/rsc_devices.py"
install -m 644 "$ROOT/linux/rsc_shred.py" "$LIB/rsc_shred.py"
install -m 644 "$ROOT/linux/rsc_trash.py" "$LIB/rsc_trash.py"
install -m 644 "$ROOT/linux/rsc_wipe.py" "$LIB/rsc_wipe.py"
install -m 644 "$ROOT/linux/rsc_label.py" "$LIB/rsc_label.py"
install -m 644 "$ROOT/linux/rsc_backup.py" "$LIB/rsc_backup.py"
install -m 644 "$ROOT/linux/rsc_paths.py" "$LIB/rsc_paths.py"
install -m 644 "$ROOT/linux/rsc_info.py" "$LIB/rsc_info.py"
install -m 644 "$ROOT/linux/rsc_mkv.py" "$LIB/rsc_mkv.py"
install -m 644 "$ROOT/linux/rsc_toolupdates.py" "$LIB/rsc_toolupdates.py"
install -m 644 "$ROOT/linux/rsc_pdf.py" "$LIB/rsc_pdf.py"
install -m 644 "$ROOT/linux/rsc_translate.py" "$LIB/rsc_translate.py"
install -m 644 "$ROOT/linux/rsc_cloud.py" "$LIB/rsc_cloud.py"
install -m 644 "$ROOT/linux/rsc_cloudui.py" "$LIB/rsc_cloudui.py"
install -m 644 "$ROOT/linux/rsc_translate_media.py" "$LIB/rsc_translate_media.py"
install -m 644 "$ROOT/linux/rsc_transcribe.py" "$LIB/rsc_transcribe.py"
install -m 644 "$ROOT/linux/rsc_cast.py" "$LIB/rsc_cast.py"
install -m 644 "$ROOT/linux/l10n.json" "$LIB/l10n.json"
install -m 644 "$ROOT/linux/tips.json" "$LIB/tips.json"
install -m 644 "$ROOT/linux/rsc_tips.py" "$LIB/rsc_tips.py"
install -m 644 "$ROOT/linux/features.json" "$LIB/features.json"
install -m 644 "$ROOT/linux/rsc_features.py" "$LIB/rsc_features.py"
mkdir -p "$LIB/emoji"
install -m 644 "$ROOT"/Resources/Emoji/*.png "$LIB/emoji/"
install -m 644 "$ROOT/docs/icon.png" "$ICON"
mkdir -p "$HOME/.local/share/metainfo"
install -m 644 "$ROOT/linux/rsync-commander.metainfo.xml" "$HOME/.local/share/metainfo/io.github.lacike007.rsynccommander.metainfo.xml"
cat > "$BIN" <<LAUNCHER
#!/bin/sh
RSYNCCOMMANDER_ENGINE="$LIB/rsynccommander" exec python3 "$LIB/rsync_commander.py" "\$@"
LAUNCHER
chmod 755 "$BIN"
cat > "$DESKTOP" <<ENTRY
[Desktop Entry]
Type=Application
Name=Rsync Commander
GenericName=File Manager
GenericName[sk]=Správca súborov
Comment=Two-pane file manager over rsync
Comment[sk]=Dvojpanelový správca súborov nad rsyncom
Exec="$BIN"
Icon=rsync-commander
Terminal=false
Categories=Utility;System;FileTools;FileManager;Qt;
Keywords=rsync;ssh;copy;backup;sync;
StartupWMClass=rsync-commander
ENTRY
command -v update-desktop-database > /dev/null && update-desktop-database -q "$HOME/.local/share/applications" || true
command -v gtk-update-icon-cache > /dev/null && gtk-update-icon-cache -q -t "$HOME/.local/share/icons/hicolor" 2> /dev/null || true
echo "Nainštalované: $BIN (aj v menu aplikácií ako Rsync Commander)"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo "Poznámka: ~/.local/bin nie je v PATH – spúšťajte z menu alebo celou cestou." ;; esac
