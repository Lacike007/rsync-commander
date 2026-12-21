"""Licencie cudzích súčastí vo Windows balíku: THIRD-PARTY-NOTICES.txt a priečinok licenses vedľa appky.
Spúšťa ho scripts/windows/package.ps1 po PyInstaller-i (tým istým Pythonom, z ktorého sa appka zabalila):
    python scripts/windows/third_party.py "build/windows/app/Rsync Commander"
Verzie a texty licencií berie z nainštalovaných balíkov, takže zodpovedajú tomu, čo je naozaj pribalené."""
import importlib.metadata as metadata
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STATIC = ROOT / "packaging" / "windows" / "licenses"

# (balík v pip, čo to je, licencia, kde sú zdrojové kódy)
PYTHON_PACKAGES = [
    ("PySide6-Essentials", "Qt for Python (PySide6) a knižnice Qt 6 (Qt6*.dll, pluginy)", "LGPL-3.0",
     "https://download.qt.io/official_releases/QtForPython/ a https://download.qt.io/official_releases/qt/"),
    ("shiboken6", "Shiboken6 (väzba Pythonu na Qt)", "LGPL-3.0", "https://download.qt.io/official_releases/QtForPython/"),
    ("cryptography", "cryptography (aj pribalená knižnica OpenSSL)", "Apache-2.0 OR BSD-3-Clause; OpenSSL: Apache-2.0",
     "https://github.com/pyca/cryptography, https://github.com/openssl/openssl"),
    ("cffi", "cffi", "MIT-0", "https://github.com/python-cffi/cffi"),
    ("pycparser", "pycparser", "BSD-3-Clause", "https://github.com/eliben/pycparser"),
    ("pypdf", "pypdf (úpravy a spájanie PDF)", "BSD-3-Clause", "https://github.com/py-pdf/pypdf"),
    ("truststore", "truststore (koreňové certifikáty Windowsu pre https)", "MIT", "https://github.com/sethmlarson/truststore"),
    # Dvojpanelové rozhranie rscc v termináli (rscc.exe)
    ("textual", "Textual (rozhranie rscc v termináli)", "MIT", "https://github.com/Textualize/textual"),
    ("rich", "Rich", "MIT", "https://github.com/Textualize/rich"),
    ("Pygments", "Pygments", "BSD-2-Clause", "https://github.com/pygments/pygments"),
    ("typing_extensions", "typing_extensions", "PSF-2.0", "https://github.com/python/typing_extensions"),
    ("platformdirs", "platformdirs", "MIT", "https://github.com/tox-dev/platformdirs"),
    ("markdown-it-py", "markdown-it-py", "MIT", "https://github.com/executablebooks/markdown-it-py"),
    ("mdurl", "mdurl", "MIT", "https://github.com/executablebooks/mdurl"),
    ("mdit-py-plugins", "mdit-py-plugins", "MIT", "https://github.com/executablebooks/mdit-py-plugins"),
    ("linkify-it-py", "linkify-it-py", "MIT", "https://github.com/tsutsu3/linkify-it-py"),
    ("uc-micro-py", "uc-micro-py", "MIT", "https://github.com/tsutsu3/uc.micro-py"),
]


def main(app: Path) -> None:
    out = app / "licenses"
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    for text in STATIC.glob("*.txt"):
        shutil.copy(text, out / text.name)
    # THIRD-PARTY-NOTICES cituje licenses/Python-PSF.txt – bez neho sa balík nesmie vyrobiť.
    python_license = Path(sys.base_prefix) / "LICENSE.txt"
    if not python_license.is_file():
        raise SystemExit(f"chyba: chýba licencia Pythonu {python_license} / Python LICENSE.txt is missing")
    shutil.copy(python_license, out / "Python-PSF.txt")
    for text in ("curl-COPYING.txt", "libxml2-Copyright.txt", "zlib-LICENSE.txt",
                 "ICU-Unicode-3.0.txt", "Swift-Apache-2.0-with-Runtime-Library-Exception.txt",
                 "GPL-3.0.txt", "LGPL-3.0.txt", "GPL-2.0.txt", "LGPL-2.1.txt", "Apache-2.0.txt",
                 "libarchive-COPYING.txt", "heimdal-LICENSE.txt", "bzip2-LICENSE.txt", "zstd-LICENSE.txt",
                 "lz4-LICENSE.txt", "xz-COPYING.txt", "xz-COPYING.0BSD.txt", "libxcrypt-LICENSING.txt"):
        if not (out / text).is_file():
            raise SystemExit(f"chyba: chýba {STATIC / text} / license text missing")

    # Balík len s rscc (prenosná verzia pre terminál) nemá okno: Qt, cryptography ani pypdf v ňom nie sú.
    has_qt = (app / "_internal" / "PySide6").is_dir()
    lines = [
        "Rsync Commander pre Windows – súčasti tretích strán / third-party components",
        "=" * 76,
        "",
        "Rsync Commander sám je pod licenciou MIT (súbor LICENSE). Spolu s ním sa inštalujú tieto",
        "samostatné programy a knižnice s vlastnými licenciami. Texty licencií sú v priečinku",
        "licenses." + (" Knižnice pod LGPL (Qt, PySide6, Shiboken6) sú samostatné súbory DLL/PYD a dajú" if has_qt else ""),
    ] + (["sa nahradiť inou zostavou tej istej verzie."] if has_qt else []) + [
        "",
        "Rsync Commander itself is MIT licensed (LICENSE). It is installed together with the",
        "following separate programs and libraries under their own licenses; the license texts",
        "are in the licenses folder." + (" The LGPL libraries (Qt, PySide6, Shiboken6) are separate" if has_qt else ""),
    ] + (["DLL/PYD files and can be replaced with another build of the same version."] if has_qt else []) + [
        "",
        f"Python {sys.version.split()[0]} – PSF License (licenses/Python-PSF.txt) – https://www.python.org/downloads/source/",
        "",
    ]
    has_cffi = any((app / "_internal").glob("_cffi_backend*"))
    for name, what, license_name, source in PYTHON_PACKAGES:
        if name in ("cffi", "pycparser") and not has_cffi:
            continue  # cryptography ich potrebuje len pri zostavení, do balíka sa nedostanú
        if not has_qt and name in ("PySide6-Essentials", "shiboken6", "cryptography", "pypdf"):
            continue  # súčasti okna, v balíku len s rscc nie sú
        try:
            dist = metadata.distribution(name)
        except metadata.PackageNotFoundError:
            continue
        copied = []
        for file in dist.files or []:
            if any(key in file.name.upper() for key in ("LICENSE", "COPYING", "NOTICE")) and "Commercial" not in file.name:
                target = out / f"{name}-{file.name}"
                shutil.copy(file.locate(), target)
                copied.append(target.name)
        if license_name.startswith("LGPL"):
            copied += ["LGPL-3.0.txt", "GPL-3.0.txt"]
        lines += [f"{what} {dist.version}", f"  licencia / license: {license_name}",
                  f"  texty / texts: {', '.join('licenses/' + c for c in copied)}", f"  zdroje / source: {source}", ""]
    lines += [
        "PyInstaller bootloader (Rsync Commander.exe, rscc.exe) – GPL-2.0 with the PyInstaller bootloader exception,",
        "  which allows distributing it with programs under any license – https://github.com/pyinstaller/pyinstaller",
        "",
        "Swift runtime and Foundation (engine\\swift*.dll, Foundation*.dll, dispatch.dll, BlocksRuntime.dll) –",
        "  Apache-2.0 with Runtime Library Exception (licenses/Swift-Apache-2.0-with-Runtime-Library-Exception.txt)",
        "  – https://github.com/swiftlang",
        "ICU (engine\\_FoundationICU.dll) – Unicode License v3 (licenses/ICU-Unicode-3.0.txt) – https://github.com/unicode-org/icu",
        "libxml2, libcurl and zlib built into FoundationXML.dll and FoundationNetworking.dll:",
        "  libxml2 – MIT (licenses/libxml2-Copyright.txt) – https://gitlab.gnome.org/GNOME/libxml2",
        "  libcurl – curl license (licenses/curl-COPYING.txt) – https://curl.se",
        "  zlib – zlib license (licenses/zlib-LICENSE.txt) – https://zlib.net",
        "Microsoft Visual C++ runtime (msvcp140*.dll, vcruntime140*.dll) and",
        "  Universal C Runtime (ucrtbase.dll, api-ms-win-*.dll) – redistributable under the Microsoft Visual",
        "  Studio / Windows SDK license terms",
        "OpenSSL (libcrypto-3*.dll, libssl-3*.dll), shipped with Python and inside cryptography – Apache-2.0",
        "  (licenses/Apache-2.0.txt) – https://github.com/openssl/openssl",
        "libffi (libffi-8.dll), shipped with Python – MIT, text in licenses/Python-PSF.txt",
    ]
    libraries = sorted({p.name for ext in ("*.dll", "*.pyd") for p in (app / "_internal").rglob(ext)}, key=str.lower)
    if any(name.lower().startswith("d3dcompiler") for name in libraries):
        lines += ["Microsoft Direct3D shader compiler (d3dcompiler_47.dll, shipped with Qt) – Microsoft redistributable"]
    if any(name.lower() == "opengl32sw.dll" for name in libraries):
        raise SystemExit("chyba: opengl32sw.dll (Mesa) nemá byť v balíku / must not be bundled")
    # Do logu zostavenia: čo naozaj ide do balíka, aby sa dalo porovnať s týmto prehľadom.
    print("     knižnice v _internal: " + ", ".join(libraries))
    lines += [
        "",
        "rsync, OpenSSH (ssh, ssh-keygen), bsdtar (libarchive), bash (sh.exe), coreutils (rm.exe), the",
        "  msys2-runtime (msys-2.0.dll) and their libraries (engine\\tools) – from MSYS2; each package, its",
        "  version, license and source archive is listed in engine\\tools\\VERSIONS.txt, the license texts are",
        "  in engine\\tools\\share\\licenses and in the licenses folder. These MSYS2 programs are x64 builds in every",
        "  package (MSYS2 has no ARM64 build of them); in the Windows ARM64 package Windows runs them emulated:",
        "  GPL-3.0-or-later (licenses/GPL-3.0.txt): rsync, bash, coreutils, msys2-runtime",
        "  LGPL-2.1-or-later (licenses/LGPL-2.1.txt): libiconv, libintl, libxcrypt (also licenses/libxcrypt-LICENSING.txt)",
        "  LGPL-3.0-or-later OR GPL-2.0-or-later (licenses/LGPL-3.0.txt, licenses/GPL-2.0.txt): libidn2, libunistring",
        "  gcc-libs – GPL-3.0 with the GCC Runtime Library Exception (engine\\tools\\share\\licenses\\gcc-libs)",
        "  bsdtar / libarchive – BSD-2-Clause (licenses/libarchive-COPYING.txt)",
        "  Heimdal libraries – BSD-3-Clause (licenses/heimdal-LICENSE.txt)",
        "  bzip2 (licenses/bzip2-LICENSE.txt), Zstandard – BSD-3-Clause (licenses/zstd-LICENSE.txt), LZ4 library –",
        "  BSD-2-Clause (licenses/lz4-LICENSE.txt), XZ liblzma – 0BSD (licenses/xz-COPYING.txt, xz-COPYING.0BSD.txt)",
        "  OpenSSL, OpenSSH, SQLite, xxHash, popt, zlib – texts in engine\\tools\\share\\licenses",
        "",
        "  Corresponding source code / zdrojové kódy: the exact MSYS2 source archives (*.src.tar.zst) of every",
        "  bundled package are published for each version of Rsync Commander (release vX.Y.Z) at",
        "  https://github.com/Lacike007/rsync-commander-sources/releases and are also published by MSYS2 at",
        "  https://repo.msys2.org/msys/sources/ (build recipes: https://github.com/msys2/MSYS2-packages).",
        "  Written offer: for at least three years after the last distribution of this version, the author",
        "  will provide anyone who asks (via https://github.com/Lacike007/rsync-commander/issues) with the",
        "  complete corresponding source code of these GPL/LGPL components, on a medium customarily used for",
        "  software interchange, for no more than the cost of physically performing the distribution.",
        "  Písomná ponuka: najmenej tri roky od posledného šírenia tejto verzie autor na požiadanie poskytne",
        "  úplný zodpovedajúci zdrojový kód týchto súčastí pod GPL/LGPL za cenu nepresahujúcu náklady na jeho",
        "  fyzické poskytnutie.",
        "",
        "Fluent Emoji (_internal\\emoji\\*.png) – Microsoft, MIT (_internal\\emoji\\LICENSE) – https://github.com/microsoft/fluentui-emoji",
        "",
    ]
    (app / "THIRD-PARTY-NOTICES.txt").write_text("\n".join(lines), encoding="utf-8")
    print(f"ok    licencie: {len(list(out.iterdir()))} súborov v {out}")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
