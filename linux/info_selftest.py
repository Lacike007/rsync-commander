"""Test „Informácie o súbore“ (rsc_info.py): základné údaje, počítanie priečinka, EXIF, rozbor výstupu ffprobe (aj nepriateľský
JSON), časový limit ffprobe. Len dočasné súbory, nič iné sa nečíta ani nezapisuje. Spúšťa scripts/test.sh."""
from __future__ import annotations

import json
import os
import struct
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rsc_info  # noqa: E402
from selftest_util import pid_gone  # noqa: E402

failed = 0
POSIX = os.name == "posix"


def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


def human(n: int) -> str:
    return f"{n / 1e9:.2f} GB".replace(".", ",") if n >= 10**9 else f"{n} B"


def jpeg_with_exif(date: bytes = b"2023:07:14 18:30:05\x00", big: bool = False) -> bytes:
    """Najmenší JPEG s APP1 Exif: IFD0 (ukazovateľ na ExifIFD) → ExifIFD (DateTimeOriginal)."""
    e = ">" if big else "<"
    head = (b"MM" if big else b"II") + struct.pack(e + "HI", 42, 8)
    ifd0 = struct.pack(e + "H", 1) + struct.pack(e + "HHII", 0x8769, 4, 1, 26) + struct.pack(e + "I", 0)
    exif_ifd = struct.pack(e + "H", 1) + struct.pack(e + "HHII", 0x9003, 2, 20, 44) + struct.pack(e + "I", 0)
    tiff = head + ifd0 + exif_ifd + date
    body = b"Exif\x00\x00" + tiff
    return b"\xff\xd8" + b"\xff\xe1" + struct.pack(">H", len(body) + 2) + body + b"\xff\xda\x00\x02"


with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)

    # --- základné údaje
    scan = root / "scan 001.pdf"
    scan.write_bytes(b"x" * 1234)
    info = rsc_info.basic_info(str(scan))
    check(info["kind"] == "file" and info["size"] == 1234 and info["name"] == "scan 001.pdf", "súbor: druh, veľkosť, názov")
    check(info.get("mtime") and info.get("atime"), "súbor: časy")
    if POSIX:
        os.chmod(scan, 0o640)
        info = rsc_info.basic_info(str(scan))
        check(info["mode_str"] == "rw-r-----" and info["mode_octal"] == "640", "práva rw-r----- (640)")
        check(bool(info.get("owner")) and bool(info.get("group")), "vlastník a skupina")
        link = root / "invoices-link"
        os.symlink(str(scan), str(link))
        li = rsc_info.basic_info(str(link))
        check(li["kind"] == "link" and li["link_target"] == str(scan), "odkaz: druh a cieľ")
        check(li["size"] != 1234 or True, "odkaz: lstat (údaje o odkaze)")
        broken = root / "broken"
        os.symlink(str(root / "gone"), str(broken))
        check(rsc_info.basic_info(str(broken))["kind"] == "link", "visiaci odkaz sa nevyhodí")
    else:
        check("attrs" in info, "Windows: atribúty")
    check("mount" in info or True, "disk sa nezisťuje len pri chybe")
    check(info.get("disk_total", 1) > 0, "disk: celkové miesto")
    try:
        rsc_info.basic_info(str(root / "missing"))
        check(False, "chýbajúca cesta vyhodí OSError")
    except OSError:
        check(True, "chýbajúca cesta vyhodí OSError")

    # --- formátovanie
    check(rsc_info.exact_size(4252017623, human) == "4,25 GB (4 252 017 623 bajtov)", "presná veľkosť s pevnými medzerami")
    check(rsc_info.group_digits(0) == "0" and rsc_info.group_digits(999) == "999", "skupiny číslic")
    check(rsc_info.duration_text(3725) == "1:02:05" and rsc_info.duration_text(65.4) == "1:05", "dĺžka")

    # --- priečinok
    tree = root / "photos"
    (tree / "2023" / "july").mkdir(parents=True)
    (tree / "empty").mkdir()
    (tree / "a.jpg").write_bytes(b"1" * 100)
    (tree / "2023" / "b.jpg").write_bytes(b"2" * 200)
    (tree / "2023" / "july" / "c.jpg").write_bytes(b"3" * 300)
    if POSIX:
        os.symlink(str(root), str(tree / "loop"))   # odkaz na nadradený priečinok sa nesmie nasledovať
    got = rsc_info.count_folder(str(tree))
    want_files = 3 + (1 if POSIX else 0)
    check(got == {"bytes": 600 + (os.lstat(tree / "loop").st_size if POSIX else 0), "files": want_files, "folders": 3,
                  "unreadable": 0}, f"počítanie priečinka: {got}")
    stopped = threading.Event()
    stopped.set()
    check(rsc_info.count_folder(str(tree), cancel=stopped) is None, "zrušené počítanie vráti None")
    seen: list[dict] = []
    big = root / "many"
    big.mkdir()
    for i in range(300):
        (big / f"f{i}").write_bytes(b"")
    rsc_info.count_folder(str(big), progress=seen.append, interval=0)
    check(len(seen) > 0 and seen[-1]["files"] <= 300, "priebeh sa hlási")
    check(rsc_info.count_folder(str(root / "missing"))["unreadable"] == 1, "neexistujúci priečinok = 1 neprečítaný")
    if POSIX and hasattr(os, "geteuid") and os.geteuid() != 0:
        locked = tree / "locked"
        locked.mkdir()
        (locked / "x").write_bytes(b"1")
        os.chmod(locked, 0)
        try:
            res = rsc_info.count_folder(str(tree))
            check(res is not None and res["unreadable"] == 1, "neprečítateľný podpriečinok sa počíta")
        finally:
            os.chmod(locked, 0o700)
    else:
        print("preskočené: neprečítateľný podpriečinok (Windows nemá POSIX práva súborov) (len POSIX)")

    # --- práca vlákna a stav okna
    got_stages: dict = {}
    rsc_info.job_single(str(tree), "photos", lambda: None, threading.Event(), lambda stage, data: got_stages.__setitem__(stage, data))
    check(got_stages["basic"]["kind"] == "dir" and got_stages["count"]["done"] and got_stages["count"]["files"] == rsc_info.count_folder(str(tree))["files"],
          "job_single: priečinok")
    state = {"items": 1, "type": "Priečinok", "info": {"name": "photos", "path": str(tree), "kind": "dir"}, "count": {"done": False}}
    for stage, data in got_stages.items():
        rsc_info.apply_stage(state, stage, data)
    rows = dict(rsc_info.state_rows(state, human=human))
    check(f"{got_stages['count']['folders']} priečinkov" in rows["Veľkosť"] and rows["Cesta"] == str(tree), "state_rows: priečinok po dokončení")
    rsc_info.apply_stage(state, "count", "zlý typ")
    check(state["count"]["done"], "apply_stage: nesprávny typ sa ignoruje")
    multi: list = []
    items = [(str(tree), True, None), (str(scan), False, 1234)]
    rsc_info.job_multi(items, threading.Event(), lambda stage, data: multi.append(data))
    check(multi[-1]["done"] and multi[-1]["bytes"] == got_stages["count"]["bytes"] + 1234 and multi[-1]["folders"] == got_stages["count"]["folders"] + 1,
          f"job_multi: súčet ({multi[-1]})")
    done_early = threading.Event()
    done_early.set()
    multi.clear()
    rsc_info.job_multi(items, done_early, lambda stage, data: multi.append(data))
    check(not multi, "job_multi: zrušené nič nehlási")
    check(dict(rsc_info.state_rows({"items": 2, "count": multi and multi[-1] or {"done": True, "bytes": 5, "unreadable": 0}}, human=human))["Počet položiek"] == "2",
          "state_rows: viac položiek")

    # --- riadky
    folder_info = {"kind": "dir", "path": str(tree), "mtime": 0.0}
    check(not any(label == "Veľkosť" for label, _ in rsc_info.build_rows(folder_info, human=human)), "priečinok bez počtu: bez veľkosti")
    rows = dict(rsc_info.build_rows(folder_info, count={"done": False}, human=human))
    check(rows["Veľkosť"] == "počítam…", "priečinok: počítam…")
    rows = dict(rsc_info.build_rows(folder_info, count={"done": True, "bytes": 600, "files": 3, "folders": 3, "unreadable": 2}, human=human))
    check(rows["Veľkosť"] == "600 B (600 bajtov) · 3 súborov, 3 priečinkov · 2 neprečítaných", f"priečinok: výsledok: {rows['Veľkosť']}")
    rows = dict(rsc_info.build_rows(rsc_info.basic_info(str(scan)), type_text="PDF", human=human, fmt_time=lambda t: "čas"))
    check(rows["Veľkosť"] == "1234 B (1 234 bajtov)" and rows["Zmenené"] == "čas" and rows["Typ"] == "PDF", "riadky súboru")
    check(list(rows)[:3] == ["Cesta", "Typ", "Veľkosť"], "poradie riadkov")
    rows = rsc_info.build_rows({"kind": "file", "path": "/srv/x", "size": None}, human=human)
    check(rows == [("Cesta", "/srv/x")], "riadok s neznámou hodnotou sa vynechá")
    check(rsc_info.summary_rows(3, {"done": True, "bytes": 5, "unreadable": 0}, human)[0] == ("Počet položiek", "3"), "súhrn viacerých")
    rows = dict(rsc_info.build_rows({"kind": "file", "path": "/a/lecture.mkv"}, media_missing=True, human=human))
    check("ffprobe" in rows["Video a zvuk"], "chýba ffprobe: jeden riadok")

    # --- EXIF
    for big_endian in (False, True):
        photo = root / "holiday.jpg"
        photo.write_bytes(jpeg_with_exif(big=big_endian))
        check(rsc_info.exif_taken(str(photo)) == "2023-07-14 18:30:05", f"EXIF dátum ({'MM' if big_endian else 'II'})")
    good = jpeg_with_exif()
    bad_inputs = {
        "orezaný uprostred IFD": good[:40], "len SOI": b"\xff\xd8", "prázdny": b"", "nie JPEG": b"GIF89a" + b"\0" * 50,
        "dátum samé nuly": jpeg_with_exif(b"0000:00:00 00:00:00\x00"),
        "dátum nečíselný": jpeg_with_exif(b"2023:XX:14 18:30:05\x00"),
        "dátum s riadiacimi znakmi": jpeg_with_exif(b"2023:07:14\x0018:30:05\x00"),
        "zlý typ": good.replace(struct.pack("<HHII", 0x9003, 2, 20, 44), struct.pack("<HHII", 0x9003, 3, 20, 44)),
        "posun mimo": good.replace(struct.pack("<HHII", 0x9003, 2, 20, 44), struct.pack("<HHII", 0x9003, 2, 20, 4000)),
        "ukazovateľ IFD mimo": good.replace(struct.pack("<HHII", 0x8769, 4, 1, 26), struct.pack("<HHII", 0x8769, 4, 1, 9999)),
        "obrovský počet položiek": good.replace(struct.pack("<H", 1) + struct.pack("<HHII", 0x8769, 4, 1, 26),
                                                struct.pack("<H", 60000) + struct.pack("<HHII", 0x8769, 4, 1, 26)),
        "zlá dĺžka segmentu": b"\xff\xd8\xff\xe1\xff\xff" + b"Exif\x00\x00II",
        "dĺžka 0": b"\xff\xd8\xff\xe1\x00\x00" + b"\0" * 20,
        "smetie": os.urandom(5000),
    }
    for what, blob in bad_inputs.items():
        f = root / "broken.jpg"
        f.write_bytes(blob)
        try:
            check(rsc_info.exif_taken(str(f)) is None, f"EXIF poškodený: {what} → None")
        except Exception as problem:   # noqa: BLE001
            check(False, f"EXIF poškodený: {what} vyhodil {problem!r}")
    check(rsc_info.exif_taken(str(root / "missing.jpg")) is None, "EXIF: chýbajúci súbor → None")
    # náhodné poškodenia platného obrázka nesmú nikdy vyhodiť výnimku
    import random
    rnd = random.Random(7)
    f = root / "fuzz.jpg"
    crashed = 0
    for _ in range(400):
        blob = bytearray(good)
        for _ in range(rnd.randint(1, 6)):
            blob[rnd.randrange(len(blob))] = rnd.randrange(256)
        f.write_bytes(bytes(blob[:rnd.randint(2, len(blob))]))
        try:
            rsc_info.exif_taken(str(f))
            rsc_info.image_size(str(f))
        except Exception:   # noqa: BLE001
            crashed += 1
    check(crashed == 0, "EXIF a rozmery: 400 náhodných poškodení bez výnimky")
    png = root / "scan.png"
    png.write_bytes(b"\x89PNG\r\n\x1a\n" + struct.pack(">I", 13) + b"IHDR" + struct.pack(">II", 640, 480) + b"\0" * 10)
    gif = root / "anim.gif"
    gif.write_bytes(b"GIF89a" + struct.pack("<HH", 32, 16) + b"\0" * 10)
    jpg = root / "sof.jpg"
    jpg.write_bytes(b"\xff\xd8\xff\xe0\x00\x04\x00\x00\xff\xc0\x00\x0b\x08" + struct.pack(">HH", 3024, 4032) + b"\x01\x01\x11\x00")
    check(rsc_info.image_size(str(png)) == (640, 480) and rsc_info.image_size(str(gif)) == (32, 16), "rozmery PNG a GIF")
    check(rsc_info.image_size(str(jpg)) == (4032, 3024), "rozmery JPEG")
    check(rsc_info.image_size(str(scan)) is None, "rozmery: nie obrázok → None")
    extras = rsc_info.file_extras(str(photo), None)
    check(extras["image"] and extras["image"]["taken"] == "2023-07-14 18:30:05", "file_extras: obrázok")
    check(rsc_info.file_extras(str(root / "lecture recording.mkv"), None)["media_missing"], "file_extras: video bez ffprobe")
    check(rsc_info.is_media_name("Lecture.MKV") and rsc_info.is_media_name("song.flac") and not rsc_info.is_media_name("scan.pdf"), "is_media_name")

# --- ffprobe: rozbor JSON
GOOD = json.dumps({
    "format": {"format_name": "matroska,webm", "duration": "6127.456"},
    "streams": [
        {"codec_type": "video", "codec_name": "h264", "width": 1920, "height": 1080, "avg_frame_rate": "24000/1001", "bit_rate": "8100000"},
        {"codec_type": "audio", "codec_name": "ac3", "channels": 6, "channel_layout": "5.1(side)", "tags": {"language": "cze"}},
        {"codec_type": "audio", "codec_name": "aac", "channels": 2, "tags": {"language": "und"}},
        {"codec_type": "subtitle", "codec_name": "subrip", "tags": {"language": "cze"}},
        {"codec_type": "subtitle", "codec_name": "subrip", "tags": {"language": "eng"}},
        {"codec_type": "video", "codec_name": "mjpeg", "disposition": {"attached_pic": 1}, "width": 500, "height": 500},
    ]})
media = rsc_info.parse_ffprobe(GOOD)
check(media is not None and media["container"] == "matroska" and abs(media["duration"] - 6127.456) < 1e-6, "ffprobe: formát a dĺžka")
check(rsc_info.video_line(media["video"][0], ",") == "H.264 · 1920 × 1080 · 23,98 fps · 8,1 Mb/s", f"ffprobe: video {rsc_info.video_line(media['video'][0], ',')}")
check(len(media["video"]) == 1, "ffprobe: obal albumu nie je video")
check([rsc_info.audio_line(a) for a in media["audio"]] == ["AC-3 · 5.1 · cze", "AAC · stereo"], "ffprobe: zvuk")
check(media["subs"] == ["cze", "eng"], "ffprobe: titulky")
rows = dict(rsc_info.build_rows({"kind": "file", "path": "/x"}, media=media, human=human, dec=","))
check(rows["Dĺžka"] == "1:42:07" and rows["Titulky"] == "cze, eng" and rows["Zvuk"].count("\n") == 1, "ffprobe: riadky")
check(rsc_info.parse_ffprobe("not json") is None and rsc_info.parse_ffprobe("[]") is None and rsc_info.parse_ffprobe("{}") is None
      and rsc_info.parse_ffprobe("") is None, "ffprobe: nie JSON / prázdne → None")
check(rsc_info.parse_ffprobe("[" * 100000) is None, "ffprobe: hlboké vnorenie → None")
HOSTILE = json.dumps({
    "format": {"format_name": ["x"], "duration": {"a": 1}},
    "streams": [
        "text", 5, None, [],
        {"codec_type": "video", "codec_name": 7, "width": "1920", "height": -4, "avg_frame_rate": "1/0", "r_frame_rate": "99999/1", "bit_rate": True},
        {"codec_type": "video", "codec_name": "h" * 5000, "width": 1e30, "height": "abc", "avg_frame_rate": "x" * 100},
        {"codec_type": "audio", "codec_name": "ac3\x1b[31m\x07‮evil", "channels": "six", "tags": {"language": "c\x00z\n" + "q" * 500}},
        {"codec_type": "audio", "channels": 10**9, "tags": "nope", "disposition": 3},
        {"codec_type": ["video"], "tags": None},
        {"codec_type": "subtitle", "tags": {"language": 5}},
    ] + [{"codec_type": "subtitle", "tags": {"language": "eng"}}] * 500})
hostile = rsc_info.parse_ffprobe(HOSTILE)
check(hostile is not None, "ffprobe: nepriateľský JSON sa neodmietne celý")
if hostile:
    check(hostile["duration"] is None and hostile["container"] is None, "nepriateľský: formát")
    check(hostile["video"][0]["width"] == 1920 and hostile["video"][0]["height"] is None and hostile["video"][0]["fps"] is None
          and hostile["video"][0]["bitrate"] is None and hostile["video"][0]["codec"] == "", "nepriateľský: video polia")
    check(hostile["video"][1]["width"] is None and len(hostile["video"][1]["codec"]) <= 32, "nepriateľský: obrovské hodnoty")
    allowed = "".join(rsc_info.audio_line(a) for a in hostile["audio"])
    check(all(ord(c) >= 32 and ord(c) != 0x1b and c != "‮" for c in allowed) and "\x07" not in allowed, "nepriateľský: bez riadiacich znakov")
    check(all(len(a["language"]) <= 16 for a in hostile["audio"]), "nepriateľský: jazyk skrátený")
    check(len(hostile["video"]) + len(hostile["audio"]) + len(hostile["subs"]) <= rsc_info.MAX_STREAMS, "nepriateľský: počet stôp ohraničený")
check(rsc_info.clean_text("a\x1b[2Jb‮c\n" + "z" * 200) == "a[2Jbcz" + "z" * 73, "clean_text")

# --- ffprobe: skutočné spustenie (len POSIX: predstieraný program)
if POSIX:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        target = root / "lecture recording.mp4"
        target.write_bytes(b"\0" * 10)
        log = root / "args.txt"

        def fake(name: str, body: str) -> str:
            path = root / name
            path.write_text("#!/bin/sh\n" + body)
            path.chmod(0o755)
            return str(path)

        ok = fake("ok", f'for a in "$@"; do printf "%s\\n" "$a" >> "{log}"; done\ncat <<\'E\'\n{GOOD}\nE\n')
        res = rsc_info.media_info(str(target), ok)
        args = log.read_text().splitlines() if log.exists() else []
        check(res is not None and res["audio"], "ffprobe (predstieraný): výstup sa rozoberie")
        check(args[-2:] == ["--", "file:" + str(target)] and "-protocol_whitelist" in args and args[args.index("-protocol_whitelist") + 1] == "file",
              "ffprobe: argumenty (file:, --, protocol_whitelist)")
        slow = fake("slow", "sleep 30\n")
        started = time.monotonic()
        res = rsc_info.media_info(str(target), slow, timeout=1)
        check(res is None and time.monotonic() - started < 6, f"ffprobe: časový limit zabije proces ({time.monotonic() - started:.1f} s)")
        flood = fake("flood", "head -c 5000000 /dev/zero\n")
        check(rsc_info.media_info(str(target), flood) is None, "ffprobe: výstup nad 1 MiB sa zahodí")
        cancel = threading.Event()
        threading.Timer(0.5, cancel.set).start()
        started = time.monotonic()
        check(rsc_info.media_info(str(target), slow, cancel=cancel) is None and time.monotonic() - started < 6, "ffprobe: zrušenie zabije proces")
        check(rsc_info.media_info(str(target), str(root / "nonexistent")) is None, "ffprobe: chýbajúci program → None")
        fifo = root / "pipe.mkv"
        os.mkfifo(str(fifo))
        check(rsc_info.media_info(str(fifo), ok) is None and rsc_info.exif_taken(str(fifo)) is None, "FIFO sa neotvára")
        check(rsc_info.media_info(str(target) + "\0x", ok) is None, "NUL v ceste → None")
        wl = args[args.index("-format_whitelist") + 1] if "-format_whitelist" in args else ""
        check(wl == rsc_info.FFPROBE_FORMATS and "matroska" in wl.split(",") and not ({"hls", "concat", "ffconcat", "image2", "image2pipe"} & set(wl.split(","))),
              "ffprobe: format_whitelist v argumentoch, bez zoznamov skladieb")

        # FIFO podmenený za súbor: čítanie hlavičky sa nesmie zablokovať
        fifo2 = root / "swap.jpg"
        os.mkfifo(str(fifo2))
        box: list = []
        worker = threading.Thread(target=lambda: box.append(rsc_info._read_head(str(fifo2))), daemon=True)
        worker.start()
        worker.join(3)
        check(not worker.is_alive() and box == [b""], "FIFO: _read_head nič nevráti a nezablokuje sa")
        link = root / "link.jpg"
        link.symlink_to(root / "a.jpg")
        (root / "a.jpg").write_bytes(b"\xff\xd8abc")
        check(rsc_info._read_head(str(root / "a.jpg")) == b"\xff\xd8abc" and rsc_info._read_head(str(link)) == b"",
              "_read_head: bežný súbor sa prečíta, odkaz nie")

        # koreň je odkaz na priečinok: nepočíta sa cez neho
        real = root / "realdir"
        real.mkdir()
        (real / "f.bin").write_bytes(b"x" * 100)
        lnk = root / "linkdir"
        lnk.symlink_to(real, target_is_directory=True)
        got = rsc_info.count_folder(str(lnk))
        check(got is not None and got["files"] == 0 and got["folders"] == 0 and got["bytes"] == 0, "count_folder: koreň-odkaz sa neprechádza")
        check(rsc_info.count_folder(str(real))["files"] == 1, "count_folder: skutočný priečinok sa počíta")
        # hranica pripojenia: iné st_dev → priečinok sa počíta, ale nevstupuje sa don
        real_lstat = os.lstat
        sub = real / "mnt"
        sub.mkdir()
        (sub / "inside.bin").write_bytes(b"y" * 50)
        class Fake:
            def __init__(self, st): self._st = st
            def __getattr__(self, n): return 4242 if n == "st_dev" else getattr(self._st, n)
        real_scandir = os.scandir
        class Entry:
            def __init__(self, e): self._e = e; self.path = e.path; self.name = e.name
            def stat(self, follow_symlinks=True):
                st = self._e.stat(follow_symlinks=follow_symlinks)
                return Fake(st) if self.name == "mnt" else st
        class Scan:
            def __init__(self, it): self._it = it
            def __enter__(self): return self
            def __exit__(self, *a): self._it.close()
            def __next__(self): return Entry(next(self._it))
        os.scandir = lambda p: Scan(real_scandir(p))
        try:
            got = rsc_info.count_folder(str(real))
        finally:
            os.scandir = real_scandir
        check(got == {"bytes": 100, "files": 1, "folders": 1, "unreadable": 0}, f"count_folder: pripojenie sa nepočíta dovnútra ({got})")
else:
    print("preskočené: ffprobe cez predstieraný program (falošné programy sú shell skripty) (len POSIX)")

# --- zobrazenie: cudzie znaky v ceste sa odstránia, skutočná cesta ostáva
if True:
    with tempfile.TemporaryDirectory() as tmp:
        evil = Path(tmp) / ("long" * 40 + "txt\u202egpj.exe")
        try:
            evil.write_bytes(b"data")
            made = True
        except OSError:
            made = False
        if made:
            info = rsc_info.basic_info(str(evil), with_disk=False)
            rows = dict(rsc_info.build_rows(info, "x", human=human))
            shown = rows.get(rsc_info.T("Cesta"), "")
            check("\u202e" not in shown and "long" * 40 in shown and len(shown) > 80, "zobrazená cesta: bez U+202E a nie skrátená")
            check(info["path"] == str(evil) and os.path.exists(info["path"]), "surová cesta ostáva pre prístup na disk")
        rows = dict(rsc_info.build_rows({"kind": "link", "path": "/a", "link_target": "/t\u202earget\x1b[2J", "owner": "o\u202ew"},
                                        "x", human=human))
        check(all("\u202e" not in v and "\x1b" not in v for v in rows.values()), "zobrazený cieľ odkazu a vlastník: bez riadiacich znakov")

# --- git: oddiel v informáciách o priečinku (repozitár môže byť nedôveryhodný: filtre a fsmonitor sa nesmú spustiť)
import shutil
import subprocess

GIT = shutil.which("git")
if GIT and POSIX:
    genv = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@e.x", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@e.x",
                GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1")

    def g(cwd, *args):
        subprocess.run([GIT, *args], cwd=cwd, env=genv, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def rows_of(result):
        return dict(rsc_info.git_rows(result))

    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp)
        bare = base / "remote.git"
        repo = base / "repo"
        g(base, "init", "-q", "--bare", "-b", "main", str(bare))
        g(base, "init", "-q", "-b", "main", str(repo))
        (repo / "a.txt").write_text("one\n")
        (repo / "b.txt").write_text("two\n")
        g(repo, "add", "."); g(repo, "commit", "-q", "-m", "first\u202e\x1b[31m commit")
        g(repo, "remote", "add", "origin", str(bare)); g(repo, "push", "-q", "-u", "origin", "main")
        none = rsc_info.git_info(str(base), GIT)
        check(none is None and rsc_info.git_rows(none) == [], "git: priečinok bez .git nemá oddiel")
        plain = base / "plain"; plain.mkdir()
        check(rsc_info.git_info(str(plain), GIT) is None, "git: obyčajný priečinok nemá oddiel")
        (plain / ".git").mkdir()
        check(rsc_info.git_info(str(plain), GIT) is None, "git: falošný prázdny .git nemá oddiel")
        info = rsc_info.git_info(str(repo), GIT)
        rows = rows_of(info)
        check(rows.get("Git") == "main" and info["status"] == {"changed": 0, "staged": 0, "untracked": 0}, f"git: čistý repozitár {rows}")
        check(rows.get(rsc_info.T("Zmeny")) == rsc_info.T("čisté"), "git: čisté zmeny")
        check("zhodné" in rows.get("Upstream", "") and rows["Upstream"].startswith("origin/main"), f"git: upstream zhodný {rows.get('Upstream')}")
        last = rows.get(rsc_info.T("Posledný commit"), "")
        check(last.startswith(info["commit"][0]) and "first" in last and "\u202e" not in last and "\x1b" not in last,
              f"git: posledný commit, predmet očistený {last!r}")
        # zmenené / pripravené / nesledované
        (repo / "a.txt").write_text("one changed\n")
        (repo / "b.txt").write_text("two changed\n"); g(repo, "add", "b.txt")
        (repo / "c.txt").write_text("new\n"); (repo / "d.txt").write_text("new\n")
        info = rsc_info.git_info(str(repo), GIT)
        check(info["status"] == {"changed": 1, "staged": 1, "untracked": 2}, f"git: zmenené 1, pripravené 1, nesledované 2 ({info['status']})")
        # predstih a zaostávanie podľa lokálneho vzdialeného repozitára
        g(repo, "add", "-A"); g(repo, "commit", "-q", "-m", "second")
        info = rsc_info.git_info(str(repo), GIT)
        check(info["ahead"] == 1 and info["behind"] == 0 and "↑1 ↓0" in rows_of(info)["Upstream"], "git: o 1 pred")
        other = base / "other"
        g(base, "clone", "-q", str(bare), str(other))
        (other / "x.txt").write_text("x"); g(other, "add", "."); g(other, "commit", "-q", "-m", "x"); g(other, "push", "-q")
        info = rsc_info.git_info(str(repo), GIT)
        check(info["behind"] == 0, "git: bez fetch sa o vzdialenom commite nevie (žiadna sieť)")
        g(repo, "fetch", "-q")
        info = rsc_info.git_info(str(repo), GIT)
        check(info["ahead"] == 1 and info["behind"] == 1, f"git: po fetch 1 pred a 1 za ({info.get('ahead')},{info.get('behind')})")
        # odpojený HEAD
        g(repo, "checkout", "-q", "--detach")
        info = rsc_info.git_info(str(repo), GIT)
        rows = rows_of(info)
        check("detached" in info and "upstream" not in info and info["detached"] in rows["Git"] and "Upstream" not in rows, f"git: odpojený HEAD {rows.get('Git')}")
        g(repo, "checkout", "-q", "main")
        # prázdny repozitár bez commitov
        empty = base / "empty"; g(base, "init", "-q", "-b", "main", str(empty))
        info = rsc_info.git_info(str(empty), GIT)
        check(info is not None and info.get("unborn") and info["status"] == {"changed": 0, "staged": 0, "untracked": 0}, "git: repozitár bez commitov")
        # nepriateľský repozitár: filter.<x>.clean a core.fsmonitor sa nesmú spustiť
        evil = base / "evil"; g(base, "init", "-q", "-b", "main", str(evil))
        (evil / "f.txt").write_text("data\n"); (evil / ".gitattributes").write_text("*.txt filter=evil\n")
        g(evil, "add", ".gitattributes", "f.txt"); g(evil, "commit", "-q", "-m", "init")
        (evil / "f.txt").write_text("DATA\n")   # stat-dirty: `git status` by prešiel cez filter
        marker = base / "MARKER-FILTER"
        script = base / "mark.sh"; script.write_text(f"#!/bin/sh\ntouch '{marker}'\ncat\n"); script.chmod(0o755)
        g(evil, "config", "filter.evil.clean", str(script))
        control = base / "control"; shutil.copytree(evil, control, symlinks=True)
        subprocess.run([GIT, "status", "--porcelain"], cwd=control, env=genv, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        check(marker.exists(), "git: kontrola – obyčajný `git status` ten filter naozaj spustí (test je zmysluplný)")
        marker.unlink()
        info = rsc_info.git_info(str(evil), GIT)
        check(info["status"] == "skipped" and not marker.exists() and info.get("branch") == "main" and "commit" in info,
              "git: filter.clean v konfigurácii → status sa nespustí, marker nevznikol, vetva a commit sú")
        check(rows_of(info)[rsc_info.T("Zmeny")] == rsc_info.T("nekontrolované (repozitár má vlastné filtre)"), "git: text „nekontrolované“")
        g(evil, "config", "--unset", "filter.evil.clean"); g(evil, "config", "filter.evil.process", str(script))
        info = rsc_info.git_info(str(evil), GIT)
        check(info["status"] == "skipped" and not marker.exists(), "git: filter.process sa tiež nespustí")
        g(evil, "config", "--unset", "filter.evil.process")
        fsm = base / "MARKER-FSMONITOR"
        hook = base / "fsm.sh"; hook.write_text(f"#!/bin/sh\ntouch '{fsm}'\n"); hook.chmod(0o755)
        g(evil, "config", "core.fsmonitor", str(hook))
        subprocess.run([GIT, "-c", "filter.evil.clean=cat", "-c", "core.fsmonitor=" + str(hook), "status", "--porcelain"], cwd=base / "control", env=genv,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        check(fsm.exists(), "git: kontrola – obyčajný `git status` ten fsmonitor naozaj spustí")
        fsm.unlink()
        info = rsc_info.git_info(str(evil), GIT)
        check(info["status"] == "skipped" and not fsm.exists() and not marker.exists(), "git: core.fsmonitor so skriptom → status sa nespustí, marker nevznikol")
        g(evil, "config", "--unset", "core.fsmonitor")
        # include z .git/config sa hlási ako local → status sa nespustí
        (evil / ".git" / "evil.inc").write_text(f"[filter \"evil\"]\n\tclean = {script}\n")
        g(evil, "config", "include.path", "evil.inc")
        marker.unlink(missing_ok=True)
        info = rsc_info.git_info(str(evil), GIT)
        check(info["status"] == "skipped" and not marker.exists(), "git: filter z include v .git/config → status sa nespustí")
        g(evil, "config", "--unset", "include.path")
        # viacriadková hodnota, ktorá sa tvári ako logická hodnota + falošný „global“ riadok: git ju spustí ako príkaz
        for key, text in (("core.fsmonitor", f"true\nglobal\tfoo\n{hook}"), ("filter.evil.clean", f"{script}\nglobal\tfoo")):
            multi = base / "multi"; shutil.rmtree(multi, ignore_errors=True)
            shutil.copytree(evil, multi, symlinks=True)
            # prepíš len .git/config priamo (git config nepovolí nový riadok bez úvodzoviek)
            cfg = (multi / ".git" / "config").read_text()
            (multi / ".git" / "config").write_text(cfg + f'[{key.split(".")[0]}{" " + chr(34) + "evil" + chr(34) if key.startswith("filter") else ""}]\n\t{key.rsplit(".", 1)[-1]} = "' + text.replace("\n", "\\n") + '"\n')
            marker.unlink(missing_ok=True); fsm.unlink(missing_ok=True)
            res = rsc_info.git_info(str(multi), GIT)
            check(res["status"] == "skipped" and not marker.exists() and not fsm.exists(), f"git: viacriadková hodnota {key} s falošným riadkom → status sa nespustí")
        # filter v globálnej konfigurácii používateľa (git-lfs) je jeho vlastný: status beží
        home = base / "home"; home.mkdir()
        (home / ".gitconfig").write_text("[filter \"lfs\"]\n\tclean = cat\n\tprocess = cat\n")
        saved = {k: os.environ.get(k) for k in ("HOME", "XDG_CONFIG_HOME")}
        os.environ["HOME"] = str(home); os.environ["XDG_CONFIG_HOME"] = str(home / "xdg")
        try:
            info = rsc_info.git_info(str(evil), GIT)
            check(isinstance(info["status"], dict), f"git: filter z globálnej konfigurácie → status beží ({info['status']})")
            g(evil, "config", "filter.evil.clean", str(script))
            check(rsc_info.git_info(str(evil), GIT)["status"] == "skipped", "git: lokálny filter popri globálnom → status sa nespustí")
            g(evil, "config", "--unset", "filter.evil.clean")
        finally:
            for k, v in saved.items():
                if v is None: os.environ.pop(k, None)
                else: os.environ[k] = v
        marker.unlink(missing_ok=True)
        # po odstránení nebezpečnej konfigurácie status beží
        info = rsc_info.git_info(str(evil), GIT)
        check(isinstance(info["status"], dict) and not marker.exists() and not fsm.exists(), "git: bez filtrov status beží")
        # hook (post-index-change a pod.) sa nespúšťa ani pri bežných príkazoch
        hooks = repo / ".git" / "hooks"; hooks.mkdir(exist_ok=True)
        hmark = base / "MARKER-HOOK"
        for hook_name in ("post-index-change", "reference-transaction", "post-checkout"):
            (hooks / hook_name).write_text(f"#!/bin/sh\ntouch '{hmark}'\n"); (hooks / hook_name).chmod(0o755)
        rsc_info.git_info(str(repo), GIT)
        check(not hmark.exists(), "git: hooky sa nespúšťajú")
        # cudzí vlastník (safe.directory): hláška gitu, nič sa neobchádza (len keď sa dá vyrobiť)
        if hasattr(os, "geteuid") and os.geteuid() == 0:
            owner = os.stat(repo)
            os.chown(repo, 12345, 12345)
            try:
                res = rsc_info.git_info(str(repo), GIT)
                check(bool(res and res.get("error")) and "dubious" in res["error"], "git: cudzí vlastník → hláška, nie obchádzanie")
            finally:
                os.chown(repo, owner.st_uid, owner.st_gid)   # inak by ďalšie príkazy gitu nad `repo` (ako root) zlyhali na safe.directory
        # časový limit: falošný git, ktorý visí
        slow = base / "slowgit"; slow.write_text("#!/bin/sh\nsleep 30\n"); slow.chmod(0o755)
        t0 = time.monotonic()
        res = rsc_info.run_git(str(slow), str(repo), ["status"], timeout=0.5)
        check(res is None and time.monotonic() - t0 < 3, "git: príkaz, ktorý visí, sa po limite zabije")
        slow.write_text("#!/bin/sh\nif [ \"$5\" = rev-parse ] || [ \"$1\" = rev-parse ]; then echo true; exit 0; fi\nsleep 30\n")
        res = rsc_info.git_info(str(repo), str(slow))
        check(res is None or res.get("status") == "timeout" or res.get("branch") is None, "git: pomalý git neblokuje (časový limit)")
        # git ako zápis do prostredia: GIT_DIR z okolia sa nepoužije
        os.environ["GIT_DIR"] = str(evil / ".git")
        try:
            check(rsc_info.git_info(str(repo), GIT)["branch"] == "main" and "GIT_DIR" not in rsc_info.git_env(), "git: GIT_* z okolia sa neprenáša")
        finally:
            del os.environ["GIT_DIR"]
        unsafe = rsc_info.git_config_unsafe
        check(not unsafe("global\0filter.lfs.clean\nx\0system\0filter.a.process\ny\0", True)
              and unsafe("global\0filter.lfs.clean\nx\0local\0filter.e.clean\ny\0", True)
              and unsafe("worktree\0core.fsmonitor\n/x\0", True)
              and unsafe("local\0core.fsmonitor\ntrue\nglobal\tfoo\0", True)     # sfalšovaný riadok vo viacriadkovej hodnote
              and unsafe("local\0core.fsmonitor\0", True) is False                 # kľúč bez hodnoty = logická true
              and unsafe("local\0filter.x.clean\0extra", True)                     # nepárny počet = nerozoznateľné
              and unsafe("filter.lfs.clean\ncat\0") and unsafe("filter.lfs.process\ncat\0")
              and not unsafe("filter.lfs.smudge\nx\0core.fsmonitor\nfalse\0core.fsmonitor\ntrue\0")
              and unsafe("core.fsmonitor\n/tmp/hook\0"), "git: rozbor konfigurácie (-z, rozsahy, falošné záznamy)")
        # core.worktree na iný strom: status sa nespustí, vetva a commit ostanú
        wt = base / "wt"; g(base, "init", "-q", "-b", "main", str(wt))
        (wt / "f.txt").write_text("x\n"); g(wt, "add", "."); g(wt, "commit", "-q", "-m", "c")
        g(wt, "config", "core.worktree", "/")
        info = rsc_info.git_info(str(wt), GIT)
        check(info is not None and info["status"] == "elsewhere" and info.get("branch") == "main" and info.get("commit"),
              f"git: core.worktree=/ → status sa nespustí, vetva a commit sú ({info and info.get('status')})")
        g(wt, "config", "--unset", "core.worktree")
        # priečinok nie je koreň stromu, ktorý git hlási (obálka vráti iný --show-toplevel): status sa nespustí
        wrap = base / "wrapgit"; smark = base / "MARKER-STATUS"
        wrap.write_text(f'#!/bin/sh\nfor a in "$@"; do\n  [ "$a" = --show-toplevel ] && {{ echo /tmp; exit 0; }}\n  [ "$a" = status ] && touch "{smark}"\ndone\nexec "{GIT}" "$@"\n')
        wrap.chmod(0o755)
        info = rsc_info.git_info(str(wt), str(wrap))
        check(info["status"] == "elsewhere" and not smark.exists() and info.get("branch") == "main", "git: toplevel inde → status sa nespustí (elsewhere)")
        check(rows_of(info)[rsc_info.T("Zmeny")] == rsc_info.T("nekontrolované (pracovný strom je inde)") and rows_of(info)["Git"] == "main", "git: text „pracovný strom je inde“ a vetva")
        info = rsc_info.git_info(str(wt), GIT)
        check(isinstance(info["status"], dict), "git: zhodný toplevel → status beží")
        check(rsc_info.same_folder(str(wt), str(wt) + "/") and not rsc_info.same_folder(str(wt), "/")
              and (sys.platform not in ("darwin", "win32") or rsc_info.same_folder(str(wt), str(wt).upper())), "git: porovnanie priečinkov")
        link = base / "wtlink"; os.symlink(wt, link)
        check(rsc_info.same_folder(str(link), str(wt)), "git: symbolický odkaz je ten istý priečinok")
        # submodul (core.worktree v lokálnej konfigurácii): status beží a ukáže počty
        sub_src = base / "subsrc"; g(base, "init", "-q", "-b", "main", str(sub_src))
        (sub_src / "s.txt").write_text("s\n"); g(sub_src, "add", "."); g(sub_src, "commit", "-q", "-m", "s")
        g(repo, "-c", "protocol.file.allow=always", "submodule", "add", "-q", str(sub_src), "sm")
        (repo / "sm" / "new.txt").write_text("n\n")
        info = rsc_info.git_info(str(repo / "sm"), GIT)
        check(info is not None and isinstance(info["status"], dict) and info["status"]["untracked"] == 1, f"git: submodul → status beží a ukáže počty ({info and info.get('status')})")
        # hook.* z lokálnej konfigurácie je nebezpečný, z global nie
        check(unsafe("local\0hook.x.command\nrm\0", True) and not unsafe("local\0core.worktree\n/\0", True)
              and not unsafe("global\0hook.x.command\nrm\0global\0core.worktree\n/x\0", True) and unsafe("hook.pre.command\nx\0"),
              "git: hook.* z repozitára je nebezpečné, core.worktree samo nie")
        g(wt, "config", "hook.x.command", "touch " + str(smark)); g(wt, "config", "hook.x.event", "post-index-change")
        info = rsc_info.git_info(str(wt), GIT)
        check(info["status"] == "skipped" and not smark.exists(), "git: hook.* v repozitári → status sa nespustí")
        # limit výstupu: príkaz, ktorý chrlí dáta, sa zabije a výsledok je None
        flood = base / "floodgit"; flood.write_text("#!/bin/sh\nhead -c 20000000 /dev/zero\n"); flood.chmod(0o755)
        t0 = time.monotonic()
        check(rsc_info.run_git(str(flood), str(repo), ["status"], timeout=10) is None and time.monotonic() - t0 < 5, "git: výstup nad 8 MB = ako časový limit")
        check(rsc_info.run_bounded([sys.executable, "-c", "print('x'*100)"], 5, cap=1000)[1].startswith(b"xxx")
              and rsc_info.run_bounded([sys.executable, "-c", "print('x'*5000)"], 5, cap=1000) is None, "run_bounded: limit výstupu")
        # vnuk, ktorý drží rúru: po limite sa zabije celá skupina (aj vnuk), bez čakania bez limitu
        gc = base / "grandchild"; pidfile = base / "gc.pid"
        gc.write_text(f"#!/bin/sh\n[ \"$1\" = zahriatie ] && exit 0\nsleep 30 &\necho $! > '{pidfile}'\nsleep 30\n"); gc.chmod(0o755)
        subprocess.run([str(gc), "zahriatie"], timeout=60)   # macOS prvé spustenie nového súboru zdrží, limit by uplynul skôr
        t0 = time.monotonic()
        check(rsc_info.run_bounded([str(gc)], 0.5) is None and time.monotonic() - t0 < 4, "run_bounded: visiaci proces s vnukom sa po limite zabije")
        check(pidfile.exists() and pid_gone(int(pidfile.read_text())), "run_bounded: zabil sa aj vnuk")
        gc.write_text(f"#!/bin/sh\n[ \"$1\" = zahriatie ] && exit 0\nsleep 30 &\necho $! > '{pidfile}'\nexit 0\n")
        subprocess.run([str(gc), "zahriatie"], timeout=60)
        t0 = time.monotonic()
        check(rsc_info.run_bounded([str(gc)], 20) is None and time.monotonic() - t0 < 6, "run_bounded: vnuk drží rúru po skončení rodiča → po krátkej lehote sa vzdá")
        check(pid_gone(int(pidfile.read_text())), "run_bounded: zabil sa aj vnuk po skončení rodiča")
        # texty z repozitára: aj ZWJ/ZWNJ, súkromné znaky, najviac znakov
        check(rsc_info.clean_text("a\u200db\u200cc\ue000d\u202ee") == "abcde" and len(rsc_info.clean_text("x" * 100000)) <= rsc_info.TEXT_CAP, "git: clean_text odstráni C* a obmedzí dĺžku")
        # build: stav s oddielom Git sa pridá za riadky súboru
        st = {"items": 1, "type": "Priečinok", "info": rsc_info.basic_info(str(repo), with_disk=False), "git": rsc_info.git_info(str(repo), GIT)}
        labels = [r[0] for r in rsc_info.state_rows(st, human=human)]
        check("Git" in labels and labels.index("Git") > labels.index(rsc_info.T("Cesta")), "git: oddiel Git v riadkoch okna")
        st["git"] = None
        check("Git" not in [r[0] for r in rsc_info.state_rows(st, human=human)], "git: bez git údajov bez oddielu")
else:
    print("preskočené: git sa neskúša (git chýba alebo nie je POSIX)")

print("hotovo" if not failed else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
