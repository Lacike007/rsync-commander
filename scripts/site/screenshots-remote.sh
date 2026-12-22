#!/bin/sh
# Jedným príkazom: snímky na vzdialenom Linuxe (cez ssh) z .deb balíkov a Pythonu z tohto pracovného stromu.
#
#   ./scripts/site/screenshots-remote.sh <ssh-stroj> <priečinok s .deb> [jazyky] [výstup = docs/screenshots]
#
# Na stroji vznikne len dočasný priečinok (na konci sa zmaže), beží s nízkou prioritou, nič sa neinštaluje.
# Bez Dockera s obrazom ubuntu:24.04 sa použije režim bez kontajnera. Voľby ssh: RSC_SHOTS_SSH="ssh -o …".
set -eu
[ $# -ge 2 ] || { sed -n '2,7p' "$0"; exit 2; }
HOST="$1"; DEBS="$2"; LANGS="${3:-en sk cs fr es pl}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${4:-$ROOT/docs/screenshots}"
SSH="${RSC_SHOTS_SSH:-ssh}"
VERSION="$(sed -n 's/^VERSION = "\(.*\)"$/\1/p' "$ROOT/linux/rsync_commander.py")"
APP_DEB="$DEBS/rsync-commander_${VERSION}_all.deb"
CLI_DEB="$DEBS/rsync-commander-cli_${VERSION}_amd64.deb"
[ -f "$APP_DEB" ] && [ -f "$CLI_DEB" ] || { echo "V $DEBS chýbajú .deb balíky verzie $VERSION" >&2; exit 1; }
REMOTE="$($SSH "$HOST" 'mktemp -d /tmp/rsc-shots.XXXXXX')"
case "$REMOTE" in /tmp/rsc-shots.*) ;; *) echo "Zlý dočasný priečinok: $REMOTE" >&2; exit 1 ;; esac
trap '$SSH "$HOST" "rm -rf \"$REMOTE\""' EXIT
STAGE="$(mktemp -d)"
trap '$SSH "$HOST" "rm -rf \"$REMOTE\""; rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/linux" "$STAGE/site" "$STAGE/deb"
cp "$ROOT"/linux/*.py "$ROOT"/linux/*.json "$STAGE/linux/"
cp "$ROOT/scripts/site/screenshots.sh" "$ROOT/scripts/site/screenshots.py" "$STAGE/site/"
cp "$APP_DEB" "$CLI_DEB" "$STAGE/deb/"
COPYFILE_DISABLE=1 tar -C "$STAGE" -cf - linux site deb | $SSH "$HOST" "tar -C \"$REMOTE\" -xf -"
$SSH "$HOST" "cd \"$REMOTE\" && mkdir tmp && { docker image inspect ubuntu:24.04 >/dev/null 2>&1 || export RSC_SHOTS_NODOCKER=1; } &&
    TMPDIR=\"$REMOTE/tmp\" RSC_SHOTS_LINUX=\"$REMOTE/linux\" nice -n 19 sh site/screenshots.sh deb/$(basename "$APP_DEB") deb/$(basename "$CLI_DEB") out \"$LANGS\""
mkdir -p "$OUT"
$SSH "$HOST" "tar -C \"$REMOTE/out\" -cf - ." | tar -C "$OUT" -xf -
echo "Snímky sú v $OUT"
