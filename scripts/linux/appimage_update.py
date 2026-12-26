"""Informácia o aktualizácii a podpis v AppImage a súbor .zsync (pre AppImageUpdate, AppManager a pod.).

    appimage_update.py embed RUNTIME CIEĽ TEXT     kópia runtime s textom v sekcii ELF .upd_info
    appimage_update.py show SÚBOR [SEKCIA]         vypíše text zo sekcie (.upd_info, .sha256_sig, .sig_key)
    appimage_update.py digest SÚBOR                text na podpis: SHA-256 súboru s vynulovanými sekciami podpisu
    appimage_update.py sign SÚBOR CIEĽ PODPIS KĽÚČ kópia s podpisom a verejným kľúčom (oba ASCII armor)
    appimage_update.py check APPIMAGE ZSYNC [KĽÚČ] .zsync patrí k tomuto súboru a súbor naň odkazuje (inak kód 1); s KĽÚČOM
                                                   (binárny verejný kľúč) musí súbor niesť práve tento kľúč a platný podpis ním
                                                   (Ed25519; overuje OpenSSL 3, takže stačí aj Mac bez gpg).
    appimage_update.py --selftest

Runtime má pre ne pripravené miesto (sekcie plné núl), takže sa dĺžka súboru ani posunutie obrazu nemení.
"""
import base64
import fnmatch
import hashlib
import os
import shutil
import struct
import subprocess
import sys
import tempfile

UPDATE = b".upd_info"
SIGNATURE = b".sha256_sig"
KEY = b".sig_key"
ED25519 = bytes([22, 9]) + bytes.fromhex("2b06010401da470f01")   # algoritmus EdDSA a krivka v pakete kľúča OpenPGP
# Skúšobný kľúč a podpis z gpg 2.4 (jednorazový, súkromná časť neexistuje) pre sample() s textom SAMPLE_UPDATE; len pre testy.
SAMPLE_UPDATE = "gh-releases-zsync|owner|repo|latest|*-x86_64.AppImage.zsync"
SAMPLE_KEY = ("mDMEay/9ABYJKwYBBAHaRw8BAQdAQkkWJYxhVsZcKd78pKojdONJig1a2EzIOn18oeZkguK0CnJzYyBzYW1wbGWIkwQTFgoAOxYh"
              "BBUk4ZZrepH6OE2TGhQDpC7vopYfBQJrL/0AAhsDBQsJCAcCAiICBhUKCQgLAgQWAgMBAh4HAheAAAoJEBQDpC7vopYfS+QA/18F"
              "By4UJD3sqWmoRf38W4yF/AtVNzmmTWxounoHlFj4AP4gRTwxz3rT54aeoTv9qsmWPJ8YkFRRuVVa8Y61AmtHDA==")
SAMPLE_SIGNATURE = ("iHUEABYKAB0WIQQVJOGWa3qR+jhNkxoUA6Qu76KWHwUCay/9AAAKCRAUA6Qu76KWHxRhAQCOoslff5AqMcXwHMFZ8WqqjgtxTrYY"
                    "qWlUVKORByfq9AEA2X/s6rQkL/urkQ1LAGoKMv1GANvA0EFOrLUj/hFWBg0=")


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


def packet(data: bytes, kind: int) -> bytes:
    """Telo prvého paketu OpenPGP; musí byť daného druhu (2 podpis, 6 verejný kľúč). Čiastočné dĺžky sa nepodporujú."""
    first = data[0]
    if first & 0x40:
        tag, size, start = first & 0x3F, data[1], 2
        if size >= 192:
            if size >= 224:
                raise Problem("nepodporovaná dĺžka paketu OpenPGP")
            size, start = ((size - 192) << 8) + data[2] + 192, 3
    else:
        width = {0: 1, 1: 2, 2: 4}.get(first & 3, 0)
        tag, size, start = (first >> 2) & 0x0F, int.from_bytes(data[1:1 + width], "big"), 1 + width
    if not first & 0x80 or tag != kind or not size or start + size > len(data):
        raise Problem("neočakávaný paket OpenPGP")
    return data[start:start + size]


def number(data: bytes, start: int) -> tuple[bytes, int]:
    """Číslo MPI od `start`: (bajty, koniec)."""
    end = start + 2 + (int.from_bytes(data[start:start + 2], "big") + 7) // 8
    if start + 2 > len(data) or end > len(data):
        raise Problem("poškodené číslo v podpise alebo kľúči")
    return data[start + 2:end], end


def verify(message: bytes, signature: bytes, key: bytes) -> None:
    """Overí oddelený podpis OpenPGP v4 (EdDSA, SHA-256/512) hlavným kľúčom z `key`; všetko ostatné sa odmietne."""
    try:
        public = packet(key, 6)
        head = public[:5 + len(ED25519)]
        if head[0] != 4 or head[5:] != ED25519:
            raise Problem("verejný kľúč nie je Ed25519")
        point, _end = number(public, len(head))
        body = packet(signature, 2)
        version, form, algorithm, hash_id = body[:4]
        name = {8: "sha256", 10: "sha512"}.get(hash_id)
        if (version, form, algorithm) != (4, 0, 22) or name is None or len(point) != 33 or point[0] != 0x40:
            raise Problem("nepodporovaný druh podpisu")
        end = 6 + int.from_bytes(body[4:6], "big")
        hashed = hashlib.new(name, message + body[:end] + b"\x04\xff" + struct.pack(">I", end)).digest()
        end += 2 + int.from_bytes(body[end:end + 2], "big")
        if body[end:end + 2] != hashed[:2]:
            raise Problem("podpis nesedí")
        r, position = number(body, end + 2)
        s, _end = number(body, position)
    except (IndexError, ValueError, struct.error):
        raise Problem("poškodený podpis alebo kľúč") from None
    if len(r) > 32 or len(s) > 32:
        raise Problem("poškodený podpis")
    openssl = shutil.which("/opt/homebrew/bin/openssl") or shutil.which("openssl")
    if not openssl:
        raise Problem("chýba openssl, podpis sa nedá overiť")
    with tempfile.TemporaryDirectory(prefix="rsc-appimage-verify-") as folder:
        paths = [os.path.join(folder, name) for name in ("key", "message", "signature")]
        for path, content in zip(paths, (bytes.fromhex("302a300506032b6570032100") + point[1:], hashed, r.rjust(32, b"\0") + s.rjust(32, b"\0"))):
            with open(path, "wb") as file:
                file.write(content)
        result = subprocess.run([openssl, "pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER", "-inkey", paths[0],
                                 "-in", paths[1], "-sigfile", paths[2]], capture_output=True, timeout=60)
    if result.returncode != 0:
        raise Problem("podpis nesedí")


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
        key = open(key_path, "rb").read()
        if armored(show(image, KEY), "PUBLIC KEY BLOCK") != key:
            raise Problem(f"{name} nesie iný verejný kľúč ako {key_path}")
        verify(digest(image).encode(), armored(show(image, SIGNATURE), "SIGNATURE"), key)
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


def block(kind: str, content: str) -> str:
    return f"-----BEGIN PGP {kind}-----\n\n{content}\n-----END PGP {kind}-----\n"


def signed_sample() -> bytes:
    """Skúšobný AppImage s platným podpisom kľúčom SAMPLE_KEY."""
    return sign(embed(sample(), SAMPLE_UPDATE), block("SIGNATURE", SAMPLE_SIGNATURE), block("PUBLIC KEY BLOCK", SAMPLE_KEY))


def selftest() -> int:
    def fails(call, *arguments) -> bool:
        try:
            call(*arguments)
        except Problem:
            return True
        return False

    good = "gh-releases-zsync|owner|repo|latest|app-*-x86_64.AppImage.zsync"
    elf = sample
    ready = embed(elf(), good)
    public, proof = base64.b64decode(SAMPLE_KEY), base64.b64decode(SAMPLE_SIGNATURE)
    signature = block("SIGNATURE", SAMPLE_SIGNATURE)
    signed = sign(ready + b"image", signature, block("PUBLIC KEY BLOCK", SAMPLE_KEY))   # podpis patrí inému obsahu
    genuine = signed_sample()
    text = digest(genuine).encode()
    broken = [proof[:i] + bytes([proof[i] ^ 1]) + proof[i + 1:] for i in (3, 4, 12, len(proof) - 1, len(proof) - 40)]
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
               ("podpis v zlom tvare sa odmietne", fails(sign, ready, "text", signature)),
               ("podpis z gpg sa overí", not fails(verify, text, proof, public)),
               ("iný text, pozmenený, odrezaný a prázdny podpis a iný kľúč neprejdú",
                fails(verify, text + b"0", proof, public) and all(fails(verify, text, item, public) for item in broken)
                and all(fails(verify, text, proof[:n], public) for n in (0, 1, 10, 60)) and fails(verify, text, proof, public[:20])
                and fails(verify, text, proof, public.replace(public[25:30], bytes(5), 1)))]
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
                    ("podpísaný súbor so správnym kľúčom prejde", case(genuine, key=public)),
                    ("nepodpísaný súbor, cudzí kľúč a podpis iného obsahu neprejdú",
                     not case(ready + b"image", key=public) and not case(genuine, key=b"other") and not case(signed, key=public))]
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
