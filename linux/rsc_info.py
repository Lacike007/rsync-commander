"""„Informácie“ o súbore alebo priečinku (Alt+Enter): spoločné pre okno Qt (rsync_commander.py) a rscc ui (rscc_tui.py) –
čistý Python bez Qt a Textualu. Na macOS to isté robí FileInfoWindow.swift.

Modul len zbiera údaje a skladá riadky (názov, hodnota); kreslí a vlákna riadi volajúci. Zásady (bezpečnosť):
- všetko, čo sa dotýka disku (lstat na možno mŕtvom pripojení, počítanie priečinka, ffprobe, EXIF), patrí volajúcemu do
  vlákna na pozadí, nikdy do vlákna okna; počítanie aj ffprobe sa dajú zrušiť (threading.Event);
- ffprobe: zoznam argumentov (žiadny shell), stdin do null, `-protocol_whitelist file`, cesta ako „file:“ + absolútna,
  časový limit s zabitím procesu, výstup najviac 1 MiB, JSON sa číta opatrne (každé pole voliteľné, typ sa overuje,
  texty bez riadiacich znakov a skrátené); otvárajú sa len bežné súbory, nikdy FIFO či zariadenia;
- EXIF: čítanie najviac 256 KiB, žiadna rekurzia, všetky posuny sa kontrolujú;
- priečinok sa počíta bez nasledovania odkazov (lstat / scandir).

Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_info.T = …).
"""
from __future__ import annotations

import json
import os
import stat as stat_mod
import struct
import subprocess
import sys
import threading
import time
import unicodedata
from typing import Callable

try:
    import grp
    import pwd
except ImportError:   # Windows
    grp = pwd = None   # type: ignore[assignment]

ON_WINDOWS = sys.platform == "win32"
NBSP = " "
ASCII_SEP = " · "
FFPROBE_TIMEOUT = 10.0
FFPROBE_MAX_OUTPUT = 1 << 20      # 1 MiB
# Len skutočné súbory s médiami: zoznamy skladieb a spájanie (hls, concat, ffconcat, image2) tu nie sú, takže ich ffprobe odmietne.
FFPROBE_FORMATS = ("matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,avi,mpegts,mpeg,flv,ogg,wav,flac,mp3,aac,ac3,eac3,dts,asf,"
                   "aiff,amr,ape,wv")
EXIF_READ = 256 * 1024
TEXT_CAP = 80
MAX_STREAMS = 64
VIDEO_EXT = {"mp4", "m4v", "mkv", "webm", "avi", "mov", "wmv", "flv", "mpg", "mpeg", "m2ts", "mts", "ts", "ogv", "3gp",
             "vob", "divx", "asf"}
AUDIO_EXT = {"mp3", "flac", "ogg", "oga", "opus", "wav", "m4a", "aac", "wma", "aiff", "aif", "ac3", "dts", "mka", "ape",
             "wv", "amr"}
IMAGE_EXT = {"jpg", "jpeg", "png", "gif"}


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom
    return text


def _ext(name: str) -> str:
    base = name.replace("\\", "/").rsplit("/", 1)[-1]
    return base.rsplit(".", 1)[-1].lower() if "." in base.strip(".") else ""


def is_media_name(name: str) -> bool:
    return _ext(name) in VIDEO_EXT | AUDIO_EXT


def is_image_name(name: str) -> bool:
    return _ext(name) in IMAGE_EXT


def clean_text(value, cap: int | None = TEXT_CAP) -> str:
    """Text z cudzieho súboru (ffprobe, EXIF): bez riadiacich a formátovacích znakov (aj obojsmerných prepisov), najviac
    `cap` znakov (None = bez obmedzenia, pre cesty)."""
    if not isinstance(value, str):
        return ""
    if cap is not None:
        value = value[:4096]   # z 8 MB výstupu repozitára sa nepracuje s celým
    out = "".join(ch for ch in value if unicodedata.category(ch)[0] != "C" and unicodedata.category(ch) not in ("Zl", "Zp"))
    return out.strip() if cap is None else out.strip()[:cap]


# ---------------------------------------------------------------- formátovanie

def group_digits(number: int) -> str:
    """4252017623 → „4 252 017 623“ (pevná medzera)."""
    return f"{int(number):,}".replace(",", NBSP)


def exact_size(size: int, human: Callable[[int], str]) -> str:
    """„3,96 GB (4 252 017 623 bajtov)“; `human` je formátovač volajúceho (jeho desatinný znak a jednotky)."""
    return f"{human(size)} ({T('%s bajtov') % group_digits(size)})"


def _time_text(value: float | None, fmt_time: Callable[[float], str] | None) -> str | None:
    if value is None:
        return None
    try:
        if fmt_time:
            return fmt_time(value)
        return time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(value))
    except (OverflowError, OSError, ValueError):
        return None


def _dec(value: float, digits: int, dec: str) -> str:
    return f"{value:.{digits}f}".replace(".", dec)


def duration_text(seconds: float) -> str:
    total = int(round(seconds))
    hours, rest = divmod(total, 3600)
    minutes, secs = divmod(rest, 60)
    return f"{hours}:{minutes:02d}:{secs:02d}" if hours else f"{minutes}:{secs:02d}"


def size_text(info: dict, count: dict | None, human: Callable[[int], str]) -> str | None:
    """Riadok „Veľkosť“. Súbor: presná veľkosť. Priečinok: `count` je None (nezistené → riadok sa vynechá) alebo slovník
    z count_folder (+ „done“): kým beží, „počítam…“."""
    if info.get("kind") == "dir":
        if count is None:
            return None
        if not count.get("done"):
            return T("počítam…")
        text = (f"{exact_size(count['bytes'], human)}{ASCII_SEP}"
                f"{T('%s súborov, %s priečinkov') % (group_digits(count['files']), group_digits(count['folders']))}")
        if count.get("unreadable"):
            text += ASCII_SEP + T("%s neprečítaných") % group_digits(count["unreadable"])
        return text
    size = info.get("size")
    return exact_size(size, human) if isinstance(size, int) else None


def codec_name(name: str) -> str:
    table = {"h264": "H.264", "hevc": "H.265", "mpeg4": "MPEG-4", "mpeg2video": "MPEG-2", "mpeg1video": "MPEG-1",
             "av1": "AV1", "vp9": "VP9", "vp8": "VP8", "ac3": "AC-3", "eac3": "E-AC-3", "dts": "DTS", "aac": "AAC",
             "mp3": "MP3", "mp2": "MP2", "flac": "FLAC", "opus": "Opus", "vorbis": "Vorbis", "truehd": "TrueHD",
             "wmv3": "WMV", "wmav2": "WMA", "alac": "ALAC", "prores": "ProRes"}
    low = name.lower()
    if low.startswith("pcm_"):
        return "PCM"
    return table.get(low, name.upper() if len(name) <= 6 else name)


def channels_text(channels: int | None, layout: str = "") -> str:
    if channels == 1:
        return T("mono")
    if channels == 2:
        return T("stereo")
    if channels == 6:
        return "5.1"
    if channels == 8:
        return "7.1"
    if channels:
        return f"{channels} ch"
    return layout


def bitrate_text(bits: int, dec: str = ".") -> str:
    return f"{_dec(bits / 1e6, 1, dec)} Mb/s" if bits >= 1_000_000 else f"{round(bits / 1000)} kb/s"


def video_line(stream: dict, dec: str = ".") -> str:
    parts = [codec_name(stream["codec"])] if stream.get("codec") else []
    if stream.get("width") and stream.get("height"):
        parts.append(f"{stream['width']} × {stream['height']}")
    if stream.get("fps"):
        fps = stream["fps"]
        parts.append(f"{_dec(fps, 0 if abs(fps - round(fps)) < 0.005 else 2, dec)} fps")
    if stream.get("bitrate"):
        parts.append(bitrate_text(stream["bitrate"], dec))
    return ASCII_SEP.join(parts)


def audio_line(stream: dict) -> str:
    parts = [codec_name(stream["codec"])] if stream.get("codec") else []
    chans = channels_text(stream.get("channels"), stream.get("layout", ""))
    if chans:
        parts.append(chans)
    if stream.get("language"):
        parts.append(stream["language"])
    return ASCII_SEP.join(parts)


def build_rows(info: dict, type_text: str = "", count: dict | None = None, media: dict | None = None,
               media_missing: bool = False, image: dict | None = None, *, human: Callable[[int], str],
               fmt_time: Callable[[float], str] | None = None, dec: str = ".") -> list[tuple[str, str]]:
    """Riadky (názov, hodnota) v poradí zo špecifikácie, bez „Názov“ (ten je v hlavičke okna). Riadok s neznámou hodnotou sa
    vynechá, takže pre vzdialený panel či archív stačí slovník len s tým, čo vie výpis (name, path, kind, size, mtime,
    mode_str). `media` je výsledok media_info, `image` výsledok image_extras."""
    rows: list[tuple[str, str]] = []

    def add(label: str, value) -> None:
        if value not in (None, ""):
            rows.append((label, str(value)))

    def shown(value) -> str:   # cudzie texty (cesta, cieľ odkazu, vlastník, bod pripojenia): bez riadiacich a obojsmerných znakov
        return clean_text(value, None)   # type: ignore[arg-type]

    add(T("Cesta"), shown(info.get("path")))
    if info.get("kind") == "link":
        add(T("Typ"), T("Odkaz → %s") % type_text if type_text else T("Odkaz"))
    else:
        add(T("Typ"), type_text)
    add(T("Veľkosť"), size_text(info, count, human))
    add(T("Vytvorené"), _time_text(info.get("birth"), fmt_time))
    add(T("Zmenené"), _time_text(info.get("mtime"), fmt_time))
    add(T("Naposledy otvorené"), _time_text(info.get("atime"), fmt_time))
    if info.get("mode_str"):
        octal = info.get("mode_octal")
        add(T("Práva"), f"{info['mode_str']} ({octal})" if octal else info["mode_str"])
    if info.get("owner"):
        owner = shown(info["owner"])
        group = shown(info.get("group"))
        add(T("Vlastník"), f"{owner} : {group}" if group else owner)
    attrs = info.get("attrs") or []
    if attrs:
        names = {"readonly": T("Len na čítanie"), "hidden": T("Skrytý"), "system": T("Systémový")}
        add(T("Atribúty"), ", ".join(names[a] for a in attrs if a in names))
    add(T("Odkaz na"), shown(info.get("link_target")))
    if info.get("mount"):
        disk = [shown(info["mount"])]
        if info.get("fstype"):
            disk.append(shown(info["fstype"]))
        if info.get("disk_total"):
            disk.append(T("voľných %s z %s") % (human(info.get("disk_free", 0)), human(info["disk_total"])))
        add(T("Disk"), ASCII_SEP.join(disk))
    if media:
        if media.get("duration") is not None:
            add(T("Dĺžka"), duration_text(media["duration"]))
        add(T("Video"), "\n".join(filter(None, (video_line(v, dec) for v in media.get("video", [])))))
        add(T("Zvuk"), "\n".join(filter(None, (audio_line(a) for a in media.get("audio", [])))))
        add(T("Titulky"), ", ".join(media.get("subs", [])))
    elif media_missing:
        add(T("Video a zvuk"), T("podrobnosti ukáže ffprobe (súčasť ffmpeg)"))
    if image:
        if image.get("size"):
            add(T("Rozmery"), f"{image['size'][0]} × {image['size'][1]}")
        add(T("Odfotené"), image.get("taken"))
    return rows


def summary_rows(items: int, count: dict, human: Callable[[int], str]) -> list[tuple[str, str]]:
    """Viac označených položiek: len počet a celková veľkosť (`count` ako z count_folder + „done“; priečinky spočítané)."""
    rows = [(T("Počet položiek"), group_digits(items))]
    if not count.get("done"):
        rows.append((T("Veľkosť"), T("počítam…")))
    else:
        text = exact_size(count["bytes"], human)
        if count.get("unreadable"):
            text += ASCII_SEP + T("%s neprečítaných") % group_digits(count["unreadable"])
        rows.append((T("Veľkosť"), text))
    return rows


# ---------------------------------------------------------------- základné údaje

def _mounts_linux() -> list[tuple[str, str]]:
    """(bod pripojenia, systém súborov) z /proc/self/mountinfo; prázdny zoznam, keď sa nedá."""
    out: list[tuple[str, str]] = []
    try:
        with open("/proc/self/mountinfo", encoding="utf-8", errors="replace") as handle:
            for line in handle:
                left, sep, right = line.partition(" - ")
                fields = left.split(" ")
                if not sep or len(fields) < 5:
                    continue
                mount = fields[4]
                for code, ch in (("\\040", " "), ("\\011", "\t"), ("\\012", "\n"), ("\\134", "\\")):
                    mount = mount.replace(code, ch)
                out.append((mount, right.split(" ")[0]))
    except OSError:
        return []
    return out


def _fs_windows(root: str) -> str | None:
    try:
        import ctypes
        buf = ctypes.create_unicode_buffer(64)
        ok = ctypes.windll.kernel32.GetVolumeInformationW(root, None, 0, None, None, None, buf, len(buf))  # type: ignore[attr-defined]
        return buf.value if ok else None
    except (OSError, AttributeError, ImportError):
        return None


def disk_info(path: str) -> dict:
    """Bod pripojenia, systém súborov, celkové a voľné miesto (čo sa nezistí, v slovníku chýba). Môže chvíľu trvať na
    mŕtvom pripojení – volať z vlákna na pozadí."""
    import shutil
    out: dict = {}
    full = os.path.abspath(path)
    try:
        usage = shutil.disk_usage(full if os.path.isdir(full) else os.path.dirname(full) or full)
        out["disk_total"], out["disk_free"] = int(usage.total), int(usage.free)
    except (OSError, ValueError):
        pass
    if ON_WINDOWS:
        drive = os.path.splitdrive(full)[0]
        if drive:
            out["mount"] = drive + "\\"
            fs = _fs_windows(out["mount"])
            if fs:
                out["fstype"] = fs
        return out
    try:
        real = os.path.realpath(os.path.dirname(full) if os.path.islink(full) else full)
    except OSError:
        real = full
    best = None
    for mount, fstype in _mounts_linux():
        if real == mount or real.startswith(mount.rstrip("/") + "/"):
            if best is None or len(mount) >= len(best[0]):
                best = (mount, fstype)
    if best:
        out["mount"], out["fstype"] = best
    else:
        probe = real
        try:
            while probe != "/" and not os.path.ismount(probe):
                probe = os.path.dirname(probe)
            out["mount"] = probe
        except OSError:
            pass
    return out


def basic_info(path: str, with_disk: bool = True) -> dict:
    """Údaje z jedného lstat (odkaz sa neprechádza): name, path, kind (file/dir/link/other), size, mtime, atime,
    birth, mode_str, mode_octal, owner, group, attrs (Windows), link_target + disk_info. OSError sa nechytá pri lstat
    (volajúci ukáže hlásenie); ostatné čiastkové údaje sa pri chybe vynechajú."""
    st = os.lstat(path)
    mode = st.st_mode
    kind = ("link" if stat_mod.S_ISLNK(mode) else "dir" if stat_mod.S_ISDIR(mode)
            else "file" if stat_mod.S_ISREG(mode) else "other")
    info: dict = {"name": os.path.basename(path.rstrip("/\\")) or path, "path": path, "kind": kind,
                  "mtime": st.st_mtime, "atime": st.st_atime}
    if kind != "dir":
        info["size"] = int(st.st_size)
    birth = getattr(st, "st_birthtime", None)
    if birth is None and ON_WINDOWS:
        birth = st.st_ctime   # na Windowse je st_ctime čas vytvorenia
    if birth is not None:
        info["birth"] = birth
    if ON_WINDOWS:
        flags = getattr(st, "st_file_attributes", 0)
        info["attrs"] = [name for bit, name in ((0x1, "readonly"), (0x2, "hidden"), (0x4, "system")) if flags & bit]
    else:
        info["mode_str"] = stat_mod.filemode(mode)[1:]
        info["mode_octal"] = f"{mode & 0o7777:o}"
        try:
            info["owner"] = pwd.getpwuid(st.st_uid).pw_name   # type: ignore[union-attr]
        except (KeyError, AttributeError, OverflowError):
            info["owner"] = str(st.st_uid)
        try:
            info["group"] = grp.getgrgid(st.st_gid).gr_name   # type: ignore[union-attr]
        except (KeyError, AttributeError, OverflowError):
            info["group"] = str(st.st_gid)
    if kind == "link":
        try:
            info["link_target"] = os.readlink(path)
        except OSError:
            pass
    if with_disk:
        info.update(disk_info(path))
    return info


# ---------------------------------------------------------------- počítanie priečinka

def count_folder(path: str, cancel: threading.Event | None = None,
                 progress: Callable[[dict], None] | None = None, interval: float = 0.25) -> dict | None:
    """Spočíta priečinok iteratívne (scandir), bez nasledovania odkazov: {"bytes","files","folders","unreadable"}.
    Vráti None, keď ju zrušil `cancel`. Počas behu volá `progress(priebežný slovník)` najviac raz za `interval` sekúnd.
    Odkaz (aj spojenie – junction – na Windowse) sa počíta ako súbor s veľkosťou odkazu, nevstupuje sa don."""
    total = {"bytes": 0, "files": 0, "folders": 0, "unreadable": 0}
    try:
        root = os.lstat(path)
    except OSError:
        total["unreadable"] += 1
        return total
    if not stat_mod.S_ISDIR(root.st_mode) or (getattr(root, "st_file_attributes", 0) & 0x400):
        return total   # odkaz (symlink, junction) ani nie-priečinok sa neprechádza
    root_dev = root.st_dev
    stack = [path]
    last = time.monotonic()
    while stack:
        if cancel is not None and cancel.is_set():
            return None
        current = stack.pop()
        try:
            iterator = os.scandir(current)
        except OSError:
            total["unreadable"] += 1
            continue
        with iterator:
            while True:
                if cancel is not None and cancel.is_set():
                    return None
                try:
                    entry = next(iterator)
                except StopIteration:
                    break
                except OSError:
                    total["unreadable"] += 1
                    break
                try:
                    st = entry.stat(follow_symlinks=False)
                except OSError:
                    total["unreadable"] += 1
                    continue
                if stat_mod.S_ISDIR(st.st_mode) and not (getattr(st, "st_file_attributes", 0) & 0x400):
                    total["folders"] += 1
                    # Na Windowse DirEntry.stat() dáva st_dev 0 (nezistené): vtedy sa vstupuje (pripojenia majú príznak reparse).
                    if not st.st_dev or st.st_dev == root_dev:   # iný disk (pripojenie) sa počíta ako priečinok, ale nevstupuje sa don
                        stack.append(entry.path)
                else:
                    total["files"] += 1
                    total["bytes"] += int(st.st_size)
                if progress is not None and time.monotonic() - last >= interval:
                    last = time.monotonic()
                    try:
                        progress(dict(total))
                    except Exception:   # noqa: BLE001 – chyba volajúceho nesmie zastaviť počítanie
                        pass
    return total


def add_counts(a: dict, b: dict) -> dict:
    return {key: a.get(key, 0) + b.get(key, 0) for key in ("bytes", "files", "folders", "unreadable")}


# ---------------------------------------------------------------- ffprobe

def _int(value, low: int = 0, high: int = 10**12) -> int | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, str):
        value = value.strip()
        if not value.isascii() or not value.isdigit() or len(value) > 15:
            return None
        value = int(value)
    if isinstance(value, float) and abs(value) < 1e15 and value == int(value):
        value = int(value)
    if isinstance(value, int) and low <= value <= high:
        return value
    return None


def _float(value) -> float | None:
    if isinstance(value, bool):
        return None
    if isinstance(value, str):
        try:
            value = float(value.strip()[:32])
        except ValueError:
            return None
    if isinstance(value, (int, float)) and value == value and 0 <= value < 1e9:
        return float(value)
    return None


def _fraction(value) -> float | None:
    """„24000/1001“ → 23.976…; neplatné alebo nezmyselné (0, > 1000) → None."""
    if not isinstance(value, str) or len(value) > 32:
        return None
    left, sep, right = value.partition("/")
    try:
        number = float(left) / float(right) if sep else float(left)
    except (ValueError, ZeroDivisionError):
        return None
    return number if 0 < number <= 1000 else None


def parse_ffprobe(text: str) -> dict | None:
    """JSON z `ffprobe -print_format json -show_format -show_streams` → {"duration","container","video","audio","subs"}.
    Nič sa nepredpokladá: zlý typ či chýbajúce pole sa vynechá; texty sú očistené a skrátené. None, keď to nie je JSON
    so slovníkom alebo nie je v ňom nič použiteľné."""
    try:
        data = json.loads(text)
    except (ValueError, RecursionError, MemoryError):
        return None
    if not isinstance(data, dict):
        return None
    out: dict = {"duration": None, "container": None, "video": [], "audio": [], "subs": []}
    fmt = data.get("format")
    if isinstance(fmt, dict):
        out["duration"] = _float(fmt.get("duration"))
        name = clean_text(fmt.get("format_name"))
        out["container"] = name.split(",")[0] if name else None
    streams = data.get("streams")
    for stream in (streams[:MAX_STREAMS] if isinstance(streams, list) else []):
        if not isinstance(stream, dict):
            continue
        kind = stream.get("codec_type")
        codec = clean_text(stream.get("codec_name"), 32)
        tags = stream.get("tags") if isinstance(stream.get("tags"), dict) else {}
        language = clean_text(tags.get("language"), 16)
        if language.lower() == "und":
            language = ""
        disposition = stream.get("disposition") if isinstance(stream.get("disposition"), dict) else {}
        if kind == "video" and disposition.get("attached_pic") == 1:
            continue   # obal albumu nie je video
        if kind == "video":
            out["video"].append({"codec": codec, "width": _int(stream.get("width"), 1, 100000),
                                 "height": _int(stream.get("height"), 1, 100000),
                                 "fps": _fraction(stream.get("avg_frame_rate")) or _fraction(stream.get("r_frame_rate")),
                                 "bitrate": _int(stream.get("bit_rate"), 1, 10**12),
                                 "pix_fmt": clean_text(stream.get("pix_fmt"), 24),
                                 "profile": clean_text(stream.get("profile"), 32),
                                 "level": _int(stream.get("level"), -1, 1000),
                                 "color_transfer": clean_text(stream.get("color_transfer"), 24),
                                 "color_primaries": clean_text(stream.get("color_primaries"), 24),
                                 "color_space": clean_text(stream.get("color_space"), 24)})
        elif kind == "audio":
            out["audio"].append({"codec": codec, "channels": _int(stream.get("channels"), 1, 64),
                                 "layout": clean_text(stream.get("channel_layout"), 32), "language": language})
        elif kind == "subtitle":
            out["subs"].append(language or "?")
    if out["duration"] is None and not out["video"] and not out["audio"] and not out["subs"]:
        return None
    return out


def media_info(path: str, ffprobe: str, timeout: float = FFPROBE_TIMEOUT, cancel: threading.Event | None = None) -> dict | None:
    """Spustí ffprobe nad bežným súborom a vráti parse_ffprobe(výstup); None pri akejkoľvek chybe, časovom limite,
    zrušení, zbytočne veľkom výstupe alebo súbore, ktorý nie je bežný."""
    try:
        full = os.path.abspath(path)
        if not stat_mod.S_ISREG(os.lstat(full).st_mode):
            return None
        command = [ffprobe, "-v", "error", "-hide_banner", "-protocol_whitelist", "file", "-format_whitelist", FFPROBE_FORMATS,
                   "-print_format", "json",
                   "-show_format", "-show_streams", "--", "file:" + full]
        kwargs: dict = {"stdin": subprocess.DEVNULL, "stdout": subprocess.PIPE, "stderr": subprocess.DEVNULL}
        if ON_WINDOWS:
            kwargs["creationflags"] = 0x08000000   # CREATE_NO_WINDOW
        else:
            kwargs["start_new_session"] = True   # vlastná skupina: zabije sa aj prípadný podproces
        proc = subprocess.Popen(command, **kwargs)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    def kill() -> None:
        try:
            if ON_WINDOWS:
                proc.kill()
            elif proc.returncode is None:   # po zbere (wait) by pid mohol patriť inému procesu
                os.killpg(proc.pid, 9)
        except (OSError, ProcessLookupError):
            pass

    finished = threading.Event()
    deadline = time.monotonic() + timeout

    def watch() -> None:
        while not finished.wait(0.1):
            if (cancel is not None and cancel.is_set()) or time.monotonic() > deadline:
                kill()
                return

    watcher = threading.Thread(target=watch, daemon=True)
    watcher.start()
    chunks: list[bytes] = []
    got = 0
    too_big = False
    try:
        while True:
            chunk = proc.stdout.read(65536) if proc.stdout else b""
            if not chunk:
                break
            got += len(chunk)
            if got > FFPROBE_MAX_OUTPUT:
                too_big = True
                kill()
                break
            chunks.append(chunk)
    except (OSError, ValueError):
        too_big = True
    finally:
        finished.set()
        kill()   # po normálnom konci je to bez účinku; po časovom limite či zrušení zaručí koniec
        try:
            proc.wait(timeout=5)
        except subprocess.SubprocessError:
            pass
        if proc.stdout:
            proc.stdout.close()
        watcher.join(1)
    if too_big or (cancel is not None and cancel.is_set()) or time.monotonic() > deadline + 0.5:
        return None
    try:
        return parse_ffprobe(b"".join(chunks).decode("utf-8", errors="replace"))
    except (ValueError, RecursionError):
        return None


# ---------------------------------------------------------------- obrázky

def _read_head(path: str, limit: int = EXIF_READ) -> bytes:
    """Prvých `limit` bajtov bežného súboru (FIFO a zariadenia sa neotvárajú)."""
    flags = (os.O_RDONLY | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_BINARY", 0)
             | getattr(os, "O_CLOEXEC", 0))
    try:
        # Odkaz, FIFO ani zariadenie sa vôbec neotvárajú (na Windowse O_NOFOLLOW nie je); fstat nižšie kryje podmenenie.
        if not stat_mod.S_ISREG(os.lstat(path).st_mode):
            return b""
        fd = os.open(path, flags)   # O_NONBLOCK: súbor podmenený za FIFO sa neotvorí nadlho
    except (OSError, ValueError):
        return b""
    try:
        if not stat_mod.S_ISREG(os.fstat(fd).st_mode):
            return b""
        with os.fdopen(fd, "rb", closefd=False) as handle:
            return handle.read(limit)
    except (OSError, ValueError):
        return b""
    finally:
        os.close(fd)


def _exif_from_jpeg(data: bytes) -> str | None:
    if data[:2] != b"\xff\xd8":
        return None
    pos, end = 2, len(data)
    for _ in range(256):   # počet segmentov je ohraničený
        while pos < end and data[pos] == 0xFF and pos + 1 < end and data[pos + 1] == 0xFF:
            pos += 1
        if pos + 4 > end or data[pos] != 0xFF:
            return None
        marker = data[pos + 1]
        if marker == 0xDA or marker == 0xD9:   # začiatok dát obrazu / koniec
            return None
        if 0xD0 <= marker <= 0xD8 or marker == 0x01:
            pos += 2
            continue
        length = struct.unpack(">H", data[pos + 2:pos + 4])[0]
        if length < 2:
            return None
        body = data[pos + 4:pos + 2 + length]
        if marker == 0xE1 and body[:6] == b"Exif\x00\x00":
            return _exif_date(body[6:])
        pos += 2 + length
    return None


def _exif_date(tiff: bytes) -> str | None:
    """DateTimeOriginal (0x9003) z bloku TIFF: IFD0 → ExifIFD (0x8769). Bez rekurzie, každý posun sa overuje."""
    if len(tiff) < 8 or tiff[:2] not in (b"II", b"MM"):
        return None
    endian = "<" if tiff[:2] == b"II" else ">"

    def u16(at: int) -> int | None:
        return struct.unpack_from(endian + "H", tiff, at)[0] if 0 <= at and at + 2 <= len(tiff) else None

    def u32(at: int) -> int | None:
        return struct.unpack_from(endian + "I", tiff, at)[0] if 0 <= at and at + 4 <= len(tiff) else None

    if u16(2) != 42:
        return None

    def find(ifd: int | None, wanted: int):
        """(typ, počet, posun položky) pre značku `wanted` v jednom IFD, alebo None."""
        if ifd is None:
            return None
        n = u16(ifd)
        if n is None or n > 1000:
            return None
        for i in range(n):
            at = ifd + 2 + 12 * i
            if at + 12 > len(tiff):
                return None
            if u16(at) == wanted:
                return u16(at + 2), u32(at + 4), at + 8
        return None

    pointer = find(u32(4), 0x8769)
    if not pointer or pointer[0] != 4:
        return None
    entry = find(u32(pointer[2]), 0x9003)
    if not entry or entry[0] != 2 or entry[1] != 20:
        return None
    offset = u32(entry[2])
    if offset is None or offset + 19 > len(tiff):
        return None
    raw = tiff[offset:offset + 19]
    try:
        text = raw.decode("ascii")
    except UnicodeDecodeError:
        return None
    date, _, clock = text.partition(" ")
    parts = date.split(":") + clock.split(":")
    if len(parts) != 6 or not all(p.isdigit() and p.isascii() for p in parts):
        return None
    year, month, day, hour, minute, second = (int(p) for p in parts)
    if not (1 <= month <= 12 and 1 <= day <= 31 and hour < 24 and minute < 60 and second < 61 and year >= 1):
        return None
    return f"{year:04d}-{month:02d}-{day:02d} {hour:02d}:{minute:02d}:{second:02d}"


def exif_taken(path: str) -> str | None:
    """„RRRR-MM-DD HH:MM:SS“ z EXIF DateTimeOriginal v JPEG-u, inak None (nikdy nevyhodí výnimku)."""
    try:
        return _exif_from_jpeg(_read_head(path))
    except (struct.error, IndexError, ValueError):
        return None


def image_size(path: str) -> tuple[int, int] | None:
    """Rozmery z hlavičky PNG, GIF alebo JPEG (čítanie ohraničené), inak None."""
    data = _read_head(path)
    try:
        if data[:8] == b"\x89PNG\r\n\x1a\n" and data[12:16] == b"IHDR" and len(data) >= 24:
            w, h = struct.unpack(">II", data[16:24])
        elif data[:6] in (b"GIF87a", b"GIF89a") and len(data) >= 10:
            w, h = struct.unpack("<HH", data[6:10])
        elif data[:2] == b"\xff\xd8":
            w = h = 0
            pos = 2
            for _ in range(256):
                if pos + 4 > len(data) or data[pos] != 0xFF:
                    break
                marker = data[pos + 1]
                if marker == 0xFF:
                    pos += 1
                    continue
                if 0xD0 <= marker <= 0xD8 or marker == 0x01:
                    pos += 2
                    continue
                length = struct.unpack(">H", data[pos + 2:pos + 4])[0]
                if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                    if pos + 9 <= len(data) and length >= 8:
                        h, w = struct.unpack(">HH", data[pos + 5:pos + 9])
                    break
                if length < 2 or marker == 0xDA:
                    break
                pos += 2 + length
        else:
            return None
    except struct.error:
        return None
    return (w, h) if 0 < w <= 1_000_000 and 0 < h <= 1_000_000 else None


def file_extras(path: str, ffprobe: str | None, cancel: threading.Event | None = None) -> dict:
    """Čo sa zisťuje navyše pre bežný súbor podľa prípony: {"media": …, "media_missing": bool, "image": …}.
    Volať z vlákna na pozadí (číta disk, môže spustiť ffprobe)."""
    out: dict = {"media": None, "media_missing": False, "image": None}
    name = os.path.basename(path)
    if is_media_name(name):
        if ffprobe:
            out["media"] = media_info(path, ffprobe, cancel=cancel)
        else:
            out["media_missing"] = True
    elif is_image_name(name):
        size = image_size(path)
        taken = exif_taken(path) if _ext(name) in ("jpg", "jpeg") else None
        if size or taken:
            out["image"] = {"size": size, "taken": taken}
    return out


# ---------------------------------------------------------------- git (priečinok, ktorý je koreň pracovného stromu)
# Priečinok môže byť z USB kľúča či zo stiahnutého archívu, takže repozitár je nedôveryhodný: jeho .git/config môže
# definovať core.fsmonitor či filtre (filter.<x>.clean / .process), ktoré `git status` SPUSTÍ. Preto:
# - git beží bez shellu, so zoznamom argumentov, `-C priečinok`, bez hookov, s core.fsmonitor=false, bez zámkov, bez siete
#   (nikdy fetch: predstih/zaostávanie je podľa posledného fetch) a bez výziev na heslo;
# - pred `status` sa prečíta účinná konfigurácia (čítanie nič nespúšťa); ak definuje filter s clean/process alebo
#   core.fsmonitor s príkazom, `status` sa nespustí (vetva, upstream a posledný commit idú cez príkazy bez filtrov);
# - safe.directory sa rešpektuje: keď git odmietne cudzieho vlastníka, ukáže sa jeho hláška a nič sa neobchádza;
# - každý príkaz má časový limit, výstup z repozitária sa zobrazuje očistený.
GIT_TIMEOUT = 3.0
_DOTGIT_BOOL = {"true", "false", "yes", "no", "on", "off", "0", "1", ""}
_git_lookup_cache: dict = {}


def find_git(finder: Callable[[str], str | None]) -> str | None:
    """Cesta ku gitu (`finder("git")` je obvyklé hľadanie programov volajúceho) alebo None. Na macOS je /usr/bin/git len
    zástupca, ktorý bez Command Line Tools vyskakuje s ponukou inštalácie – tam sa použije len keď `xcode-select -p` uspeje."""
    found = finder("git")
    if found and sys.platform == "darwin" and found == "/usr/bin/git":
        try:
            ok = subprocess.run(["/usr/bin/xcode-select", "-p"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, timeout=3).returncode == 0  # console-ok: macOS only
        except (OSError, subprocess.SubprocessError):
            ok = False
        if not ok:
            for candidate in ("/opt/homebrew/bin/git", "/usr/local/bin/git"):
                if os.access(candidate, os.X_OK):
                    return candidate
            return None
    return found


def git_env() -> dict:
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith("GIT_")}
    env.update({"GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"})
    return env


OUTPUT_CAP = 8 * 1024 * 1024   # najviac toľko bajtov z jedného prúdu (stdout, stderr); prekročenie = ako časový limit


def _exited_nowait(proc: subprocess.Popen) -> bool:
    """Skončil proces? Bez zberu (POSIX waitid WNOWAIT): zombie drží pid, takže `killpg` po tom nezasiahne cudzí proces."""
    if ON_WINDOWS or not hasattr(os, "waitid"):
        return proc.poll() is not None
    if proc.returncode is not None:
        return True
    try:
        return os.waitid(os.P_PID, proc.pid, os.WEXITED | os.WNOWAIT | os.WNOHANG) is not None
    except ChildProcessError:
        return proc.poll() is not None
    except OSError:
        return False


def run_bounded(command: list[str], timeout: float, cancel: threading.Event | None = None, env: dict | None = None,
                want_stderr: bool = True, cap: int = OUTPUT_CAP) -> tuple[int, bytes, bytes] | None:
    """Spustí cudzí program (git, ssh) bez shellu s limitom času a výstupu: (kód, stdout, stderr) alebo None pri časovom
    limite, prekročení `cap`, zrušení či chybe spustenia. Na POSIX beží vo vlastnej skupine procesov a pri neúspechu sa
    zabije celá (aj vnuci, ktorí by držali rúru otvorenú), na Windows sa zabije proces. Nikdy nečaká bez limitu."""
    kwargs: dict = {"stdin": subprocess.DEVNULL, "stdout": subprocess.PIPE,
                    "stderr": subprocess.PIPE if want_stderr else subprocess.DEVNULL}
    if env is not None:
        kwargs["env"] = env
    if ON_WINDOWS:
        kwargs["creationflags"] = 0x08000000   # CREATE_NO_WINDOW
    else:
        kwargs["start_new_session"] = True
    try:
        proc = subprocess.Popen(command, **kwargs)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    buffers: dict[str, bytearray] = {"out": bytearray(), "err": bytearray()}
    overflow = threading.Event()

    def pump(stream, name: str) -> None:
        try:
            while True:
                chunk = os.read(stream.fileno(), 65536)
                if not chunk:
                    return
                buffers[name].extend(chunk)
                if len(buffers[name]) > cap:
                    overflow.set()
                    return
        except (OSError, ValueError):
            return

    readers = [threading.Thread(target=pump, args=(proc.stdout, "out"), daemon=True)]
    if want_stderr:
        readers.append(threading.Thread(target=pump, args=(proc.stderr, "err"), daemon=True))
    for reader in readers:
        reader.start()

    def kill() -> None:
        try:
            if ON_WINDOWS:
                proc.kill()
            elif proc.returncode is None:   # po zbere (wait) by pid mohol patriť inému procesu
                os.killpg(proc.pid, 9)
        except (OSError, ProcessLookupError):
            pass

    def close_all() -> None:
        for stream in (proc.stdout, proc.stderr):
            try:
                if stream:
                    stream.close()
            except (OSError, ValueError):
                pass

    deadline = time.monotonic() + timeout
    exited_at = None
    failed = False
    while True:
        if overflow.is_set() or (cancel is not None and cancel.is_set()) or time.monotonic() > deadline:
            failed = True
            break
        if exited_at is None and _exited_nowait(proc):
            exited_at = time.monotonic()
        if exited_at is not None:
            if not any(r.is_alive() for r in readers):
                break
            if time.monotonic() - exited_at > 2:   # vnuk drží rúru: vzdať sa
                failed = True
                break
        time.sleep(0.01)
    if failed:
        kill()
        try:
            proc.wait(timeout=2)
        except (subprocess.SubprocessError, OSError):
            pass
        for reader in readers:
            reader.join(0.5)
        close_all()
        return None
    kill()   # zvyšky skupiny PRED zberom vedúceho (kým zombie drží pid)
    try:
        proc.wait(timeout=5)
    except (subprocess.SubprocessError, OSError):
        pass
    close_all()
    return proc.returncode, bytes(buffers["out"]), bytes(buffers["err"])


def run_git(git: str, folder: str, args: list[str], cancel: threading.Event | None = None,
            timeout: float = GIT_TIMEOUT) -> tuple[int, str, str] | None:
    """(kód, stdout, stderr) alebo None pri časovom limite, prekročení výstupu, zrušení či chybe spustenia."""
    hooks = "NUL" if ON_WINDOWS else "/dev/null"
    command = [git, "--no-optional-locks", "-C", folder, "-c", "core.fsmonitor=false", "-c", "core.hooksPath=" + hooks,
               "-c", "core.pager=cat", "-c", "status.submoduleSummary=false"] + args
    got = run_bounded(command, timeout, cancel, git_env())
    if got is None:
        return None
    return got[0], got[1].decode("utf-8", errors="replace"), got[2].decode("utf-8", errors="replace")


def git_config_unsafe(config_text: str, scoped: bool = False) -> bool:
    """True, keď účinná konfigurácia definuje filter s clean/process alebo core.fsmonitor s iným než logickým obsahom
    (príkaz). Vstup je výstup `git config -z --get-regexp` (záznamy „kľúč\nhodnota“ oddelené NUL), pri `scoped` s
    `--show-scope` (každému záznamu predchádza „rozsah“ + NUL). Berú sa len rozsahy, ktoré ovláda repozitár (všetko okrem
    global a system): vlastné filtre používateľa (git-lfs) sú povolené; include z .git/config hlási git tiež ako local.
    Zlyháva bezpečne: nerozoznateľný záznam či hodnota s novým riadkom (dá sa v nej sfalšovať iný záznam) = nebezpečné."""
    tokens = config_text.split("\0")
    if tokens and tokens[-1] == "":
        tokens.pop()
    step = 2 if scoped else 1
    if len(tokens) % step:
        return True
    for i in range(0, len(tokens), step):
        scope = tokens[i].strip() if scoped else ""
        record = tokens[i + step - 1]
        key, sep, value = record.partition("\n")
        if "\n" in value or "\r" in value or "\n" in key:
            if scope not in ("global", "system"):
                return True
            continue
        if scope in ("global", "system"):
            continue
        key = key.strip().lower()
        value = value.strip().lower()
        if key.startswith("filter.") and key.rsplit(".", 1)[-1] in ("clean", "process"):
            return True
        if key == "core.fsmonitor" and value not in _DOTGIT_BOOL:
            return True
        if key.startswith("hook."):   # hooky z konfigurácie repozitára (core.worktree rieši kontrola --show-toplevel)
            return True
    return False


def same_folder(a: str, b: str) -> bool:
    """Ide o ten istý priečinok? (skutočné cesty; na macOS a Windows bez ohľadu na veľkosť písmen, lomky podľa systému)"""
    def norm(value: str) -> str:
        value = os.path.normcase(os.path.realpath(value))
        return value.casefold() if sys.platform in ("darwin", "win32") else value
    return norm(a) == norm(b)


def parse_status(text: str) -> dict:
    """Počty z `status --porcelain=v1 -z --no-renames`: zmenené (v pracovnom strome), pripravené (staged), nesledované."""
    changed = staged = untracked = 0
    for entry in text.split("\0"):
        if len(entry) < 4:
            continue
        x, y = entry[0], entry[1]
        if x == "?" and y == "?":
            untracked += 1
        elif x == "!" and y == "!":
            continue
        else:
            if x not in " ?!":
                staged += 1
            if y not in " ?!":
                changed += 1
    return {"changed": changed, "staged": staged, "untracked": untracked}


def git_info(path: str, git: str, cancel: threading.Event | None = None,
             emit: Callable[[dict], None] | None = None) -> dict | None:
    """Údaje o git pracovnom strome v `path` alebo None (nie je repozitár, git chýba, chyba). Beží vo vlákne na pozadí.
    Výsledok: {"branch"|"detached", "unborn", "upstream", "ahead", "behind", "commit": (hash, dátum, predmet), "status":
    {"changed","staged","untracked"} | "skipped" | "elsewhere" | "timeout" | "pending", "error": hláška gitu pri cudzom vlastníkovi}.
    `emit` dostane čiastočný výsledok so status "pending" skôr, než sa spustí pomalý `status`."""
    try:
        if not os.path.lexists(os.path.join(path, ".git")):
            return None
    except OSError:
        return None

    def run(args: list[str]) -> tuple[int, str, str] | None:
        return run_git(git, path, args, cancel)

    got = run(["rev-parse", "--is-inside-work-tree"])
    if got is None:
        return {"status": "timeout"} if not (cancel and cancel.is_set()) else None
    if got[0] != 0:
        if "dubious ownership" in got[2]:
            first = next((line for line in got[2].splitlines() if "dubious ownership" in line), "")
            return {"error": clean_text(first, 200)}
        return None
    if got[1].strip() != "true":
        return None
    out: dict = {"status": "pending"}
    head = run(["symbolic-ref", "-q", "--short", "HEAD"])
    if head and head[0] == 0 and head[1].strip():
        out["branch"] = head[1].strip()
    else:
        short = run(["rev-parse", "--short", "HEAD"])
        if short and short[0] == 0:
            out["detached"] = short[1].strip()
    log = run(["log", "-1", "--no-show-signature", "--no-ext-diff", "--format=%h%x00%ci%x00%s"])
    if log and log[0] == 0 and log[1].count("\0") >= 2:
        h, d, subject = log[1].rstrip("\n").split("\0", 2)
        out["commit"] = (h, d[:16], subject.split("\n", 1)[0])
    elif "branch" in out:
        out["unborn"] = True
    if "branch" in out:
        up = run(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"])
        if up and up[0] == 0 and up[1].strip():
            out["upstream"] = up[1].strip()
            counts = run(["rev-list", "--left-right", "--count", "HEAD...@{upstream}"])
            if counts and counts[0] == 0:
                parts = counts[1].split()
                if len(parts) == 2 and all(p.isdigit() for p in parts):
                    out["ahead"], out["behind"] = int(parts[0]), int(parts[1])
    if cancel is not None and cancel.is_set():
        return None
    pattern = r"^(filter\.|core\.fsmonitor|hook\.)"
    scoped = True
    config = run(["config", "-z", "--show-scope", "--get-regexp", pattern])
    if config is not None and config[0] not in (0, 1):
        # starý git bez --show-scope: bez rozlíšenia rozsahov, každý filter sa berie ako nebezpečný
        scoped = False
        config = run(["config", "-z", "--get-regexp", pattern])
        if config is not None and config[0] not in (0, 1):
            config = None
    if config is None:
        out["status"] = "timeout"
        return out
    if git_config_unsafe(config[1], scoped):
        out["status"] = "skipped"
        return out
    # core.worktree v konfigurácii (aj z include, ktorý git hlási ako global) môže nasmerovať `status` na iný strom (/ či ~):
    # koreň pracovného stromu musí byť presne tento priečinok.
    top = run(["rev-parse", "--show-toplevel"])
    if top is None:
        out["status"] = "timeout"
        return out
    if top[0] != 0 or not same_folder(top[1].rstrip("\r\n"), path):
        out["status"] = "elsewhere"
        return out
    if emit is not None:
        emit(dict(out))
    status = run(["status", "--porcelain=v1", "-z", "--no-renames", "--untracked-files=normal", "--ignore-submodules=all"])
    if status is None or status[0] != 0:
        out["status"] = "timeout"
    else:
        out["status"] = parse_status(status[1])
    return out


def git_rows(git: dict | None) -> list[tuple[str, str]]:
    """Riadky oddielu Git z výsledku git_info (prázdny zoznam, keď sa nič nezistilo)."""
    if not git:
        return []
    shown = lambda v: clean_text(v)   # noqa: E731 – texty z repozitára: bez riadiacich znakov
    if git.get("error"):
        return [("Git", git["error"])]
    rows: list[tuple[str, str]] = []
    if "branch" in git:
        branch = shown(git["branch"])
        rows.append(("Git", T("%s (bez commitov)") % branch if git.get("unborn") else branch))
    elif "detached" in git:
        rows.append(("Git", T("odpojený HEAD (%s)") % shown(git["detached"])))
    elif git.get("status") == "timeout":
        rows.append(("Git", T("nezistené (trvá príliš dlho)")))
    if "branch" in git:
        if "upstream" not in git:
            rows.append((T("Upstream"), T("žiadny")))
        elif "ahead" in git:
            note = T("podľa posledného fetch")
            if git["ahead"] or git["behind"]:
                rows.append((T("Upstream"), f"{shown(git['upstream'])}{ASCII_SEP}↑{git['ahead']} ↓{git['behind']} ({note})"))
            else:
                rows.append((T("Upstream"), f"{shown(git['upstream'])}{ASCII_SEP}{T('zhodné')} ({note})"))
        else:
            rows.append((T("Upstream"), f"{shown(git['upstream'])}{ASCII_SEP}{T('nenájdený')}"))
    status = git.get("status")
    if status == "pending":
        rows.append((T("Zmeny"), T("počítam…")))
    elif status == "skipped":
        rows.append((T("Zmeny"), T("nekontrolované (repozitár má vlastné filtre)")))
    elif status == "elsewhere":
        rows.append((T("Zmeny"), T("nekontrolované (pracovný strom je inde)")))
    elif status == "timeout":
        rows.append((T("Zmeny"), T("nezistené (trvá príliš dlho)")))
    elif isinstance(status, dict):
        if not (status["changed"] or status["staged"] or status["untracked"]):
            rows.append((T("Zmeny"), T("čisté")))
        else:
            rows.append((T("Zmeny"), T("%s zmenených, %s pripravených, %s nesledovaných")
                         % (group_digits(status["changed"]), group_digits(status["staged"]), group_digits(status["untracked"]))))
    if git.get("commit"):
        h, d, subject = git["commit"]
        rows.append((T("Posledný commit"), ASCII_SEP.join(filter(None, (shown(h), shown(d), shown(subject))))))
    return rows


# ---------------------------------------------------------------- spoločná práca pre okná (vlákno na pozadí + stav)

def job_single(path: str, kind_hint: str, find_ffprobe: Callable[[], str | None], cancel: threading.Event,
               emit: Callable[[str, dict], None], find_git: Callable[[], str | None] | None = None) -> None:
    """Práca vlákna pre jednu položku: emit("basic"|"disk"|"count"|"extras", slovník). `find_ffprobe` volajúci dodá (hľadanie
    programu sa robí tu, vo vlákne, nie v okne). OSError z lstat sa nechytá – volajúci si ponechá riadky z výpisu."""
    info = basic_info(path, with_disk=False)
    emit("basic", info)
    emit("disk", disk_info(path))
    if info["kind"] == "dir":
        if find_git is not None:
            # Vlastné vlákno: pomalý git nezdržuje počítanie priečinka (a naopak).
            def run_git_part() -> None:
                git = find_git()
                if git:
                    result = git_info(path, git, cancel, lambda partial: emit("git", partial))
                    if result and not cancel.is_set():
                        emit("git", result)
            threading.Thread(target=run_git_part, daemon=True).start()
        part = count_folder(path, cancel, lambda partial: emit("count", dict(partial, done=False)))
        if part is not None:
            emit("count", dict(part, done=True))
    elif info["kind"] == "file":
        emit("extras", file_extras(path, find_ffprobe() if is_media_name(kind_hint) else None, cancel))


def job_multi(items: list[tuple[str, bool, int | None]], cancel: threading.Event,
              emit: Callable[[str, dict], None]) -> None:
    """Práca vlákna pre viac položiek (cesta, je priečinok, veľkosť z výpisu): priebežný a konečný súčet („count“)."""
    total = {"bytes": 0, "files": 0, "folders": 0, "unreadable": 0}
    for path, is_dir, size in items:
        if cancel.is_set():
            return
        if is_dir and not os.path.islink(path):
            before = dict(total)
            part = count_folder(path, cancel, lambda partial, b=before: emit("count", dict(add_counts(b, partial), done=False)))
            if part is None:
                return
            total = add_counts(before, part)
            total["folders"] += 1
        else:
            total["files"] += 1
            total["bytes"] += size or 0
        emit("count", dict(total, done=False))
    emit("count", dict(total, done=True))


def apply_stage(state: dict, stage: str, data) -> None:
    """Zapíše výsledok vlákna do stavu okna (state: "info", "disk", "count", "extras")."""
    if not isinstance(data, dict):
        return
    if stage == "basic":
        state["info"] = dict(state.get("info", {}), **data)
    elif stage in ("disk", "count", "extras", "git"):
        state[stage] = data


def state_rows(state: dict, *, human: Callable[[int], str], fmt_time: Callable[[float], str] | None = None,
               dec: str = ".") -> list[tuple[str, str]]:
    """Riadky pre stav okna: state = {"items": počet, "type": text, "info": …, "disk": …, "count": …, "extras": …}."""
    items = state.get("items", 0)
    if items > 1:
        if state.get("count"):
            return summary_rows(items, state["count"], human)
        return [(T("Počet položiek"), group_digits(items))]
    if items == 1:
        extras = state.get("extras") or {}
        return build_rows(dict(state.get("info", {}), **(state.get("disk") or {})), state.get("type", ""), state.get("count"),
                          extras.get("media"), bool(extras.get("media_missing")), extras.get("image"),
                          human=human, fmt_time=fmt_time, dec=dec) + git_rows(state.get("git"))
    return []
