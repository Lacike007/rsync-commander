"""Informácia o aktualizácii v AppImage a súbor .zsync (pre AppImageUpdate, AppManager a pod.).

    appimage_update.py embed RUNTIME CIEĽ TEXT     kópia runtime s textom v sekcii ELF .upd_info
    appimage_update.py show SÚBOR                  vypíše text zo sekcie .upd_info
    appimage_update.py check APPIMAGE ZSYNC        .zsync patrí k tomuto súboru a súbor naň odkazuje (inak kód 1)
    appimage_update.py --selftest

Runtime má pre text pripravené miesto (1024 bajtov núl), takže sa dĺžka súboru ani posunutie obrazu nemení.
"""
import fnmatch
import hashlib
import os
import struct
import sys

SECTION = b".upd_info"


class Problem(Exception):
    pass


def section(data: bytes, name: bytes = SECTION) -> tuple[int, int]:
    """(posunutie, veľkosť) sekcie v 64-bitovom little-endian ELF."""
    if data[:6] != b"\x7fELF\x02\x01" or len(data) < 64:
        raise Problem("nie je to 64-bitový súbor ELF")
    table = struct.unpack_from("<Q", data, 0x28)[0]
    size, count, names = struct.unpack_from("<HHH", data, 0x3A)
    try:
        headers = [struct.unpack_from("<IIQQQQ", data, table + i * size) for i in range(count)]
        start = headers[names][4]
        for title, _type, _flags, _address, offset, length in headers:
            begin = start + title
            if data[begin:begin + len(name) + 1] == name + b"\0":
                if offset + length > len(data):
                    break
                return offset, length
    except (struct.error, IndexError):
        pass
    raise Problem(f"chýba sekcia {name.decode()}")


def embed(data: bytes, text: str) -> bytes:
    raw = text.encode("ascii")
    offset, length = section(data)
    if not raw or len(raw) >= length:
        raise Problem(f"text má {len(raw)} bajtov, miesto je na {length - 1}")
    if data[offset:offset + length].strip(b"\0"):
        raise Problem("sekcia .upd_info už nie je prázdna")
    return data[:offset] + raw.ljust(length, b"\0") + data[offset + length:]


def show(data: bytes) -> str:
    offset, length = section(data)
    return data[offset:offset + length].split(b"\0", 1)[0].decode("ascii", "replace")


def zsync_header(data: bytes) -> dict[str, str]:
    """Hlavička .zsync: riadky „Kľúč: hodnota“ po prázdny riadok (za ním sú binárne súčty blokov)."""
    head, separator, _rest = data.partition(b"\n\n")
    if not separator or not head.startswith(b"zsync:"):
        raise Problem("nie je to súbor .zsync")
    return dict(line.split(": ", 1) for line in head.decode("utf-8", "replace").split("\n") if ": " in line)


def check(image_path: str, zsync_path: str) -> str:
    image = open(image_path, "rb").read()
    header = zsync_header(open(zsync_path, "rb").read())
    name = os.path.basename(image_path)
    # Adresa je len meno súboru: číta sa vedľa .zsync, teda z toho istého vydania.
    for key, expected in (("Filename", name), ("URL", name), ("Length", str(len(image))), ("SHA-1", hashlib.sha1(image).hexdigest())):
        if header.get(key) != expected:
            raise Problem(f".zsync nepatrí k {name}: {key} je {header.get(key)!r}, má byť {expected!r}")
    text = show(image)
    parts = text.split("|")
    if len(parts) != 5 or parts[0] != "gh-releases-zsync" or not all(parts):
        raise Problem(f"informácia o aktualizácii v {name} chýba alebo má zlý tvar: {text!r}")
    if not fnmatch.fnmatchcase(os.path.basename(zsync_path), parts[4]):
        raise Problem(f"meno {os.path.basename(zsync_path)} nesedí so vzorom {parts[4]}")
    return text


def selftest() -> int:
    import tempfile
    names = b"\0.upd_info\0.shstrtab\0"

    def elf(length: int = 64) -> bytes:
        body = bytes(length) + names
        table = 64 + len(body)
        header = b"\x7fELF\x02\x01".ljust(0x28, b"\0") + struct.pack("<Q", table) + bytes(10) + struct.pack("<HHH", 64, 3, 2)
        rows = [(0, 0, 0, 0, 0, 0), (1, 1, 0, 0, 64, length), (11, 3, 0, 0, 64 + length, len(names))]
        return header.ljust(64, b"\0") + body + b"".join(struct.pack("<IIQQQQ", *row).ljust(64, b"\0") for row in rows)

    def fails(call, *arguments) -> bool:
        try:
            call(*arguments)
        except Problem:
            return True
        return False

    good = "gh-releases-zsync|owner|repo|latest|app-*-x86_64.AppImage.zsync"
    ready = embed(elf(), good)
    results = [("text sa vloží a prečíta, dĺžka ostane", show(ready) == good and len(ready) == len(elf())),
               ("prázdna sekcia = prázdny text", show(elf()) == ""),
               ("pridlhý text, prázdny text a druhé vloženie sa odmietnu",
                fails(embed, elf(), "x" * 64) and fails(embed, elf(), "") and fails(embed, ready, good)),
               ("cudzí a odrezaný súbor sa odmietne", fails(show, b"#!/bin/sh\n") and fails(show, elf()[:200]))]
    with tempfile.TemporaryDirectory(prefix="rsc-appimage-update-") as folder:
        path = os.path.join(folder, "app-1.0-x86_64.AppImage")

        def case(image: bytes, zsync_name: str = "app-1.0-x86_64.AppImage.zsync", **changes: str) -> bool:
            open(path, "wb").write(image)
            header = {"zsync": "0.6.2", "Filename": os.path.basename(path), "Length": str(len(image)), "URL": os.path.basename(path),
                      "SHA-1": hashlib.sha1(image).hexdigest(), **changes}
            zsync = os.path.join(folder, zsync_name)
            open(zsync, "wb").write("".join(f"{k}: {v}\n" for k, v in header.items()).encode() + b"\n\x00\xff\n\n\x01")
            return not fails(check, path, zsync)
        results += [("správna dvojica prejde", case(ready + b"image")),
                    ("iný obsah neprejde", not case(ready + b"image", **{"SHA-1": "0" * 40})),
                    ("iná adresa neprejde", not case(ready + b"image", URL="https://example.org/other.AppImage")),
                    ("AppImage bez informácie neprejde", not case(elf() + b"image")),
                    ("meno mimo vzoru neprejde", not case(ready + b"image", "other.zsync"))]
    for title, passed in results:
        print(("ok    " if passed else "FAIL  ") + title)
    return 0 if all(passed for _title, passed in results) else 1


def main(arguments: list[str]) -> int:
    try:
        match arguments:
            case ["--selftest"]:
                return selftest()
            case ["embed", runtime, target, text]:
                data = embed(open(runtime, "rb").read(), text)
                open(target, "wb").write(data)
            case ["show", path]:
                print(show(open(path, "rb").read()))
            case ["check", image, zsync]:
                print(check(image, zsync))
            case _:
                print(__doc__, file=sys.stderr)
                return 2
    except (Problem, OSError) as error:
        print(f"appimage_update: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
