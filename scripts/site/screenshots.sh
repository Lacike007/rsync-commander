#!/bin/sh
# Snímky obrazovky pre README a web na Linuxe s Dockerom (KDE vzhľad hostiteľa, ukážkový používateľ „anna“).
#
#   ./scripts/site/screenshots.sh <rsync-commander_X_all.deb> <rsync-commander-cli_X_amd64.deb> <výstup> [jazyky]
#
# Kontajner ubuntu:24.04 je len prázdny základ: programy, písma a téma KDE sa berú z hostiteľa (len na čítanie),
# domov je nový priečinok s ukážkovými súbormi, sieť je vypnutá. Na snímkach tak nie sú skutočné cesty ani mená.
# Bez Dockera (RSC_SHOTS_NODOCKER=1): priamo na tomto stroji, s prázdnym prostredím a domovom v dočasnom priečinku;
# predponu ciest screenshots.py z textov odstráni, stavy zariadení a programov sú vymyslené a sieť zakazuje skript.
# Výsledok: <výstup>/<jazyk>/*.png → skopírovať do docs/screenshots/<jazyk>/.
set -eu
[ $# -ge 3 ] || { sed -n '2,8p' "$0"; exit 2; }
DEB="$(realpath "$1")"; CLI="$(realpath "$2")"; OUT="$(realpath -m "$3")"; LANGS="${4:-en sk}"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
dpkg-deb -x "$DEB" "$WORK/deb"
dpkg-deb -x "$CLI" "$WORK/deb"
APP="$WORK/deb/usr/lib/rsync-commander"
[ -f "$APP/rsync_commander.py" ] && [ -x "$APP/rsynccommander" ] || { echo "V balíkoch chýba appka alebo jadro" >&2; exit 1; }
# Novší Python zo zdrojákov (linux/*.py a *.json) cez balík, napr. pred vydaním:  RSC_SHOTS_LINUX=~/repo/linux ./screenshots.sh …
[ -n "${RSC_SHOTS_LINUX:-}" ] && cp "$RSC_SHOTS_LINUX"/*.py "$RSC_SHOTS_LINUX"/*.json "$APP/"
cp "$HERE/screenshots.py" "$WORK/screenshots.py"
for lang in $LANGS; do
    rm -rf "$WORK/home" "$WORK/backup"
    mkdir -p "$WORK/home/.config" "$WORK/backup" "$OUT/$lang"
    # Štandardný tmavý vzhľad Breeze (nie farby ani nastavenia používateľa hostiteľa).
    cp /usr/share/color-schemes/BreezeDark.colors "$WORK/home/.config/kdeglobals"
    case "$lang" in sk) locale=sk_SK.UTF-8 ;; cs) locale=cs_CZ.UTF-8 ;; fr) locale=fr_FR.UTF-8 ;; es) locale=es_ES.UTF-8 ;; pl) locale=pl_PL.UTF-8 ;; *) locale=en_US.UTF-8 ;; esac
    if [ -n "${RSC_SHOTS_NODOCKER:-}" ]; then
        root="$WORK/root"
        rm -rf "$root"
        mkdir -p "$root/home/anna/.config" "$root/mnt/backup" "$root/run"
        chmod 700 "$root/run"
        cp "$WORK/home/.config/kdeglobals" "$root/home/anna/.config/kdeglobals"
        (cd "$root/home/anna" && env -i PATH=/usr/bin:/bin HOME="$root/home/anna" USER=anna LOGNAME=anna LANG="$locale" \
            XDG_RUNTIME_DIR="$root/run" DBUS_SESSION_BUS_ADDRESS=unix:path=/nonexistent QT_QPA_PLATFORM=offscreen \
            QT_QPA_PLATFORMTHEME=kde RSC_SHOTS_ROOT="$root" RSYNCCOMMANDER_LANG="$lang" \
            RSYNCCOMMANDER_ENGINE="$APP/rsynccommander" PYTHONDONTWRITEBYTECODE=1 \
            python3 "$WORK/screenshots.py" "$APP" "$OUT/$lang")
        continue
    fi
    docker run --rm --network none -u "$(id -u):$(id -g)" \
        -v /usr:/usr:ro -v /etc/fonts:/etc/fonts:ro -v /etc/xdg:/etc/xdg:ro \
        -v /etc/ld.so.cache:/etc/ld.so.cache:ro -v /etc/alternatives:/etc/alternatives:ro \
        -v "$WORK/home:/home/anna" -v "$WORK/backup:/mnt/backup" -v "$APP:/app:ro" \
        -v "$WORK/screenshots.py:/screenshots.py:ro" -v "$OUT/$lang:/out" \
        -e HOME=/home/anna -e USER=anna -e LANG="$locale" -e QT_QPA_PLATFORM=offscreen -e QT_QPA_PLATFORMTHEME=kde \
        -e RSYNCCOMMANDER_LANG="$lang" -e RSYNCCOMMANDER_ENGINE=/app/rsynccommander -w /home/anna \
        ubuntu:24.04 python3 /screenshots.py /app /out
done
echo "Snímky sú v $OUT"
