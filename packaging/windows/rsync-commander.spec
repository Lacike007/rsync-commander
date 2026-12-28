# -*- mode: python ; coding: utf-8 -*-
# PyInstaller: okno Rsync Commandera pre Windows ako priečinok (Rsync Commander.exe + _internal).
# Priečinok, nie jeden súbor: štartuje rýchlejšie a nič sa pri spustení nerozbaľuje do TEMP.
# Jadro (engine\RsyncCommander.exe) a nástroje MSYS2 k nemu priloží scripts/windows/package.ps1.
# Vedľa okna je konzolový rscc.exe (Rsync Commander v termináli, linux/rscc.py); zdieľa s oknom _internal.
from pathlib import Path

from PyInstaller.utils.hooks import collect_data_files, collect_submodules

ROOT = Path(SPECPATH).parent.parent

a = Analysis(
    [str(ROOT / "linux" / "rsync_commander.py")],
    pathex=[],
    datas=[
        (str(ROOT / "Resources" / "Emoji"), "emoji"),     # obrázky ikon obľúbených (+ ich licencia)
        (str(ROOT / "docs" / "icon.png"), "."),           # ikona okna
        (str(ROOT / "linux" / "l10n.json"), "."),         # preklady do francúzštiny, španielčiny, češtiny, poľštiny
        (str(ROOT / "linux" / "tips.json"), "."),         # tipy na začiatok a „Čo je nové“ (spoločné s macOS)
        (str(ROOT / "linux" / "features.json"), "."),     # skupiny Funkcie a doplnky (spoločné s macOS)
    ],
    # Spájanie PDF (pypdf): na Windowse nie je pdfunite. HEIC číta systém Windowsu (rozšírenia
    # z Microsoft Store) – vlastný kodek HEVC sa nepribaľuje (patenty, GPL kodéru x265).
    hiddenimports=["pypdf", "truststore", "rsc_trash"],
    excludes=["tkinter", "pytest", "PyInstaller", "PIL", "pillow_heif"],
    noarchive=False,
)
pyz = PYZ(a.pure)
exe = EXE(pyz, a.scripts, [], exclude_binaries=True, name="Rsync Commander", console=False,
          icon=str(Path(SPECPATH) / "build" / "rsync-commander.ico"))
# rscc: príkazy bez rozhrania potrebujú len štandardnú knižnicu, dvojpanelové rozhranie (rscc_tui) Textual
# z packaging/tui/requirements.txt. Textual, Rich a Pygments načítavajú časti až za behu – preto všetky podmoduly.
b = Analysis(
    [str(ROOT / "linux" / "rscc.py")],
    pathex=[str(ROOT / "linux")],
    datas=[(str(ROOT / "linux" / "l10n.json"), ".")] + collect_data_files("textual"),
    hiddenimports=["rscc_tui", "rsc_devices", "rsc_shred", "rsc_trash", "rsc_wipe", "rsc_label", "rsc_backup", "rsc_paths", "rsc_info", "rsc_mkv", "rsc_toolupdates", "rsc_pdf", "rsc_translate", "rsc_translate_media", "rsc_transcribe", "rsc_cloud", "rsc_cloudui", "rsc_cast", "rsc_tips", "rsc_features", "rscc_mcp", "truststore"] + collect_submodules("textual") + collect_submodules("rich")
    + collect_submodules("pygments"),
    excludes=["tkinter", "pytest", "PyInstaller", "PIL", "pillow_heif", "PySide6", "shiboken6", "cryptography", "pypdf"],
    noarchive=False,
)
rscc_pyz = PYZ(b.pure)
rscc = EXE(rscc_pyz, b.scripts, [], exclude_binaries=True, name="rscc", console=True,
           icon=str(Path(SPECPATH) / "build" / "rsync-commander.ico"))
coll = COLLECT(exe, a.binaries, a.datas, rscc, b.binaries, b.datas, name="Rsync Commander")
# Prenosná verzia len pre terminál (rscc aj s dvojpanelovým rozhraním, bez okna, Qt a cryptography): vlastný priečinok.
coll_cli = COLLECT(rscc, b.binaries, b.datas, name="rscc")
