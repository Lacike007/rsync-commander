"""Test rozpoznania druhu balíka (rsc_paths.package_kind): AppImage, Flatpak, deb, ručná inštalácia – bez Qt a bez siete."""
from __future__ import annotations

import os
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_paths  # noqa: E402

failed = 0


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
        print("CHYBA:", what)


with tempfile.TemporaryDirectory() as tmp:
    root = Path(os.path.realpath(tmp))
    appdir = root / "mount"
    lib = appdir / "usr" / "lib" / "rsync-commander"
    lib.mkdir(parents=True)
    image = root / "rsync-commander.AppImage"
    image.write_bytes(b"x")
    none = str(root / "no-flatpak-info")
    saved = os.environ.pop(rsc_paths.ENV, None)
    rsc_paths._forget()
    env = {"APPDIR": str(appdir), "APPIMAGE": str(image)}
    check(rsc_paths.package_kind(lib, env, none) == "appimage", "appimage: skripty v APPDIR, APPIMAGE je súbor")
    check(rsc_paths.package_kind(lib, {}, none) == "manual", "bez premenných je to ručná inštalácia")
    check(rsc_paths.package_kind(lib, {"APPDIR": str(appdir)}, none) == "manual", "samotné APPDIR nestačí")
    check(rsc_paths.package_kind(lib, {"APPIMAGE": str(image)}, none) == "manual", "samotné APPIMAGE nestačí")
    check(rsc_paths.package_kind(lib, {"APPDIR": str(appdir), "APPIMAGE": str(root / "missing")}, none) == "manual",
          "APPIMAGE musí byť existujúci súbor")
    check(rsc_paths.package_kind(root, env, none) == "manual", "skripty mimo APPDIR (zdedené premenné) nie sú AppImage")
    check(rsc_paths.package_kind(lib, {"APPDIR": "relative", "APPIMAGE": str(image)}, none) == "manual", "relatívne APPDIR sa neberie")
    flat = root / "flatpak-info"
    flat.write_text("")
    check(rsc_paths.package_kind(lib, env, str(flat)) == "flatpak", "Flatpak má prednosť")
    check(rsc_paths.package_kind(Path("/usr/lib/rsync-commander"), {}, none) == "deb", "deb: /usr/lib/rsync-commander")
    check(rsc_paths.appimage_file(env) == str(image), "cesta k súboru AppImage")
    env2 = dict(env, ARGV0="x", OWD="/tmp", HOME="/h")
    rsc_paths.forget_appimage_variables(env2)
    check(env2 == {"HOME": "/h"}, "premenné AppImage sa z prostredia odstránia, ostatné ostanú")
    if saved is not None:
        os.environ[rsc_paths.ENV] = saved
    rsc_paths._forget()

if failed:
    print(f"Zlyhalo: {failed}")
    sys.exit(1)
print("ok package kind")
