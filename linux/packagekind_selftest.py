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
    image.write_bytes(b"\x7fELF\x02\x01\x01\x00AI\x02" + b"\0" * 20)   # ELF + magic AppImage typu 2
    (appdir / "AppRun").write_text("#!/bin/sh\n")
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
    # L3: podvrhnuté prostredie nestačí
    plain = root / "plain.AppImage"
    plain.write_bytes(b"x" * 40)
    elf_only = root / "elf-only.AppImage"
    elf_only.write_bytes(b"\x7fELF" + b"\0" * 40)
    type1 = root / "type1.AppImage"
    type1.write_bytes(b"\x7fELF\x02\x01\x01\x00AI\x01" + b"\0" * 20)
    short = root / "short.AppImage"
    short.write_bytes(b"\x7fELF")
    for fake, what in ((plain, "obyčajný súbor"), (elf_only, "ELF bez magic AppImage"), (type1, "AppImage typu 1"), (short, "príliš krátky súbor"),
                       (root, "priečinok")):
        check(rsc_paths.package_kind(lib, {"APPDIR": str(appdir), "APPIMAGE": str(fake)}, none) == "manual", f"APPIMAGE: {what} sa neberie")
    bare = root / "bare"
    (bare / "usr" / "lib").mkdir(parents=True)
    check(rsc_paths.package_kind(bare / "usr" / "lib", {"APPDIR": str(bare), "APPIMAGE": str(image)}, none) == "manual", "APPDIR bez AppRun sa neberie")
    (bare / "AppRun").mkdir()
    check(rsc_paths.package_kind(bare / "usr" / "lib", {"APPDIR": str(bare), "APPIMAGE": str(image)}, none) == "manual", "AppRun musí byť súbor, nie priečinok")
    flat = root / "flatpak-info"
    flat.write_text("")
    check(rsc_paths.package_kind(lib, env, str(flat)) == "flatpak", "Flatpak má prednosť")
    if sys.platform == "win32":
        print("preskočené: deb (balík .deb je len na Linuxe; vo Windowse je /usr/lib/rsync-commander obyčajný priečinok)")
        check(rsc_paths.package_kind(Path("/usr/lib/rsync-commander"), {}, none) == "manual", "Windows: /usr/lib/rsync-commander nie je deb")
    else:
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
