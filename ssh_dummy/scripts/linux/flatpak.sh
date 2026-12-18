#!/bin/sh
# Zostaví Flatpak z tohto priečinka a nainštaluje ho pre používateľa (bez sudo):
#   ./scripts/linux/flatpak.sh          zostaviť a nainštalovať
#   ./scripts/linux/flatpak.sh --run    navyše spustiť
# Potrebné raz: flatpak --user install flathub org.flatpak.Builder org.kde.Sdk//6.11 org.kde.Platform//6.11 \
#               io.qt.PySide.BaseApp//6.11 org.freedesktop.Sdk.Extension.swift6//25.08
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
APP=io.github.lacike007.rsync_commander
cd "$ROOT"
# Builder vo vlastnom sandboxe má iný XDG_DATA_HOME – bez tohto by používateľské runtime-y nenašiel.
flatpak run --env=FLATPAK_USER_DIR="${FLATPAK_USER_DIR:-$HOME/.local/share/flatpak}" --command=flatpak-builder org.flatpak.Builder --user --install --force-clean --disable-rofiles-fuse \
    --state-dir="$ROOT/build/flatpak-state" "$ROOT/build/flatpak" "$ROOT/packaging/flatpak/$APP.yml"
if [ "${1:-}" = "--run" ]; then
    exec flatpak run "$APP"
fi
