"""Informácia o aktualizácii a podpis v AppImage a súbor .zsync (pre AppImageUpdate, AppManager a pod.).

    appimage_update.py embed RUNTIME CIEĽ TEXT     kópia runtime s textom v sekcii ELF .upd_info
    appimage_update.py show SÚBOR [SEKCIA]         vypíše text zo sekcie (.upd_info, .sha256_sig, .sig_key)
    appimage_update.py digest SÚBOR                text na podpis: SHA-256 súboru s vynulovanými sekciami podpisu
    appimage_update.py sign SÚBOR CIEĽ PODPIS KĽÚČ kópia s podpisom a verejným kľúčom (oba ASCII armor)
    appimage_update.py check APPIMAGE ZSYNC [KĽÚČ] .zsync patrí k tomuto súboru a súbor naň odkazuje (inak kód 1); s KĽÚČOM
                                                   (binárny verejný kľúč) musí súbor niesť aj podpis a práve tento kľúč.
                                                   Samotný podpis overuje gpgv v appimage-sign.sh.
    appimage_update.py --selftest

Runtime má pre ne pripravené miesto (sekcie plné núl), takže sa dĺžka súboru ani posunutie obrazu nemení.
"""
import base64
import fnmatch
import hashlib
import os
import struct
import sys

UPDATE = b".upd_info"
SIGNATURE = b".sha256_sig"
KEY = b".sig_key"


class Problem(Exception):
    pass


def section(data: bytes, name: bytes = UPDATE) -> tuple[int, int]:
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


def embed(data: bytes, text: str, name: bytes = UPDATE) -> bytes:
    raw = text.encode("ascii")
    offset, length = section(data, name)
    if not raw or len(raw) >= length:
        raise Problem(f"text má {len(raw)} bajtov, miesto je na {length - 1}")
    if data[offset:offset + length].strip(b"\0"):
        raise Problem(f"sekcia {name.decode()} už nie je prázdna")
    return data[:offset] + raw.ljust(length, b"\0") + data[offset + length:]


def show(data: bytes, name: bytes = UPDATE) -> str:
    offset, length = section(data, name)
    return data[offset:offset + length].split(b"\0", 1)[0].decode("ascii", "replace")


def digest(data: bytes) -> str:
    """SHA-256, ktorý podľa špecifikácie AppImage podpisuje vydavateľ: sekcie podpisu a kľúča sa berú ako nuly."""
    for name in (SIGNATURE, KEY):
        offset, length = section(data, name)
        data = data[:offset] + bytes(length) + data[offset + length:]
    return hashlib.sha256(data).hexdigest()


def armored(text: str, kind: str) -> bytes:
    """Obsah bloku ASCII armor (bez kontrolného súčtu CRC24)."""
    lines = text.strip().splitlines()
    if len(lines) < 4 or lines[0] != f"-----BEGIN PGP {kind}-----" or lines[-1] != f"-----END PGP {kind}-----" or "" not in lines:
        raise Problem(f"chýba blok PGP {kind}")
    try:
        return base64.b64decode("".join(line for line in lines[lines.index("") + 1:-1] if not line.startswith("=")), validate=True)
    except ValueError:
        raise Problem(f"poškodený blok PGP {kind}") from None


def sign(data: bytes, signature: str, key: str) -> bytes:
    armored(signature, "SIGNATURE")
    armored(key, "PUBLIC KEY BLOCK")
    return embed(embed(data, signature, SIGNATURE), key, KEY)


def zsync_header(data: bytes) -> dict[str, str]:
    """Hlavička .zsync: riadky „Kľúč: hodnota“ po prázdny riadok (za ním sú binárne súčty blokov)."""
    head, separator, _rest = data.partition(b"\n\n")
    if not separator or not head.startswith(b"zsync:"):
        raise Problem("nie je to súbor .zsync")
    return dict(line.split(": ", 1) for line in head.decode("utf-8", "replace").split("\n") if ": " in line)


def check(image_path: str, zsync_path: str, key_path: str | None = None) -> str:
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
    if key_path is not None:
        if not show(image, SIGNATURE):
            raise Problem(f"{name} nie je podpísaný (scripts/linux/appimage-sign.sh)")
        armored(show(image, SIGNATURE), "SIGNATURE")
        if armored(show(image, KEY), "PUBLIC KEY BLOCK") != open(key_path, "rb").read():
            raise Problem(f"{name} nesie iný verejný kľúč ako {key_path}")
    return text


def sample(update: int = 1024, signature: int = 1024, key: int = 8192) -> bytes:
    """Malý ELF s prázdnymi sekciami ako runtime AppImage (pre testy)."""
    sections = ((UPDATE, update), (SIGNATURE, signature), (KEY, key))
    names, rows, offset = b"\0", [(0, 0, 0, 0, 0, 0)], 64
    for name, length in sections:
        rows.append((len(names), 1, 0, 0, offset, length))
        names += name + b"\0"
        offset += length
    rows.append((0, 3, 0, 0, offset, len(names)))
    header = b"\x7fELF\x02\x01".ljust(0x28, b"\0") + struct.pack("<Q", offset + len(names)) + bytes(10)
    header += struct.pack("<HHH", 64, len(rows), len(rows) - 1)
    return header.ljust(64, b"\0") + bytes(offset - 64) + names + b"".join(struct.pack("<IIQQQQ", *row).ljust(64, b"\0") for row in rows)


def selftest() -> int:
    import tempfile

    def fails(call, *arguments) -> bool:
        try:
            call(*arguments)
        except Problem:
            return True
        return False

    good = "gh-releases-zsync|owner|repo|latest|app-*-x86_64.AppImage.zsync"
    elf = sample
    ready = embed(elf(), good)
    public = b"\x98public key"
    block = "-----BEGIN PGP {0}-----\n\n{1}\n=abcd\n-----END PGP {0}-----\n"
    signature = block.format("SIGNATURE", base64.b64encode(b"signature").decode())
    signed = sign(ready + b"image", signature, block.format("PUBLIC KEY BLOCK", base64.b64encode(public).decode()))
    results = [("text sa vloží a prečíta, dĺžka ostane", show(ready) == good and len(ready) == len(elf())),
               ("prázdna sekcia = prázdny text", show(elf()) == ""),
               ("pridlhý text, prázdny text a druhé vloženie sa odmietnu",
                fails(embed, elf(), "x" * 1024) and fails(embed, elf(), "") and fails(embed, ready, good)),
               ("cudzí a odrezaný súbor sa odmietne", fails(show, b"#!/bin/sh\n") and fails(show, elf()[:200])),
               ("podpis nemení dĺžku ani podpisovaný súčet; druhý podpis sa odmietne",
                len(signed) == len(ready + b"image") and digest(signed) == digest(ready + b"image") == hashlib.sha256(ready + b"image").hexdigest()
                and show(signed, SIGNATURE) == signature and fails(sign, signed, signature, signature)),
               ("podpisovaný súčet závisí od obsahu aj od informácie o aktualizácii",
                len({digest(ready + b"image"), digest(ready + b"imagE"), digest(elf() + b"image")}) == 3),
               ("podpis v zlom tvare sa odmietne", fails(sign, ready, "text", signature))]
    with tempfile.TemporaryDirectory(prefix="rsc-appimage-update-") as folder:
        path = os.path.join(folder, "app-1.0-x86_64.AppImage")

        def case(image: bytes, zsync_name: str = "app-1.0-x86_64.AppImage.zsync", key: bytes | None = None, **changes: str) -> bool:
            open(path, "wb").write(image)
            header = {"zsync": "0.6.2", "Filename": os.path.basename(path), "Length": str(len(image)), "URL": os.path.basename(path),
                      "SHA-1": hashlib.sha1(image).hexdigest(), **changes}
            zsync = os.path.join(folder, zsync_name)
            open(zsync, "wb").write("".join(f"{k}: {v}\n" for k, v in header.items()).encode() + b"\n\x00\xff\n\n\x01")
            open(os.path.join(folder, "key.gpg"), "wb").write(key or b"")
            return not fails(check, path, zsync, os.path.join(folder, "key.gpg") if key else None)
        results += [("správna dvojica prejde", case(ready + b"image")),
                    ("iný obsah neprejde", not case(ready + b"image", **{"SHA-1": "0" * 40})),
                    ("iná adresa neprejde", not case(ready + b"image", URL="https://example.org/other.AppImage")),
                    ("AppImage bez informácie neprejde", not case(elf() + b"image")),
                    ("meno mimo vzoru neprejde", not case(ready + b"image", "other.zsync")),
                    ("podpísaný súbor so správnym kľúčom prejde", case(signed, key=public)),
                    ("nepodpísaný súbor a cudzí kľúč neprejdú", not case(ready + b"image", key=public) and not case(signed, key=b"other"))]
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
            case ["show", path, name]:
                print(show(open(path, "rb").read(), name.encode()))
            case ["digest", path]:
                print(digest(open(path, "rb").read()), end="")
            case ["sign", path, target, signature, key]:
                data = sign(open(path, "rb").read(), open(signature, encoding="ascii").read(), open(key, encoding="ascii").read())
                open(target, "wb").write(data)
            case ["check", image, zsync]:
                print(check(image, zsync))
            case ["check", image, zsync, key]:
                print(check(image, zsync, key))
            case _:
                print(__doc__, file=sys.stderr)
                return 2
    except (Problem, OSError) as error:
        print(f"appimage_update: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
