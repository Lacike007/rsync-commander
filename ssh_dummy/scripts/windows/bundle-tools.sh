#!/bin/sh
# Pribalí rsync, ssh a bsdtar z MSYS2 pre Windows verziu Rsync Commandera (spúšťa sa v shelli MSYS2).
#   sh scripts/windows/bundle-tools.sh <cieľový priečinok>
# Výsledok: <cieľ>/usr/bin/{rsync,ssh,sh,bsdtar}.exe + knižnice msys-*.dll, <cieľ>/etc/nsswitch.conf,
# licencie v <cieľ>/share/licenses a zoznam verzií v <cieľ>/VERSIONS.txt.
set -eu
DEST="$1"
BINS="rsync ssh ssh-keygen sh rm bsdtar"
mkdir -p "$DEST/usr/bin" "$DEST/etc" "$DEST/tmp" "$DEST/share/licenses"
for b in $BINS; do cp "/usr/bin/$b.exe" "$DEST/usr/bin/"; done
# Knižnice, ktoré programy potrebujú (msys-2.0.dll, crypto, zlib, zstd…).
for b in $BINS; do ldd "/usr/bin/$b.exe"; done | awk '$3 ~ /^\/usr\/bin\/msys-/ {print $3}' | sort -u |
    while read -r dll; do cp "$dll" "$DEST/usr/bin/"; done
# Domovský priečinok = profil vo Windowse (C:\Users\meno), aby ssh našlo ~/.ssh tam, kde ho čakajú aj ostatné programy.
# Prázdny priečinok by sa pri balení stratil a sh by sa sťažoval, že nemá /tmp.
: > "$DEST/tmp/keep"
printf 'db_home: windows\n' > "$DEST/etc/nsswitch.conf"
# Disky ako /c/…, /d/… (bez tohto súboru by boli pod /cygdrive/c); noacl: práva na NTFS spravuje Windows,
# rsync ich neprepisuje na zvláštne zoznamy ACL.
printf 'none / cygdrive binary,posix=0,noacl,user 0 0\n' > "$DEST/etc/fstab"
# Licencie a verzie každého balíka MSYS2, z ktorého je niektorý pribalený program alebo knižnica,
# s odkazom na presný zdrojový archív (GPL a LGPL to vyžadujú).
PKGS=$(for f in "$DEST"/usr/bin/*; do pacman -Qoq "/usr/bin/$(basename "$f")" 2>/dev/null; done | sort -u)
{
    echo "Programy a knižnice v tomto priečinku sú z projektu MSYS2 (https://www.msys2.org)."
    echo "Programs and libraries in this folder come from MSYS2. Package, version, license, source archive:"
    echo
    for pkg in $PKGS; do
        desc=$(ls -d /var/lib/pacman/local/"$pkg"-[0-9]*/desc 2>/dev/null | head -1)
        version=$(pacman -Q "$pkg" | cut -d' ' -f2)
        base=$(awk '/^%BASE%$/{getline; print; exit}' "$desc" 2>/dev/null)
        license=$(awk '/^%LICENSE%$/{f=1; next} /^$/{f=0} f' "$desc" 2>/dev/null | paste -sd' ' - | sed 's/spdx://g')
        echo "$pkg $version – $license"
        echo "    https://repo.msys2.org/msys/sources/${base:-$pkg}-$version.src.tar.zst"
        [ -d "/usr/share/licenses/$pkg" ] && cp -r "/usr/share/licenses/$pkg" "$DEST/share/licenses/"
    done
    echo
    echo "Recepty zostavenia / build recipes: https://github.com/msys2/MSYS2-packages"
    # Riadok sa začína veľkým písmenom: scripts/security/check_bundled.py ho tak nepovažuje za balík.
    echo "Zdrojové archívy sú ku každej verzii zverejnené / source archives are published for each version: https://github.com/Lacike007/rsync-commander-sources/releases"
    echo "Texty licencií sú v priečinku licenses vedľa appky a v share/licenses; prehľad je v THIRD-PARTY-NOTICES.txt."
} > "$DEST/VERSIONS.txt"
ls "$DEST/usr/bin"
