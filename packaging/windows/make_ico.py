"""Ikona appky pre Windows (.ico so všetkými veľkosťami) z docs/icon.png – tá istá ako na macOS a Linuxe.

    python packaging/windows/make_ico.py docs/icon.png packaging/windows/build/rsync-commander.ico

Zmenšuje Qt (PySide6 je v zostavení aj tak), netreba žiadny ďalší balík. Každá veľkosť je v .ico uložená ako PNG.
"""
import struct
import sys
from pathlib import Path

from PySide6.QtCore import QBuffer, QIODevice, Qt
from PySide6.QtGui import QImage

SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)


def png(image: QImage, size: int) -> bytes:
    scaled = image.scaled(size, size, Qt.AspectRatioMode.IgnoreAspectRatio, Qt.TransformationMode.SmoothTransformation)
    buffer = QBuffer()
    buffer.open(QIODevice.OpenModeFlag.WriteOnly)
    if not scaled.convertToFormat(QImage.Format.Format_RGBA8888).save(buffer, "PNG"):
        sys.exit(f"make_ico: veľkosť {size} sa nedá uložiť ako PNG")
    return bytes(buffer.data())


def ico(images: list[tuple[int, bytes]]) -> bytes:
    """Hlavička ICONDIR, záznamy ICONDIRENTRY (rozmer 256 sa zapisuje ako 0) a za nimi obrázky."""
    offset = 6 + 16 * len(images)
    entries, data = b"", b""
    for size, content in images:
        entries += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(content), offset + len(data))
        data += content
    return struct.pack("<HHH", 0, 1, len(images)) + entries + data


def main() -> None:
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    image = QImage(str(source))
    if image.isNull():
        sys.exit(f"make_ico: {source} sa nedá načítať")
    image = image.convertToFormat(QImage.Format.Format_ARGB32_Premultiplied)   # bez tmavých okrajov pri zmenšení
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(ico([(size, png(image, size)) for size in SIZES]))
    print(target)


main()
