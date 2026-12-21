"""„Poslať do TV alebo projektora“: spoločné jadro pre okno Qt (rsync_commander.py), rscc (rscc.py, rscc_tui.py) a pre appku
na macOS (cez `rscc cast-serve`, JSON riadky na stdin/stdout). Čistý Python (len štandardná knižnica), bez Qt a Textualu.

Verejné API (rovnaké mená a tvary používajú všetky rozhrania):

    discover(timeout=3.0, on_device=None) -> list[dict]     DLNA (SSDP) a Chromecast (mDNS) paralelne, bez duplicít
    classify(path) -> "video" | "audio" | "image" | "slides" | None
    CastSession(device, items, *, ffmpeg, ffprobe, on_status, transcode=False, start_index=0)
        .start() .play() .pause() .toggle() .seek_to(s) .seek_by(d) .next() .previous() .jump(i)
        .set_volume(0..100) .volume_by(d) .mute(bool) .stop()
    Zariadenie = {"id", "kind": "dlna"|"chromecast", "name", "model", "host", "port", + súkromné ovládacie údaje}.
    Stav (on_status, z vlákna jadra – rozhranie si ho prenesie do svojho vlákna):
        {"state": "playing"|"paused"|"buffering"|"stopped"|"error", "index", "count", "title", "position", "duration",
         "volume", "muted", "device", "error", "hint", "final", + občas "items": [{"title", "kind", "slide"}]}
    „final“ = relácia skončila (server zavretý, zariadenie zastavené); „items“ je v stave len keď sa zoznam zmenil
    (prezentácia sa rozbalí na obrázky, takže index a počet sa vzťahujú na tento rozbalený zoznam).

Zásady (bezpečnosť):
- Nič nepočúva, kým používateľ nestlačí Poslať (CastSession.start); po zastavení nepočúva nič (server sa zavrie).
- HTTP server: náhodný token v každej adrese, len vybrané súbory (podľa čísla, z adresy sa nikdy nepoužije cesta), len
  GET a HEAD, len partneri zo súkromných/linkových/loopback adries, viazaný na jednu adresu rozhrania (nikdy 0.0.0.0),
  súbory sa otvárajú s O_NOFOLLOW a len bežné súbory; do logu sa nič nezapisuje.
- Odpovede zariadení (SSDP, popis, mDNS, Cast) sú nedôveryhodné: stropy veľkosti, časové limity, žiadne presmerovania,
  DOCTYPE/ENTITY sa odmietne, adresy ovládania musia ostať na adrese odpovedajúceho zariadenia (súkromnej), texty sa
  čistia (rsc_info.clean_text) a skracujú.
- Chromecast: certifikát zariadenia je vlastnoručne podpísaný (štandard Cast), preto sa neoveruje; správy majú strop 64 KiB
  a polia sa overujú.
- Podprocesy (ffmpeg, ffprobe, pdftoppm, soffice): len zoznam argumentov, „file:“ pred cestou, časové limity, zabitie pri stope.
- Dočasné súbory v súkromnom priečinku (0700), po skončení zmazané.
Texty pre používateľa idú cez T(); volajúci si nastaví vlastný preklad (rsc_cast.T = …).
"""
from __future__ import annotations

import hmac
import http.client
import ipaddress
import json
import math
import mimetypes
import os
import queue
import re
import secrets
import shutil
import socket
import ssl
import stat as stat_mod
import struct
import subprocess
import sys
import contextlib
import tempfile
import threading
import time
import xml.etree.ElementTree as ET
from html import escape as _xml_escape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Callable
from urllib.parse import quote, urljoin, urlsplit

import rsc_info
import rsc_paths
from rsc_info import FFPROBE_FORMATS, clean_text, media_info

ON_WINDOWS = sys.platform == "win32"

SSDP_ADDR = ("239.255.255.250", 1900)
MDNS_ADDR = ("224.0.0.251", 5353)
MEDIA_RENDERER = "urn:schemas-upnp-org:device:MediaRenderer:1"
AVT = "urn:schemas-upnp-org:service:AVTransport:1"
RC = "urn:schemas-upnp-org:service:RenderingControl:1"
CAST_SERVICE = "_googlecast._tcp.local"
CAST_APP_ID = "CC1AD845"   # Default Media Receiver
CAST_PORT = 8009

XML_CAP = 256 * 1024
SOAP_TIMEOUT = 8.0
DESC_TIMEOUT = 4.0
LIVE_TIMEOUT = 15.0    # Chromecast posiela PING každých 5 s; ticho dlhšie ako toto = spojenie je mŕtve
DEADLINE = 10.0        # celkový strop čítania odpovede zariadenia (pomalé „kvapkanie“ po bajte)
CAST_MAX_MESSAGE = 64 * 1024
MAX_LOCATIONS = 64
MAX_NAME = 80
MAX_ITEMS = 2000
SLIDE_WIDTH = 1920
SLIDE_LIMIT = 300
FIREWALL_WAIT = 10.0
POLL_EVERY = 1.0
END_GRACE = 3.0        # po načítaní položky sa koniec prehrávania nehľadá skôr
FALLBACK_WAIT = 12.0   # po tomto čase bez prehrávania sa skúsi prevod

VIDEO_EXT = {"mp4", "m4v", "mkv", "webm", "avi", "mov", "wmv", "flv", "mpg", "mpeg", "m2ts", "mts", "ts", "ogv", "3gp",
             "divx", "asf"}
AUDIO_EXT = {"mp3", "flac", "ogg", "oga", "opus", "wav", "m4a", "aac", "wma", "aiff", "aif", "ac3", "mka"}
IMAGE_EXT = {"jpg", "jpeg", "png", "gif", "webp", "bmp"}
SLIDES_EXT = {"pdf", "ppt", "pptx", "pps", "ppsx", "odp", "key"}
MIME = {"mp4": "video/mp4", "m4v": "video/mp4", "mkv": "video/x-matroska", "webm": "video/webm", "avi": "video/x-msvideo",
        "mov": "video/quicktime", "wmv": "video/x-ms-wmv", "flv": "video/x-flv", "mpg": "video/mpeg", "mpeg": "video/mpeg",
        "m2ts": "video/mp2t", "mts": "video/mp2t", "ts": "video/mp2t", "ogv": "video/ogg", "3gp": "video/3gpp",
        "divx": "video/x-msvideo", "asf": "video/x-ms-asf",
        "mp3": "audio/mpeg", "flac": "audio/flac", "ogg": "audio/ogg", "oga": "audio/ogg", "opus": "audio/ogg",
        "wav": "audio/wav", "m4a": "audio/mp4", "aac": "audio/aac", "wma": "audio/x-ms-wma", "aiff": "audio/aiff",
        "aif": "audio/aiff", "ac3": "audio/ac3", "mka": "audio/x-matroska",
        "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "gif": "image/gif", "webp": "image/webp",
        "bmp": "image/bmp"}
UPNP_CLASS = {"video": "object.item.videoItem", "audio": "object.item.audioItem", "image": "object.item.imageItem.photo"}


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom
    return text


# Anglické znenie všetkých textov jadra (rozhrania si ich pridajú k svojim anglickým textom: EN.update(rsc_cast.EN_TEXTS)).
EN_TEXTS = {
    "Cesta musí byť absolútna.": "The path must be absolute.",
    "Hotovo.": "Done.",
    "Chromecast nespustil prehrávač.": "The Chromecast did not start its player.",
    "Chromecast súbor neprijal.": "The Chromecast did not accept the file.",
    "Chýba pdftoppm (balík poppler) – prezentáciu uložte ako PDF a nainštalujte poppler.":
        "pdftoppm (package poppler) is missing – save the presentation as PDF and install poppler.",
    "Na zariadení sa nič nehrá.": "Nothing is playing on the device.",
    "Nenašiel som sieťové rozhranie, cez ktoré sa dostane zariadenie k tomuto počítači.":
        "I did not find a network interface through which the device can reach this computer.",
    "Neočakávaná chyba: %s": "Unexpected error: %s",
    "Nepodarilo sa pripojiť k Chromecastu.": "Could not connect to the Chromecast.",
    "Nie je čo poslať.": "Nothing to send.",
    "Nie je to bežný súbor: %s": "Not a regular file: %s",
    "Prezentáciu sa nepodarilo previesť na PDF. Uložte ju ako PDF.": "The presentation could not be converted to PDF. Save it as PDF.",
    "Prezentáciu uložte najprv ako PDF (LibreOffice nie je nainštalovaný).":
        "Save the presentation as PDF first (LibreOffice is not installed).",
    "Pripravujem…": "Preparing…",
    "Snímka": "Slide",
    "Spojenie so zariadením sa prerušilo.": "The connection to the device was lost.",
    "Súbor sa nedá otvoriť: %s": "The file cannot be opened: %s",
    "Tento druh súboru sa nedá poslať: %s": "This kind of file cannot be sent: %s",
    "Tento priečinok sa nedá poslať.": "This folder cannot be sent.",
    "Z prezentácie sa nepodarilo urobiť obrázky.": "Could not make images from the presentation.",
    "Zariadenie dalo neplatnú adresu ovládania.": "The device gave an invalid control address.",
    "Zariadenie nemá ovládanie hlasitosti.": "The device has no volume control.",
    "Zariadenie neodpovedá.": "The device does not respond.",
    "Zariadenie ohlásilo chybu.": "The device reported an error.",
    "Zariadenie poslalo nezrozumiteľnú odpoveď.": "The device sent an unreadable response.",
    "Zariadenie poslalo príliš veľkú odpoveď.": "The device sent a response that is too large.",
    "Zariadenie poslalo príliš veľkú správu.": "The device sent a message that is too large.",
    "Zariadenie príkaz odmietlo (%s).": "The device refused the command (%s).",
    "Zariadenie súbor neprehralo, skúšam ho previesť.": "The device did not play the file, trying to convert it.",
    "Zariadenie súbor neprehralo.": "The device did not play the file.",
    "Zariadenie súbor neprijalo (%s).": "The device did not accept the file (%s).",
    "Zariadenie sa k tomuto počítači nedostane – povoľte v bráne firewall prichádzajúce spojenia "
    "a skontrolujte, že sú obe zariadenia v tej istej sieti.":
        "The device cannot reach this computer – allow incoming connections in the firewall and check that both "
        "devices are on the same network.",
    "Zariadenie sa pripája z inej adresy (%s) ako tej, na ktorej sa našlo – ak neprehráva, pripojte ho len cez jedno sieťové pripojenie (Wi-Fi alebo kábel).":
        "The device connects from a different address (%s) than the one it was found at – if it does not play, connect it through one network connection only (Wi-Fi or cable).",
}


class CastError(Exception):
    """Chyba s textom pre používateľa (už preložená)."""


class DlnaFault(CastError):
    def __init__(self, code: int | None, message: str):
        super().__init__(message)
        self.code = code


# ---------------------------------------------------------------- pomocné

def ext_of(name: str) -> str:
    base = name.replace("\\", "/").rsplit("/", 1)[-1]
    return base.rsplit(".", 1)[-1].lower() if "." in base.strip(".") else ""


def classify(path: str) -> str | None:
    """Druh súboru podľa prípony: video, audio, image, slides (prezentácia) alebo None (nepodporované)."""
    if not isinstance(path, str):
        return None
    ext = ext_of(path)
    if ext in VIDEO_EXT:
        return "video"
    if ext in AUDIO_EXT:
        return "audio"
    if ext in IMAGE_EXT:
        return "image"
    if ext in SLIDES_EXT:
        return "slides"
    return None


def is_private_ip(text) -> bool:
    """Súkromná, linková alebo loopback adresa (IPv4/IPv6). Multicast, nešpecifikovaná a verejné adresy nie."""
    try:
        address = ipaddress.ip_address(str(text).split("%", 1)[0])
    except ValueError:
        return False
    if isinstance(address, ipaddress.IPv6Address) and address.ipv4_mapped:
        address = address.ipv4_mapped
    if address.is_multicast or address.is_unspecified:
        return False
    return bool(address.is_private or address.is_link_local or address.is_loopback)


def local_ip(target: str) -> str:
    """Adresa nášho rozhrania, ktorou sa dostaneme k zariadeniu (UDP „connect“ nič neposiela)."""
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.connect((target, 9))
        return probe.getsockname()[0]
    finally:
        probe.close()


def hms(seconds: float) -> str:
    total = max(0, int(seconds))
    return f"{total // 3600}:{total % 3600 // 60:02d}:{total % 60:02d}"


def parse_hms(text) -> float | None:
    """„1:23:45(.5)“ → sekundy; NOT_IMPLEMENTED a podobné → None."""
    match = re.fullmatch(r"\s*([0-9]{1,6}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,6}))?\s*", text or "")
    if not match:
        return None
    return int(match[1]) * 3600 + int(match[2]) * 60 + int(match[3]) + (float("0." + match[4]) if match[4] else 0.0)


def ascii_int(text, max_digits: int = 12) -> int | None:
    """Celé číslo z textu od zariadenia: len ASCII číslice, najviac `max_digits` (str.isdigit() berie aj „²“ a int()
    ochotne zje obrovský reťazec)."""
    if not isinstance(text, str):
        return None
    text = text.strip()
    if not 0 < len(text) <= max_digits or not all("0" <= c <= "9" for c in text):
        return None
    return int(text)


def _number(value, low: float = -1e9, high: float = 1e9) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    if not math.isfinite(value) or not low <= value <= high:
        return None
    return float(value)


def _no_window() -> dict:
    if ON_WINDOWS:
        return {"creationflags": 0x08000000}   # CREATE_NO_WINDOW
    return {"start_new_session": True}


def _kill(proc: subprocess.Popen) -> None:
    try:
        if ON_WINDOWS:
            proc.kill()
        else:
            os.killpg(proc.pid, 9)
    except (OSError, ProcessLookupError, ValueError):
        try:
            proc.kill()
        except OSError:
            pass


def find_tool(name: str) -> str | None:
    """Nástroj (ffmpeg, ffprobe, pdftoppm, soffice) z PATH a známych priečinkov. Vo Windowse len položky s plnou cestou
    a len .exe (shutil.which tam hľadá aj v aktuálnom priečinku, takže podhodený program by sa spustil)."""
    if custom := rsc_paths.custom_for_name(name):   # vlastná cesta z Pomocných nástrojov (len keď prešla kontrolou)
        return custom
    home = os.path.expanduser("~")
    extra = [os.path.join(home, ".local", "bin"), "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]
    if not ON_WINDOWS:
        # Len absolútne položky PATH a pevné priečinky: prázdna alebo relatívna položka by hľadala v aktuálnom
        # priečinku a spustila by podhodený program.
        entries = [e for e in os.environ.get("PATH", "").split(os.pathsep) if e and os.path.isabs(e)]
        for entry in entries + extra:
            candidate = os.path.join(entry, name)
            if os.path.isfile(candidate) and os.access(candidate, os.X_OK):
                return os.path.abspath(candidate)
        return None
    if ON_WINDOWS:
        entries = [e.strip().strip('"') for e in os.environ.get("PATH", "").split(os.pathsep)]
        local = os.environ.get("LOCALAPPDATA")
        if local:
            entries.append(os.path.join(local, "Microsoft", "WinGet", "Links"))
        for entry in entries:
            if not entry or not os.path.isabs(entry) or not os.path.splitdrive(entry)[0]:
                continue
            candidate = os.path.join(entry, name if name.lower().endswith(".exe") else name + ".exe")
            if os.path.isfile(candidate):
                return os.path.abspath(candidate)
        return None
    return None


def _parse_xml(data: bytes):
    """XML z cudzieho zariadenia: strop veľkosti, žiadne DOCTYPE ani ENTITY (útok „billion laughs“), žiadne NUL
    (zakrytie v UTF-16)."""
    if not isinstance(data, (bytes, bytearray)) or len(data) > XML_CAP or b"\x00" in data:
        raise ValueError("xml")
    low = bytes(data).lower()
    if b"<!doctype" in low or b"<!entity" in low:
        raise ValueError("doctype")
    return ET.fromstring(bytes(data))


def _local(tag) -> str:
    return tag.rsplit("}", 1)[-1] if isinstance(tag, str) else ""


def _child_text(element, name: str) -> str:
    for child in element:
        if _local(child.tag) == name:
            return (child.text or "").strip()
    return ""


def _valid_port(value) -> int | None:
    return value if isinstance(value, int) and 1 <= value <= 65535 else None


# ---------------------------------------------------------------- objavovanie: DLNA

def _url_on_host(url: str, host: str) -> tuple[str, int, str] | None:
    """(host, port, cesta s dopytom) alebo None – len http a len adresa `host`, ktorá je súkromná."""
    try:
        parts = urlsplit(url)
        port = parts.port
    except ValueError:
        return None
    if parts.scheme != "http" or not parts.hostname or parts.username or parts.password:
        return None
    if parts.hostname != host or not is_private_ip(host):
        return None
    path = parts.path or "/"
    if parts.query:
        path += "?" + parts.query
    return host, port or 80, path


def parse_description(data: bytes, location: str, source_ip: str) -> dict | None:
    """Popis zariadenia UPnP (XML) → zariadenie DLNA alebo None. Všetky adresy ovládania musia ostať na adrese
    odpovedajúceho zariadenia (súkromnej)."""
    try:
        root = _parse_xml(data)
    except (ValueError, ET.ParseError, RecursionError, MemoryError):
        return None
    if _url_on_host(location, source_ip) is None:
        return None
    base = _child_text(root, "URLBase") or location
    device = next((c for c in root if _local(c.tag) == "device"), None)
    if device is None:
        return None
    control = rc_control = None
    for element in root.iter():
        if _local(element.tag) != "service":
            continue
        kind = _child_text(element, "serviceType")
        raw = _child_text(element, "controlURL")
        if not raw or len(raw) > 512:
            continue
        try:
            url = urljoin(base, raw)
        except ValueError:
            continue
        if _url_on_host(url, source_ip) is None:
            continue
        if kind.startswith("urn:schemas-upnp-org:service:AVTransport:") and control is None:
            control = url
        elif kind.startswith("urn:schemas-upnp-org:service:RenderingControl:") and rc_control is None:
            rc_control = url
    if control is None:
        return None
    parsed = _url_on_host(control, source_ip)
    name = clean_text(_child_text(device, "friendlyName"), MAX_NAME) or source_ip
    model = clean_text(_child_text(device, "modelName"), MAX_NAME)
    udn = clean_text(_child_text(device, "UDN"), 80)
    ident = "dlna:" + (udn if udn else f"{source_ip}:{parsed[1]}")
    return {"id": ident, "kind": "dlna", "name": name, "model": model, "host": source_ip, "port": parsed[1],
            "control": control, "rc": rc_control}


def read_limited(response, cap: int, deadline: float) -> bytes:
    """Prečíta najviac `cap` bajtov odpovede, no najneskôr do `deadline` (okrem časového limitu jednej operácie)."""
    chunks: list[bytes] = []
    total = 0
    while total < cap:
        if time.monotonic() > deadline:
            raise OSError("deadline")
        # read1: jedno čítanie zo socketu (read(n) by čakal na plných n bajtov, čiže pomalé „kvapkanie“ by deadline obišlo)
        chunk = response.read1(min(8192, cap - total))
        if not chunk:
            break
        chunks.append(chunk)
        total += len(chunk)
    return b"".join(chunks)


def fetch_description(location: str, source_ip: str) -> dict | None:
    target = _url_on_host(location, source_ip)
    if target is None:
        return None
    host, port, path = target
    connection = http.client.HTTPConnection(host, port, timeout=DESC_TIMEOUT)
    try:
        connection.request("GET", path, headers={"Connection": "close", "User-Agent": "rsync-commander"})
        response = connection.getresponse()
        if response.status != 200:   # presmerovanie (3xx) sa nenasleduje
            return None
        data = read_limited(response, XML_CAP + 1, time.monotonic() + DEADLINE)
    except (OSError, http.client.HTTPException, ValueError):
        return None
    finally:
        connection.close()
    if len(data) > XML_CAP:
        return None
    return parse_description(data, location, source_ip)


def parse_ssdp_response(data: bytes) -> str | None:
    """LOCATION z odpovede SSDP (HTTP/1.1 200 OK alebo NOTIFY) alebo None."""
    if not isinstance(data, bytes) or len(data) > 4096:
        return None
    lines = data.decode("utf-8", "replace").split("\r\n")
    if not lines or not (lines[0].startswith("HTTP/1.1 200") or lines[0].startswith("NOTIFY")):
        return None
    for line in lines[1:40]:
        name, _, value = line.partition(":")
        if name.strip().lower() == "location":
            value = value.strip()
            return value if 0 < len(value) <= 512 else None
    return None


def _ssdp_search(target: tuple, deadline: float, emit: Callable[[dict], None]) -> None:
    message = ("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n"
               f"ST: {MEDIA_RENDERER}\r\nUSER-AGENT: rsync-commander\r\n\r\n").encode()
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    except OSError:
        return
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 2)
    sock.settimeout(0.3)
    seen: set[str] = set()
    workers: list[threading.Thread] = []

    def fetch(location: str, source: str) -> None:
        device = fetch_description(location, source)
        if device:
            emit(device)

    try:
        sent = 0
        next_send = 0.0
        while time.monotonic() < deadline:
            if sent < 2 and time.monotonic() >= next_send:
                try:
                    sock.sendto(message, target)
                except OSError:
                    pass
                sent += 1
                next_send = time.monotonic() + 0.8
            try:
                data, (source, _port) = sock.recvfrom(4096)
            except socket.timeout:
                continue
            except OSError:
                break
            location = parse_ssdp_response(data)
            if not location or not is_private_ip(source) or location in seen or len(seen) >= MAX_LOCATIONS:
                continue
            seen.add(location)
            worker = threading.Thread(target=fetch, args=(location, source), daemon=True)
            worker.start()
            workers.append(worker)
    finally:
        sock.close()
    for worker in workers:
        worker.join(max(0.1, DESC_TIMEOUT + 1))


# ---------------------------------------------------------------- objavovanie: Chromecast (mDNS)

def _dns_name(buf: bytes, pos: int) -> tuple[str, int]:
    """Meno v balíku DNS aj s kompresiou (ukazovateľ); najviac 16 skokov, 255 bajtov. ValueError pri chybe."""
    labels: list[str] = []
    end = None
    jumps = 0
    total = 0
    while True:
        if pos >= len(buf):
            raise ValueError("truncated")
        length = buf[pos]
        if length == 0:
            pos += 1
            break
        if length & 0xC0 == 0xC0:
            if pos + 1 >= len(buf):
                raise ValueError("truncated")
            if end is None:
                end = pos + 2
            jumps += 1
            pos = ((length & 0x3F) << 8) | buf[pos + 1]
            if jumps > 16 or pos >= len(buf):
                raise ValueError("loop")
            continue
        if length & 0xC0:
            raise ValueError("label")
        if pos + 1 + length > len(buf):
            raise ValueError("truncated")
        total += length + 1
        if total > 255:
            raise ValueError("long name")
        labels.append(buf[pos + 1:pos + 1 + length].decode("utf-8", "replace"))
        pos += 1 + length
    return ".".join(labels), (end if end is not None else pos)


def build_mdns_query(unicast: bool) -> bytes:
    name = b"".join(bytes([len(part)]) + part.encode() for part in CAST_SERVICE.split(".")) + b"\x00"
    return struct.pack(">6H", 0, 0, 1, 0, 0, 0) + name + struct.pack(">HH", 12, 0x8001 if unicast else 1)


def parse_mdns(packet: bytes, source_ip: str) -> list[dict]:
    """Odpoveď mDNS → zariadenia Chromecast. Ohraničený rozbor: všetky posuny sa kontrolujú, počty sú obmedzené,
    pri akejkoľvek chybe sa vráti to, čo sa dovtedy zistilo (nič sa nevyhodí). Adresa zariadenia je adresa odosielateľa."""
    if not isinstance(packet, bytes) or not 12 <= len(packet) <= 9000 or not is_private_ip(source_ip):
        return []
    _ident, flags, qd, an, ns, ar = struct.unpack(">6H", packet[:12])
    if not flags & 0x8000 or max(qd, an, ns, ar) > 100:
        return []
    srv: dict[str, tuple[int, str]] = {}
    txt: dict[str, dict[str, str]] = {}
    pointers: set[str] = set()
    pos = 12
    try:
        for _ in range(qd):
            _, pos = _dns_name(packet, pos)
            pos += 4
        for _ in range(an + ns + ar):
            name, pos = _dns_name(packet, pos)
            if pos + 10 > len(packet):
                break
            rtype, _rclass, _ttl, length = struct.unpack(">HHIH", packet[pos:pos + 10])
            pos += 10
            if pos + length > len(packet):
                break
            rdata_end = pos + length
            name = name.lower()
            if rtype == 12 and name == CAST_SERVICE:
                target, _ = _dns_name(packet, pos)
                if len(pointers) < 64:
                    pointers.add(target)
            elif rtype == 33 and length >= 7:
                port = struct.unpack(">H", packet[pos + 4:pos + 6])[0]
                target, _ = _dns_name(packet, pos + 6)
                srv[name] = (port, target)
            elif rtype == 16:
                values: dict[str, str] = {}
                i = pos
                while i < rdata_end and len(values) < 32:
                    size = packet[i]
                    if i + 1 + size > rdata_end:
                        break
                    entry = packet[i + 1:i + 1 + size].decode("utf-8", "replace")
                    key, _, value = entry.partition("=")
                    values.setdefault(key.lower(), value)
                    i += 1 + size
                txt[name] = values
            pos = rdata_end
    except (ValueError, IndexError, struct.error):
        pass
    suffix = "." + CAST_SERVICE
    instances: dict[str, str] = {}
    for candidate in sorted(pointers) + sorted(list(srv) + list(txt)):
        if candidate.lower().endswith(suffix):
            instances.setdefault(candidate.lower(), candidate)   # veľkosť písmen sa nerozlišuje
    devices = []
    for low, instance in list(instances.items())[:16]:
        values = txt.get(low, {})
        port = _valid_port(srv.get(low, (CAST_PORT, ""))[0]) or CAST_PORT
        label = instance[:-len(suffix)] if instance.lower().endswith(suffix) else instance
        name = clean_text(values.get("fn") or label, MAX_NAME) or source_ip
        model = clean_text(values.get("md", ""), MAX_NAME)
        ident = clean_text(values.get("id") or label, 80)
        devices.append({"id": "cast:" + ident, "kind": "chromecast", "name": name, "model": model, "host": source_ip,
                        "port": port})
    return devices


def _mdns_search(target: tuple, deadline: float, emit: Callable[[dict], None]) -> None:
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    except OSError:
        return
    sock.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 255)
    sock.settimeout(0.3)
    try:
        sent = 0
        next_send = 0.0
        while time.monotonic() < deadline:
            if sent < 3 and time.monotonic() >= next_send:
                try:
                    sock.sendto(build_mdns_query(sent % 2 == 0), target)   # s bitom QU (odpoveď priamo nám) a bez neho
                except OSError:
                    pass
                sent += 1
                next_send = time.monotonic() + 0.7
            try:
                data, (source, _port) = sock.recvfrom(9000)
            except socket.timeout:
                continue
            except OSError:
                break
            for device in parse_mdns(data, source):
                emit(device)
    finally:
        sock.close()


def discover(timeout: float = 3.0, on_device: Callable[[dict], None] | None = None, *,
             ssdp_target: tuple = SSDP_ADDR, mdns_target: tuple = MDNS_ADDR,
             protocols: tuple = ("dlna", "chromecast")) -> list[dict]:
    """Nájde zariadenia (DLNA a Chromecast paralelne); `on_device(zariadenie)` sa volá z vlákien jadra hneď, ako sa
    zariadenie nájde. Vráti zoznam bez duplicít podľa id. `ssdp_target`/`mdns_target` sú pre testy (adresa, ktorej sa
    pýta; v teste 127.0.0.1, takže sa nič nevysiela do siete)."""
    found: dict[str, dict] = {}
    lock = threading.Lock()

    def emit(device: dict) -> None:
        with lock:
            if device["id"] in found:
                return
            found[device["id"]] = device
        if on_device:
            try:
                on_device(device)
            except Exception:   # noqa: BLE001 – chyba rozhrania nesmie zhodiť hľadanie
                pass

    deadline = time.monotonic() + max(0.2, float(timeout))
    workers = []
    if "dlna" in protocols:
        workers.append(threading.Thread(target=_ssdp_search, args=(ssdp_target, deadline, emit), daemon=True))
    if "chromecast" in protocols:
        workers.append(threading.Thread(target=_mdns_search, args=(mdns_target, deadline, emit), daemon=True))
    for worker in workers:
        worker.start()
    for worker in workers:
        worker.join(max(0.5, timeout) + DESC_TIMEOUT + 3)
    with lock:
        return list(found.values())


def probe_host(host: str) -> dict | None:
    """Zariadenie zadané adresou (rscc cast --to IP), keď sa neozvalo na vyhľadávanie: Chromecast počúva na porte 8009.
    Len súkromné adresy; nič sa neposiela, len sa skúsi spojenie."""
    if not is_private_ip(host):
        return None
    try:
        socket.create_connection((host, CAST_PORT), timeout=2.0).close()
    except OSError:
        return None
    return {"id": "cast:" + host, "kind": "chromecast", "name": host, "model": "", "host": host, "port": CAST_PORT}


def public_device(device: dict) -> dict:
    """Len údaje, ktoré patria rozhraniu (bez adries ovládania)."""
    return {key: device.get(key) for key in ("id", "kind", "name", "model", "host", "port")}


# ---------------------------------------------------------------- prevod (ffmpeg) a rozhodnutie

CHROMECAST_VIDEO = {"h264", "vp8", "vp9"}
CHROMECAST_AUDIO = {"aac", "mp3", "opus", "vorbis", "flac", "pcm_s16le"}
CHROMECAST_CONTAINERS = {"mp4", "m4v", "webm", "mov"}
CHROMECAST_AUDIO_EXT = {"mp3", "m4a", "aac", "ogg", "oga", "opus", "flac", "wav"}
CHROMECAST_IMAGE_EXT = {"jpg", "jpeg", "png", "gif", "webp"}
CHROMECAST_MAX_W, CHROMECAST_MAX_H = 1920, 1080      # cieľ prevodu pre každý Chromecast
# Modely (mDNS „md“), o ktorých vieme, že zvládnu 4K a HEVC. Všetko ostatné (aj neznámy model) = bezpečný cieľ 1080p H.264.
CHROMECAST_UHD_MODELS = ("chromecast ultra", "google tv", "tv streamer", "shield", "4k", "uhd")
# H.264: (kód úrovne, max. makrobloky v snímke, max. makrobloky za sekundu) – od 3.0; 4.0 sa preskakuje (4.1 má rovnaké limity)
H264_LEVELS = ((30, 1620, 40500), (31, 3600, 108000), (32, 5120, 216000), (41, 8192, 245760), (42, 8704, 522240),
               (50, 22080, 589824), (51, 36864, 983040), (52, 36864, 2073600))
TRIAL_SECONDS = 9.0        # koľko filmu sa skúšobne prevedie, aby sa zmeral rýchlosť prevodu
TRIAL_TIMEOUT = 45.0
TRIAL_BUDGET = 60.0         # celkový čas všetkých skúšobných prevodov pri jednom výbere (viac krokov rebríčka sa nesčítava)
REALTIME_MIN = 1.3         # prevod musí bežať aspoň 1,3× rýchlejšie ako prehrávanie
LOAD_TIMEOUT = 45.0        # po tomto čase bez prehrávania (zariadenie niečo dostalo, no nezačalo) je to odmietnutie
HEAVY_PIXEL_RATE = 1920 * 1080 * 24 / 2   # od tohto počtu bodov za sekundu sa rýchlosť prevodu najprv zmeria


def device_caps(device: dict | None) -> dict:
    """Čo vie zariadenie podľa názvu modelu: {"uhd": 4K a HEVC}. Neznámy model = len bezpečný základ (1080p H.264)."""
    model = str((device or {}).get("model") or "").lower()
    uhd = (device or {}).get("kind") == "chromecast" and any(part in model for part in CHROMECAST_UHD_MODELS)
    return {"uhd": bool(uhd), "hevc": bool(uhd)}


def h264_level(width: int | None, height: int | None, fps: float | None) -> str:
    """Najnižšia úroveň H.264 (od 3.0), do ktorej sa výstup zmestí (rozmery a snímky za sekundu)."""
    if not width or not height:
        return "4.1"
    blocks = -(-width // 16) * -(-height // 16)
    rate = blocks * (fps or 30.0)
    for code, max_frame, max_rate in H264_LEVELS:
        if blocks <= max_frame and rate <= max_rate:
            return f"{code // 10}.{code % 10}"
    return "5.2"


def _level_number(text: str) -> float:
    try:
        return float(text)
    except ValueError:
        return 0.0


def hdr_kind(video: dict | None) -> str | None:
    """"pq" (HDR10, Dolby Vision 8), "hlg", "wide" (10-bitové SDR so širokou gamou BT.2020) alebo None."""
    video = video or {}
    transfer = str(video.get("color_transfer") or "")
    if transfer == "smpte2084":
        return "pq"
    if transfer == "arib-std-b67":
        return "hlg"
    pix = str(video.get("pix_fmt") or "")
    if "10" in pix and (video.get("color_primaries") == "bt2020" or str(video.get("color_space") or "").startswith("bt2020")):
        return "wide"
    return None


def _is_8bit(video: dict) -> bool:
    pix = str(video.get("pix_fmt") or "")
    return not pix or pix in ("yuv420p", "yuvj420p", "nv12")


def h264_copy_ok(video: dict, device_kind: str) -> bool:
    """Dá sa video H.264 poslať bez prekódovania? Chromecast: 8-bit 4:2:0, najviac 1920×1080, úroveň najviac 4.2."""
    if video.get("codec") != "h264" or not _is_8bit(video):
        return False
    if device_kind != "chromecast":
        return True
    width, height, level = video.get("width"), video.get("height"), video.get("level")
    if (width or 0) > CHROMECAST_MAX_W or (height or 0) > CHROMECAST_MAX_H + 8:
        return False
    return not (isinstance(level, int) and level > 42)


def video_plan(video: dict | None, device_kind: str) -> dict:
    """Výstup prevodu videa: rozmery (Chromecast najviac 1080p, nikdy sa nezväčšuje, párne), strop snímok za sekundu,
    úroveň H.264, druh HDR. Pri neznámych údajoch (None) sa vráti len cieľ."""
    plan: dict = {"target": device_kind}
    video = video or {}
    width, height, fps = video.get("width"), video.get("height"), video.get("fps")
    if width and height:
        out_w, out_h = width, height
        if device_kind == "chromecast" and (width > CHROMECAST_MAX_W or height > CHROMECAST_MAX_H):
            factor = min(CHROMECAST_MAX_W / width, CHROMECAST_MAX_H / height)
            out_w, out_h = int(width * factor), int(height * factor)
        out_w, out_h = max(2, out_w - out_w % 2), max(2, out_h - out_h % 2)
        plan.update(src_width=width, src_height=height, width=out_w, height=out_h,
                    scale=(out_w, out_h) != (width, height))
    cap = 60 if (height or 0) <= CHROMECAST_MAX_H else 30
    out_fps = fps
    if fps and fps > cap + 0.5:
        plan["fps_cap"] = cap
        out_fps = cap
    if plan.get("width"):
        level = h264_level(plan["width"], plan["height"], out_fps)
        if device_kind == "chromecast" and _level_number(level) < 4.1:
            level = "4.1"
        plan["level"] = level
    elif device_kind == "chromecast":
        plan["level"] = "4.1"
    kind = hdr_kind(video)
    if kind:
        plan["hdr"] = kind
    elif not _is_8bit(video):
        plan["pixconv"] = True
    return plan


def decide_transcode(device_kind: str, kind: str, ext: str, info: dict | None, force: bool, can_convert: bool,
                     caps: dict | None = None) -> dict | None:
    """Má sa položka previesť? None = poslať tak, ako je. Inak {"mode": "video"|"audio"|"image", "vcopy": bool, + plán videa}."""
    if kind == "slides":
        return None
    if not can_convert:
        return None
    caps = caps or {}
    if kind == "image":
        if device_kind == "chromecast" and ext not in CHROMECAST_IMAGE_EXT:
            return {"mode": "image", "vcopy": False}
        return {"mode": "image", "vcopy": False} if force and ext not in ("jpg", "jpeg") else None
    video = (info or {}).get("video") or []
    audio = (info or {}).get("audio") or []
    first = video[0] if video else {}
    vcodec = first.get("codec", "")
    vcopy = bool(video) and h264_copy_ok(first, device_kind) if video else False
    if kind == "audio":
        need = force or (device_kind == "chromecast" and ext not in CHROMECAST_AUDIO_EXT)
        return {"mode": "audio", "vcopy": False} if need else None
    need = force
    if device_kind == "chromecast" and not need:
        container = (info or {}).get("container") or ""
        if info is None:
            need = ext not in ("mp4", "m4v", "webm")
        else:
            allowed = CHROMECAST_VIDEO | ({"hevc"} if caps.get("hevc") and ext in ("mp4", "m4v", "mov") else set())
            too_big = not caps.get("uhd") and ((first.get("width") or 0) > CHROMECAST_MAX_W
                                               or (first.get("height") or 0) > CHROMECAST_MAX_H + 8)
            need = (container.split(",")[0] not in CHROMECAST_CONTAINERS and ext not in ("mp4", "m4v", "webm")) \
                or (vcodec and vcodec not in allowed) \
                or any(a["codec"] not in CHROMECAST_AUDIO for a in audio[:1]) \
                or (vcodec == "h264" and not h264_copy_ok(first, device_kind)) \
                or (vcodec in ("vp8", "vp9", "hevc") and too_big) \
                or (vcodec != "h264" and not _is_8bit(first) and vcodec != "hevc") \
                or (vcodec in ("vp8", "vp9") and hdr_kind(first) is not None)
    if not need:
        return None
    config: dict = {"mode": "video", "vcopy": vcopy}
    if not vcopy:
        config.update(video_plan(first if video else None, device_kind))
    return config


def ffmpeg_features(ffmpeg: str, cache: dict = {}) -> dict:  # noqa: B006 – vedomá vyrovnávacia pamäť (raz na ffmpeg)
    """Aké filtre a kodéry ffmpeg má: {"filters": {...}, "encoders": {...}}. Spustí sa raz na každý ffmpeg (s časovým limitom)."""
    if ffmpeg in cache:
        return cache[ffmpeg]
    result: dict = {"filters": set(), "encoders": set()}
    for key, flag in (("filters", "-filters"), ("encoders", "-encoders")):
        try:
            out = subprocess.run([ffmpeg, "-hide_banner", flag], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL, timeout=10, **_no_window()).stdout[:400000]
        except (OSError, ValueError, subprocess.SubprocessError):
            continue
        for line in out.decode("utf-8", "replace").splitlines():
            parts = line.split()
            if len(parts) >= 2 and 2 <= len(parts[0]) <= 7 and re.fullmatch(r"[A-Za-z0-9_]+", parts[1]):
                result[key].add(parts[1])
    cache[ffmpeg] = result
    return result


def choose_tonemap(kind: str | None, features: dict) -> str | None:
    """Ako previesť HDR na SDR: "zscale" (zscale+tonemap), "placebo" (libplacebo), "basic" (len bežné filtre ffmpeg:
    tabuľky lutrgb + colorchannelmixer), "colorspace" (10-bit SDR so širokou gamou), "plain" (nič lepšie nie je)."""
    filters = features.get("filters") or set()
    if kind in ("pq", "hlg"):
        if {"zscale", "tonemap"} <= filters:
            return "zscale"
        if "libplacebo" in filters:
            return "placebo"
        if {"lutrgb", "colorchannelmixer", "scale"} <= filters:
            return "basic"
        return "plain"
    if kind == "wide":
        return "colorspace" if "colorspace" in filters else "plain"
    return None


# Prevod HDR → SDR bez zscale: tabuľky lutrgb po zložkách (16-bit). Prenosová funkcia → svetlo v nitoch → jas relatívne
# k bielej (TONE_WHITE nitov = 1,0) → mäkké „rameno“ nad kolenom TONE_KNEE → lineárne 0..1; potom matica BT.2020→BT.709
# v lineárnom svetle a nakoniec prenosová funkcia BT.709.
TONE_WHITE = 140.0
TONE_KNEE = 0.55
_PQ = "pow(max(pow(X,1/78.84375)-0.8359375,0)/(18.8515625-18.6875*pow(X,1/78.84375)),1/0.1593017578125)*10000"
_HLG = "1000*pow(if(lte(X,0.5),X*X/3,(exp((X-0.55991073)/0.17883277)+0.28466892)/12),1.2)"


def _tone_expression(kind: str) -> str:
    nits = _PQ if kind == "pq" else _HLG
    nits = nits.replace("X", "(val/maxval)")
    u = f"(({nits})/{TONE_WHITE})"
    k = TONE_KNEE
    return f"clip(maxval*if(lt({u},{k}),{u},{k}+{1 - k}*(1-exp(-({u}-{k})/{1 - k}))),0,maxval)"


_OETF709 = "clip(maxval*if(lt(val/maxval,0.018),4.5*val/maxval,1.099*pow(val/maxval,0.45)-0.099),0,maxval)"
# BT.2020 → BT.709 (lineárne svetlo)
_GAMUT = ("rr=1.6605:rg=-0.5876:rb=-0.0728:gr=-0.1246:gg=1.1329:gb=-0.0083:br=-0.0181:bg=-0.1006:bb=1.1187")


def video_filters(config: dict) -> list[str]:
    """Reťaz filtrov (-vf) pre prevod videa: zmenšenie, strop snímok, HDR → SDR, 8-bit 4:2:0."""
    filters: list[str] = []
    width, height = config.get("width"), config.get("height")
    kind, method = config.get("hdr"), config.get("tonemap")
    basic = kind in ("pq", "hlg") and method == "basic"
    if config.get("fps_cap"):
        filters.append(f"fps={int(config['fps_cap'])}")
    if config.get("scale") and width and height and not basic:
        filters.append(f"scale={width}:{height}:flags=bicubic")
    elif config.get("target") == "chromecast" and not width:
        filters.append("scale=w='min(1920,iw)':h=-2:flags=bicubic")   # neznáme rozmery: aspoň šírka do 1920
    if kind in ("pq", "hlg") and method == "zscale":
        tin = "smpte2084" if kind == "pq" else "arib-std-b67"
        filters += [f"zscale=tin={tin}:min=bt2020nc:pin=bt2020:rin=tv:t=linear:npl=100", "format=gbrpf32le",
                    "zscale=p=bt709", "tonemap=tonemap=hable:desat=0", "zscale=t=bt709:m=bt709:r=tv"]
    elif kind in ("pq", "hlg") and method == "placebo":
        filters.append("libplacebo=tonemapping=bt.2390:colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:format=yuv420p")
    elif kind in ("pq", "hlg") and method == "basic":
        tone = _tone_expression(kind)
        size = f"{width}:{height}:" if config.get("scale") and width and height else ""
        filters += [f"scale={size}in_color_matrix=bt2020:in_range=tv:out_range=pc:flags=bicubic+accurate_rnd+full_chroma_int",
                    "format=gbrp16le", f"lutrgb=r='{tone}':g='{tone}':b='{tone}'", f"colorchannelmixer={_GAMUT}",
                    f"lutrgb=r='{_OETF709}':g='{_OETF709}':b='{_OETF709}'",
                    "scale=in_range=pc:out_range=tv:out_color_matrix=bt709:flags=bicubic+accurate_rnd+full_chroma_int"]
    elif kind == "wide" and method == "colorspace":
        filters.append("colorspace=all=bt709:iall=bt2020:fast=1")
    if kind in ("pq", "hlg", "wide") and method not in (None, "plain"):
        filters.append("setparams=color_primaries=bt709:color_trc=bt709:colorspace=bt709:range=tv")   # výstup je BT.709 SDR
    filters.append("format=yuv420p")
    return filters


def build_ffmpeg_command(ffmpeg: str, path: str, config: dict, start: float = 0.0, limit: float | None = None) -> list[str]:
    """Príkaz ffmpeg (zoznam argumentov, nikdy shell) pre prevod do rúry. Cesta ide ako „file:“ + absolútna.
    `limit` (sekundy): skúšobný beh do „null“ (meranie rýchlosti), nie do rúry."""
    command = [ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-protocol_whitelist", "file",
               "-format_whitelist", FFPROBE_FORMATS]
    if start and start > 0 and config["mode"] != "image":
        command += ["-ss", f"{float(start):.3f}"]
    command += ["-i", "file:" + os.path.abspath(path)]
    mode = config["mode"]
    if mode == "image":
        command += ["-frames:v", "1", "-vf", f"scale='min({SLIDE_WIDTH},iw)':-2", "-q:v", "3", "-f", "mjpeg", "pipe:1"]
    elif mode == "audio":
        command += ["-vn", "-map", "0:a:0", "-c:a", "aac", "-b:a", "192k", "-ac", "2"]
        command += ["-t", f"{limit:.1f}", "-f", "null", "-"] if limit else ["-f", "adts", "pipe:1"]
    else:
        command += ["-map", "0:v:0", "-map", "0:a:0?", "-sn", "-dn"]
        if config.get("vcopy"):
            command += ["-c:v", "copy"]
        else:
            command += ["-vf", ",".join(video_filters(config))]
            chromecast = config.get("target") == "chromecast"
            level = ["-level", str(config["level"])] if config.get("level") else []
            if config.get("encoder") == "h264_videotoolbox":
                command += ["-c:v", "h264_videotoolbox", "-b:v", "8M", "-maxrate", "12M", "-profile:v", "high"] + level
            else:
                command += ["-c:v", "libx264", "-preset", config.get("preset") or "veryfast", "-crf", "21"]
                command += ["-maxrate", "16M", "-bufsize", "24M"] if chromecast else []
                command += ["-profile:v", "high"] + level
            command += ["-pix_fmt", "yuv420p", "-force_key_frames", "expr:gte(t,n_forced*2)"]
            if config.get("hdr") in ("pq", "hlg", "wide") and config.get("tonemap") not in (None, "plain"):
                command += ["-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709", "-color_range", "tv"]
        command += ["-c:a", "aac", "-b:a", "192k", "-ac", "2", "-ar", "48000"]
        command += ["-t", f"{limit:.1f}", "-f", "null", "-"] if limit else \
            ["-movflags", "frag_keyframe+empty_moov+default_base_moof", "-f", "mp4", "pipe:1"]
    return command


def command_for_log(command: list[str], path: str) -> str:
    """Príkaz do logu: celá cesta k súboru sa nahradí len názvom (cesty sú súkromné)."""
    full = "file:" + os.path.abspath(path)
    name = "file:" + os.path.basename(path)
    return " ".join(name if part == full else part for part in command)


def transcoded_mime(config: dict) -> str:
    return {"image": "image/jpeg", "audio": "audio/aac"}.get(config["mode"], "video/mp4")


def trial_encode(ffmpeg: str, path: str, config: dict, start: float, seconds: float,
                 cancel: threading.Event | None = None, timeout: float = TRIAL_TIMEOUT) -> tuple[bool, float | None, str]:
    """Skúšobný prevod niekoľkých sekúnd do „null“: (podarilo sa, rýchlosť = sekundy filmu / sekundy behu, koniec chybového
    výstupu). Rýchlosť sa meria z priebehu (-progress) bez rozbehu: otvorenie súboru a spustenie dekodéra by ju pri krátkej
    ukážke zhoršilo. Ohraničené časom a zrušiteľné."""
    command = build_ffmpeg_command(ffmpeg, path, config, start, limit=seconds)
    command[1:1] = ["-progress", "pipe:1", "-stats_period", "0.5"]
    began = time.monotonic()
    try:
        # Chybový výstup ide cez rúru a drží sa len jeho koniec (pevný strop pamäte aj disku; dočasný súbor by mohol rásť donekonečna).
        proc = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **_no_window())
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        return False, None, clean_text(str(error), 200)
    err_box = [b""]
    err_reader = threading.Thread(target=_tail_reader, args=(proc.stderr, err_box, 2000), daemon=True)
    err_reader.start()
    points: list[tuple[float, float]] = []   # (čas behu, spracovaný čas filmu)

    def read_progress() -> None:
        try:
            for raw in proc.stdout:
                if raw.startswith(b"out_time_us="):
                    value = ascii_int(raw[12:].strip().decode("ascii", "replace"), 14)
                    if value is not None and len(points) < 400:
                        points.append((time.monotonic(), value / 1e6))
        except (OSError, ValueError):
            pass

    reader = threading.Thread(target=read_progress, daemon=True)
    reader.start()
    try:
        while proc.poll() is None:
            if (cancel is not None and cancel.is_set()) or time.monotonic() - began > timeout:
                _kill(proc)
                break
            time.sleep(0.05)
        try:
            proc.wait(timeout=5)
        except subprocess.SubprocessError:
            pass
        reader.join(1)
        err_reader.join(1)
        wall = max(0.01, time.monotonic() - began)
        tail = err_box[0].decode("utf-8", "replace")
    finally:
        for pipe in (proc.stdout, proc.stderr):
            if pipe:
                with contextlib.suppress(OSError, ValueError):
                    pipe.close()
    ok = proc.returncode == 0
    if not ok:
        return False, None, tail
    steady = [point for point in points if point[1] >= 1.0]
    if len(steady) >= 2 and steady[-1][0] - steady[0][0] >= 0.5 and steady[-1][1] > steady[0][1]:
        return True, (steady[-1][1] - steady[0][1]) / (steady[-1][0] - steady[0][0]), tail
    return True, seconds / wall, tail


# ---------------------------------------------------------------- log relácie (jeden súbor na reláciu)

LOG_KEEP = 20
LOG_MAX_BYTES = 512 * 1024
LOG_LINE_MAX = 1500
_LOG_NAME = re.compile(r"cast-[0-9]{8}-[0-9]{6}-[0-9]+(?:-[0-9]+)?\.log")


def cast_log_folder() -> str:
    """Priečinok logov Poslať do TV: podpriečinok „cast“ v priečinku logov appky (rovnaké miesto ako logy prenosov)."""
    try:
        portable = rsc_paths.folder("logs")
    except (OSError, ValueError):
        portable = None
    if portable:
        base = str(portable)
    elif ON_WINDOWS:
        base = os.path.join(os.environ.get("LOCALAPPDATA") or os.path.join(os.path.expanduser("~"), "AppData", "Local"),
                            "Rsync Commander", "Logs")
    elif sys.platform == "darwin":
        base = os.path.join(os.path.expanduser("~"), "Library", "Logs", "RsyncCommander")
    else:
        base = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(os.path.expanduser("~"), ".local", "state"),
                            "rsynccommander", "logs")
    return os.path.join(base, "cast")


def log_clean(text) -> str:
    """Jeden bezpečný riadok: riadiace a neviditeľné znaky sa nahradia \\xNN / \\uNNNN, nový riadok \\n."""
    out = []
    for char in str(text):
        if char == "\n":
            out.append("\\n")
        elif char == "\t":
            out.append(" ")
        elif char.isprintable() or char == " ":
            out.append(char)
        else:
            code = ord(char)
            out.append(f"\\x{code:02x}" if code < 256 else f"\\u{code:04x}")
    return "".join(out)


class CastLog:
    """Text súbor jednej relácie (práva 0600, časové značky). Do logu nejdú tokeny ani adresy s tokenom (adresy sa nahradia
    <url>, tajné reťazce <token>), cesty k súborom sa skracujú na názov. Chyba zápisu nikdy nezhodí reláciu."""

    def __init__(self, folder: str | None = None, keep: int = LOG_KEEP):
        self.folder = folder or os.environ.get("RSC_CAST_LOG_DIR") or cast_log_folder()
        self.keep = keep
        self.path: str | None = None
        self._fd: int | None = None
        self._failed = False
        self._bytes = 0
        self._lock = threading.Lock()
        self._secrets: set[str] = set()
        self._paths: dict[str, str] = {}

    def add_secret(self, value: str) -> None:
        if value and len(value) >= 8:
            self._secrets.add(value)

    def add_path(self, path: str) -> None:
        full = os.path.abspath(path)
        self._paths[full] = os.path.basename(full)

    def redact(self, text) -> str:
        text = str(text)
        for secret in self._secrets:
            text = text.replace(secret, "<token>")
        for full, name in sorted(self._paths.items(), key=lambda pair: -len(pair[0])):
            text = text.replace(full, name)
        text = re.sub(r"[A-Za-z][A-Za-z0-9+.-]*://[^\s'\"<>]+", "<url>", text)
        home = os.path.expanduser("~")
        if len(home) > 1:
            text = text.replace(home, "~")
        return text

    def _open(self) -> bool:
        if self._fd is not None:
            return True
        if self._failed:
            return False
        try:
            os.makedirs(self.folder, mode=0o700, exist_ok=True)
            stamp = time.strftime("%Y%m%d-%H%M%S")
            flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_BINARY", 0)
            for number in range(100):
                name = f"cast-{stamp}-{os.getpid()}" + (f"-{number}" if number else "") + ".log"
                path = os.path.join(self.folder, name)
                try:
                    self._fd = os.open(path, flags, 0o600)
                except FileExistsError:
                    continue
                self.path = path
                break
            if self._fd is None:
                raise OSError("no free name")
            if not ON_WINDOWS:
                os.fchmod(self._fd, 0o600)
        except OSError:
            self._failed = True
            return False
        self._rotate()
        return True

    def _rotate(self) -> None:
        try:
            names = sorted(n for n in os.listdir(self.folder) if _LOG_NAME.fullmatch(n))
        except OSError:
            return
        for name in names[:max(0, len(names) - self.keep)]:
            full = os.path.join(self.folder, name)
            try:
                if full != self.path and stat_mod.S_ISREG(os.lstat(full).st_mode):
                    os.unlink(full)
            except OSError:
                pass

    def write(self, text) -> None:
        with self._lock:
            if self._bytes >= LOG_MAX_BYTES or not self._open():
                return
            now = time.time()
            stamp = time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(now)) + f".{int(now % 1 * 1000):03d} "
            lines = str(text).splitlines() or [""]
            data = "".join(stamp + log_clean(self.redact(line))[:LOG_LINE_MAX] + "\n" for line in lines[:60]).encode("utf-8", "replace")
            try:
                os.write(self._fd, data)
                self._bytes += len(data)
            except OSError:
                self._failed = True

    def close(self) -> None:
        with self._lock:
            fd, self._fd = self._fd, None
            self._failed = True   # po zatvorení sa už nič nezapisuje
        if fd is not None:
            try:
                os.close(fd)
            except OSError:
                pass


def _tail_reader(stream, box: list, limit: int = 4096) -> None:
    """Číta chybový výstup podprocesu do konca a drží len posledných `limit` bajtov (aby sa rúra nezaplnila)."""
    try:
        while True:
            chunk = stream.read(4096)
            if not chunk:
                break
            box[0] = (box[0] + chunk)[-limit:]
    except (OSError, ValueError):
        pass



# ---------------------------------------------------------------- miestny HTTP server

DLNA_FLAGS_STREAM = "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000"
DLNA_FLAGS_LIVE = "DLNA.ORG_OP=00;DLNA.ORG_CI=1;DLNA.ORG_FLAGS=01700000000000000000000000000000"
DLNA_FLAGS_IMAGE = "DLNA.ORG_OP=00;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=00f00000000000000000000000000000"


def content_features(item: dict) -> str:
    if item.get("transcode"):
        return DLNA_FLAGS_IMAGE if item["transcode"]["mode"] == "image" else DLNA_FLAGS_LIVE
    return DLNA_FLAGS_IMAGE if item["kind"] == "image" else DLNA_FLAGS_STREAM


def item_mime(item: dict) -> str:
    if item.get("transcode"):
        return transcoded_mime(item["transcode"])
    return MIME.get(ext_of(item["path"])) or mimetypes.guess_type(item["path"])[0] or "application/octet-stream"


def parse_range(header: str | None, size: int) -> tuple[int, int] | None | str:
    """Hlavička Range → (od, do) vrátane; None = poslať celé (chýba, viac rozsahov, nezrozumiteľné); "bad" = 416."""
    if not header:
        return None
    match = re.fullmatch(r"\s*bytes\s*=\s*([0-9]*)\s*-\s*([0-9]*)\s*", header)
    if not match or (match[1] == "" and match[2] == ""):
        return None
    if size <= 0 or len(match[1]) > 18 or len(match[2]) > 18:
        return "bad"
    if match[1] == "":
        length = int(match[2])
        if length <= 0:
            return "bad"
        return max(0, size - length), size - 1
    start = int(match[1])
    end = int(match[2]) if match[2] else size - 1
    if start >= size or end < start:
        return "bad"
    return start, min(end, size - 1)


class MediaServer:
    """Sprístupní len položky tejto relácie: /<token>/<index>/<názov>. Všetko iné je 404."""

    def __init__(self, bind_ip: str, items: list[dict], ffmpeg: str | None = None,
                 peer_ok: Callable[[str], bool] | None = None, device_host: str | None = None,
                 on_foreign: Callable[[str], None] | None = None, log: CastLog | None = None):
        if not bind_ip or bind_ip in ("0.0.0.0", "::"):
            raise CastError(T("Nenašiel som sieťové rozhranie, cez ktoré sa dostane zariadenie k tomuto počítači."))
        self.bind_ip = bind_ip
        self.items = items
        self.ffmpeg = ffmpeg
        self.token = secrets.token_urlsafe(32)
        self.log = log
        self._logged_requests = 0
        if log is not None:
            log.add_secret(self.token)
        self.device_host = device_host
        self.on_foreign = on_foreign      # volá sa raz: správny token, ale z inej súkromnej adresy než má zariadenie
        self._foreign_told = False
        # Predvolene obsluhuje len adresu samotného zariadenia (a loopback pre testy): token je v adrese a po LAN
        # cestuje nešifrovane, takže ho nemá dostať iný počítač v sieti. `peer_ok` je háčik pre testy.
        self.peer_ok = peer_ok or self._default_peer_ok
        self._stopping = threading.Event()
        self._clients: set = set()
        self.hits: dict[int, int] = {}
        self._procs: set = set()
        self._lock = threading.Lock()
        self._active = 0
        self._deny_slots = threading.BoundedSemaphore(8)
        self._httpd: ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None
        self.port = 0

    def _default_peer_ok(self, address: str) -> bool:
        try:
            ip = ipaddress.ip_address(str(address).split("%", 1)[0])
        except ValueError:
            return False
        if isinstance(ip, ipaddress.IPv6Address) and ip.ipv4_mapped:
            ip = ip.ipv4_mapped
        if ip.is_loopback:
            return True
        if not self.device_host:
            return False
        try:
            want = ipaddress.ip_address(str(self.device_host).split("%", 1)[0])
        except ValueError:
            return False
        return ip == want

    def start(self) -> None:
        if self._stopping.is_set():
            return
        owner = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            timeout = 30
            server_version = "rsync-commander"
            sys_version = ""

            def log_message(self, *args):   # nič sa nelogujú (v adrese je token)
                pass

            def log_error(self, *args):
                pass

            def do_GET(self):
                owner._handle(self, False)

            def do_HEAD(self):
                owner._handle(self, True)

            def _deny(self):
                # Cudzí klient sa nezaujíma: spojenie sa hneď zavrie (bez čítania a bez odpovede).
                self.close_connection = True
                if not owner.peer_ok(self.client_address[0]):
                    return
                # Odmietnuté spojenia sú lacné a ohraničené: najviac 8 naraz, ďalšie sa hneď zavrú.
                if not owner._deny_slots.acquire(blocking=False):
                    return
                try:
                    self._deny_body()
                finally:
                    owner._deny_slots.release()

            def _deny_body(self):
                # Telo požiadavky sa prečíta (raz, najviac 64 KiB a 1 s): zavretie s neprečítanými dátami by na Windowse
                # zrušilo spojenie skôr, než si druhá strana prečíta odpoveď.
                try:
                    size = min(max(int(self.headers.get("Content-Length") or 0), 0), 65536)
                    if size:
                        self.connection.settimeout(1.0)
                        self.rfile.read1(size)
                except (OSError, ValueError):
                    pass
                owner._reply(self, 405, b"", extra={"Allow": "GET, HEAD"})

            do_POST = do_PUT = do_DELETE = do_PATCH = do_OPTIONS = do_CONNECT = do_TRACE = _deny

        class Server(ThreadingHTTPServer):
            def verify_request(self, request, client_address) -> bool:
                # Cudzí partner sa zavrie už pri prijatí spojenia, bez vlákna a bez čakania na jeho požiadavku
                # (inak by počítač z LAN držal vlákno 30 s).
                return owner._accept(client_address[0])

        httpd = Server((self.bind_ip, 0), Handler)
        httpd.daemon_threads = True
        httpd.request_queue_size = 16
        self._httpd = httpd
        self.port = httpd.server_address[1]
        self._thread = threading.Thread(target=httpd.serve_forever, kwargs={"poll_interval": 0.2}, daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stopping.set()
        httpd, self._httpd = self._httpd, None
        with self._lock:
            procs = list(self._procs)
            clients = list(self._clients)
        for proc in procs:
            _kill(proc)
        for conn in clients:   # zavrie aj rozbehnuté sťahovania (pomalý klient by inak zdržal vlákno)
            try:
                conn.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
        if httpd is not None:
            try:
                httpd.shutdown()
            except OSError:
                pass
            httpd.server_close()
        if self._thread:
            self._thread.join(2)

    def url(self, index: int, start: float = 0.0) -> str:
        name = quote(os.path.basename(self.items[index]["path"]) or "x", safe="")
        text = f"http://{self.bind_ip}:{self.port}/{self.token}/{index}/{name}"
        return text + (f"?ss={start:.3f}" if start and start > 0 else "")

    # --- obsluha
    def _reply(self, handler, code: int, body: bytes, ctype: str = "text/plain", extra: dict | None = None) -> None:
        try:
            handler.send_response(code)
            handler.send_header("Content-Type", ctype)
            handler.send_header("Content-Length", str(len(body)))
            handler.send_header("Connection", "close")
            for key, value in (extra or {}).items():
                handler.send_header(key, value)
            handler.end_headers()
            if body and handler.command != "HEAD":
                handler.wfile.write(body)
        except (OSError, ValueError):
            pass
        handler.close_connection = True

    def _accept(self, address: str) -> bool:
        """Pri prijatí spojenia: obslúži sa len adresa zariadenia (a loopback). Ostatné sa zavrie hneď; ak ide o súkromnú
        adresu, raz sa to oznámi (zariadenie s dvoma sieťovými kartami sa môže pripojiť z inej adresy, než akú sme našli).
        Oznámenie nezávisí od tokenu (požiadavka sa nečíta); verejná adresa nič nehlási."""
        if self.peer_ok(address):
            return True
        callback = self.on_foreign
        if callback is None or self._foreign_told or not is_private_ip(address):
            return False
        with self._lock:
            if self._foreign_told:
                return False
            self._foreign_told = True
        try:
            callback(str(address).split("%", 1)[0])
        except Exception:   # noqa: BLE001 – chyba rozhrania nesmie zhodiť server
            pass
        return False

    def _handle(self, handler, head: bool) -> None:
        handler.close_connection = True
        if not self.peer_ok(handler.client_address[0]):   # poistka: cudzí partner sa zavrel už pri prijatí (verify_request)
            return self._reply(handler, 403, b"")
        with self._lock:
            if self._active >= 16:
                return self._reply(handler, 503, b"")
            self._active += 1
            self._clients.add(handler.connection)
        try:
            if self._stopping.is_set():
                return self._reply(handler, 503, b"")
            parts = urlsplit(handler.path)
            segments = parts.path.split("/")
            index = ascii_int(segments[2], 6) if len(segments) == 4 else None
            if len(segments) != 4 or segments[0] != "" or index is None \
                    or not hmac.compare_digest(segments[1].encode("ascii", "replace"), self.token.encode()):
                return self._reply(handler, 404, b"")
            if index >= len(self.items):
                return self._reply(handler, 404, b"")
            item = self.items[index]
            self.hits[index] = self.hits.get(index, 0) + 1
            if self.log is not None and self._logged_requests < 12:
                self._logged_requests += 1
                self.log.write(f"http: {'HEAD' if head else 'GET'} item {index} range={handler.headers.get('Range') or '-'} "
                               f"query={parts.query or '-'} from {handler.client_address[0]}")
            if item.get("transcode"):
                self._stream(handler, item, parts.query, head)
            else:
                self._file(handler, item, head)
        except (OSError, ValueError):
            pass
        finally:
            with self._lock:
                self._active -= 1
                self._clients.discard(handler.connection)

    def _headers(self, handler, code: int, item: dict, mime: str, length: int | None, rng: tuple | None = None, size: int = 0) -> None:
        handler.send_response(code)
        handler.send_header("Content-Type", mime)
        if length is not None:
            handler.send_header("Content-Length", str(length))
        direct = not item.get("transcode")
        handler.send_header("Accept-Ranges", "bytes" if direct else "none")
        if rng is not None:
            handler.send_header("Content-Range", f"bytes {rng[0]}-{rng[1]}/{size}")
        handler.send_header("transferMode.dlna.org", "Interactive" if item["kind"] == "image" else "Streaming")
        handler.send_header("contentFeatures.dlna.org", content_features(item))
        handler.send_header("Connection", "close")
        handler.end_headers()

    def _file(self, handler, item: dict, head: bool) -> None:
        flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_BINARY", 0) | getattr(os, "O_NONBLOCK", 0)
        try:
            fd = os.open(item["path"], flags)
        except OSError:
            return self._reply(handler, 404, b"")
        try:
            info = os.fstat(fd)
            if not stat_mod.S_ISREG(info.st_mode):
                os.close(fd)
                return self._reply(handler, 404, b"")
            size = info.st_size
            handle = os.fdopen(fd, "rb")
        except OSError:
            try:
                os.close(fd)
            except OSError:
                pass
            return self._reply(handler, 404, b"")
        with handle:
            rng = parse_range(handler.headers.get("Range"), size)
            if rng == "bad":
                return self._reply(handler, 416, b"", extra={"Content-Range": f"bytes */{size}"})
            mime = item_mime(item)
            try:
                if rng is None:
                    self._headers(handler, 200, item, mime, size)
                    start, length = 0, size
                else:
                    start, length = rng[0], rng[1] - rng[0] + 1
                    self._headers(handler, 206, item, mime, length, rng, size)
                if head:
                    return
                handle.seek(start)
                while length > 0 and not self._stopping.is_set():
                    chunk = handle.read(min(262144, length))
                    if not chunk:
                        break
                    handler.wfile.write(chunk)
                    length -= len(chunk)
            except (OSError, ValueError):
                pass   # zariadenie zavrelo spojenie (pretáčanie) – bežná vec

    def _stream(self, handler, item: dict, query: str, head: bool) -> None:
        mime = item_mime(item)
        start = 0.0
        match = re.fullmatch(r"ss=([0-9]{1,7}(?:\.[0-9]{1,3})?)", query or "")
        if match:
            start = float(match[1])
        try:
            self._headers(handler, 200, item, mime, None)
            if head:
                return
            if not self.ffmpeg:
                return
            command = build_ffmpeg_command(self.ffmpeg, item["path"], item["transcode"], start)
            proc = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                    **_no_window())
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            if self.log is not None:
                self.log.write(f"ffmpeg did not start: {error}")
            return
        tail = [b""]
        reader = threading.Thread(target=_tail_reader, args=(proc.stderr, tail), daemon=True)
        reader.start()
        began, sent = time.monotonic(), 0
        if self.log is not None:
            self.log.write(f"ffmpeg stream start ss={start}: {command_for_log(command, item['path'])}")
        with self._lock:
            self._procs.add(proc)
        if self._stopping.is_set():
            _kill(proc)
        try:
            while not self._stopping.is_set():
                chunk = proc.stdout.read(65536)
                if not chunk:
                    break
                handler.wfile.write(chunk)
                sent += len(chunk)
        except (OSError, ValueError):
            pass   # zariadenie sa odpojilo
        finally:
            running = proc.poll() is None
            _kill(proc)
            try:
                proc.wait(timeout=5)
            except subprocess.SubprocessError:
                pass
            reader.join(1)
            if self.log is not None:
                self.log.write(f"ffmpeg stream end after {time.monotonic() - began:.1f}s, {sent} bytes sent, "
                               + ("device disconnected or stopped" if running else f"ffmpeg exit code {proc.returncode}"))
                for line in tail[0].decode("utf-8", "replace").splitlines()[-12:]:
                    self.log.write("ffmpeg: " + line)
            for pipe in (proc.stdout, proc.stderr):
                if pipe:
                    pipe.close()
            with self._lock:
                self._procs.discard(proc)


# ---------------------------------------------------------------- DLNA: ovládanie

def didl(title: str, url: str, mime: str, features: str, kind: str) -> str:
    esc = lambda text: _xml_escape(text, quote=True)  # noqa: E731
    return ('<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" '
            'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"><item id="0" parentID="-1" restricted="1">'
            f'<dc:title>{esc(clean_text(title, 120))}</dc:title><upnp:class>{UPNP_CLASS.get(kind, UPNP_CLASS["video"])}</upnp:class>'
            f'<res protocolInfo="{esc("http-get:*:" + mime + ":" + features)}">{esc(url)}</res></item></DIDL-Lite>')


def soap_envelope(service: str, action: str, args: dict) -> bytes:
    body = "".join(f"<{key}>{_xml_escape(str(value), quote=False)}</{key}>" for key, value in args.items())
    return ('<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
            's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
            f'<u:{action} xmlns:u="{service}"><InstanceID>0</InstanceID>{body}</u:{action}></s:Body></s:Envelope>').encode()


def soap_values(data: bytes) -> dict:
    """Prvé hodnoty z odpovede SOAP podľa lokálneho mena prvku (nepriateľské XML → ValueError)."""
    root = _parse_xml(data)
    values: dict[str, str] = {}
    for element in root.iter():
        name = _local(element.tag)
        if name not in values and element.text and len(element) == 0:
            values[name] = element.text.strip()
    return values


class DlnaControl:
    """AVTransport + RenderingControl cez SOAP (časový limit 8 s, odpoveď najviac 256 KiB)."""

    def __init__(self, device: dict):
        self.control = device["control"]
        self.rc = device.get("rc")
        self.host = device["host"]

    def call(self, url: str, service: str, action: str, args: dict | None = None, timeout: float = SOAP_TIMEOUT) -> dict:
        target = _url_on_host(url, self.host)
        if target is None:
            raise CastError(T("Zariadenie dalo neplatnú adresu ovládania."))
        host, port, path = target
        connection = http.client.HTTPConnection(host, port, timeout=timeout)
        try:
            connection.request("POST", path, body=soap_envelope(service, action, args or {}),
                               headers={"Content-Type": 'text/xml; charset="utf-8"', "SOAPACTION": f'"{service}#{action}"',
                                        "Connection": "close"})
            response = connection.getresponse()
            data = read_limited(response, XML_CAP + 1, time.monotonic() + max(DEADLINE, timeout))
            status = response.status
        except (OSError, http.client.HTTPException) as error:
            raise CastError(T("Zariadenie neodpovedá.")) from error
        finally:
            connection.close()
        if len(data) > XML_CAP:
            raise CastError(T("Zariadenie poslalo príliš veľkú odpoveď."))
        try:
            values = soap_values(data)
        except (ValueError, ET.ParseError, RecursionError):
            values = {}
            if status == 200:
                raise CastError(T("Zariadenie poslalo nezrozumiteľnú odpoveď.")) from None
        if status != 200:
            raise DlnaFault(ascii_int(values.get("errorCode", ""), 6),
                            clean_text(values.get("errorDescription"), 80) or f"HTTP {status}")
        return values

    def avt(self, action: str, args: dict | None = None, timeout: float = SOAP_TIMEOUT) -> dict:
        return self.call(self.control, AVT, action, args, timeout)

    def rcs(self, action: str, args: dict | None = None) -> dict:
        if not self.rc:
            raise CastError(T("Zariadenie nemá ovládanie hlasitosti."))
        return self.call(self.rc, RC, action, args, 4.0)


class DlnaBackend:
    kind = "dlna"

    def __init__(self, device: dict):
        self.ctl = DlnaControl(device)
        self.volume: int | None = None
        self.muted: bool | None = None
        self._vol_tick = 0

    def open(self) -> None:
        pass

    def close(self) -> None:
        pass

    def load(self, url: str, item: dict, title: str, start: float = 0.0) -> None:
        mime = item_mime(item)
        try:
            self.ctl.avt("Stop", timeout=4.0)
        except CastError:
            pass
        meta = didl(title, url, mime, content_features(item), item["kind"])
        self.ctl.avt("SetAVTransportURI", {"CurrentURI": url, "CurrentURIMetaData": meta})
        self.play()

    def play(self) -> None:
        try:
            self.ctl.avt("Play", {"Speed": "1"}, timeout=20.0)
        except CastError as error:
            if isinstance(error, DlnaFault):
                raise
            # niektoré televízory odpovedia na Play až po načítaní súboru – stav sa sleduje ďalej

    def pause(self) -> None:
        self.ctl.avt("Pause")

    def seek(self, seconds: float) -> None:
        self.ctl.avt("Seek", {"Unit": "REL_TIME", "Target": hms(seconds)})

    def stop_media(self) -> None:
        self.ctl.avt("Stop", timeout=4.0)

    def poll(self) -> dict:
        info = self.ctl.avt("GetTransportInfo")
        state = (info.get("CurrentTransportState") or "").upper()
        mapped = {"PLAYING": "playing", "PAUSED_PLAYBACK": "paused", "PAUSED_RECORDING": "paused",
                  "TRANSITIONING": "buffering", "STOPPED": "stopped", "NO_MEDIA_PRESENT": "stopped",
                  "ERROR_OCCURRED": "error"}.get(state, "buffering")
        position = duration = None
        try:
            pos = self.ctl.avt("GetPositionInfo")
            position, duration = parse_hms(pos.get("RelTime")), parse_hms(pos.get("TrackDuration"))
        except CastError:
            pass
        self._vol_tick += 1
        if self.ctl.rc and self._vol_tick % 3 == 1:
            try:
                self.get_volume()
            except CastError:
                pass
        return {"state": mapped, "position": position, "duration": duration, "ended": False}

    def get_volume(self) -> None:
        values = self.ctl.rcs("GetVolume", {"Channel": "Master"})
        number = ascii_int(values.get("CurrentVolume", ""), 6)
        if number is not None:
            self.volume = max(0, min(100, number))
        values = self.ctl.rcs("GetMute", {"Channel": "Master"})
        self.muted = values.get("CurrentMute", "").lower() in ("1", "true")

    def set_volume(self, value: int) -> None:
        self.ctl.rcs("SetVolume", {"Channel": "Master", "DesiredVolume": max(0, min(100, int(value)))})
        self.volume = max(0, min(100, int(value)))

    def set_mute(self, on: bool) -> None:
        self.ctl.rcs("SetMute", {"Channel": "Master", "DesiredMute": "1" if on else "0"})
        self.muted = bool(on)


# ---------------------------------------------------------------- Chromecast: protokol

def _varint(value: int) -> bytes:
    out = bytearray()
    while True:
        byte = value & 0x7F
        value >>= 7
        if value:
            out.append(byte | 0x80)
        else:
            out.append(byte)
            return bytes(out)


def _field_bytes(number: int, data: bytes) -> bytes:
    return _varint(number << 3 | 2) + _varint(len(data)) + data


def encode_cast_message(source: str, dest: str, namespace: str, payload: str) -> bytes:
    """CastMessage: 1 protocol_version=0, 2 source_id, 3 destination_id, 4 namespace, 5 payload_type=0 (STRING), 6 payload_utf8."""
    return (_varint(1 << 3) + _varint(0) + _field_bytes(2, source.encode()) + _field_bytes(3, dest.encode())
            + _field_bytes(4, namespace.encode()) + _varint(5 << 3) + _varint(0) + _field_bytes(6, payload.encode()))


def frame_cast_message(message: bytes) -> bytes:
    return struct.pack(">I", len(message)) + message


def _read_varint(data: bytes, pos: int) -> tuple[int, int]:
    result = 0
    for shift in range(0, 70, 7):
        if pos >= len(data):
            raise ValueError("truncated")
        byte = data[pos]
        pos += 1
        result |= (byte & 0x7F) << shift
        if not byte & 0x80:
            return result, pos
    raise ValueError("varint")


def decode_cast_message(data: bytes) -> dict | None:
    """Rozbor CastMessage; None pri akejkoľvek chybe (zlý typ poľa, orezané dáta, zlý UTF-8, príliš dlhé reťazce).
    Nepoznané polia sa preskočia. Vráti {"source","dest","namespace","payload"} (payload len textový)."""
    if not isinstance(data, (bytes, bytearray)) or len(data) > CAST_MAX_MESSAGE:
        return None
    data = bytes(data)
    out: dict = {}
    pos = 0
    try:
        while pos < len(data):
            tag, pos = _read_varint(data, pos)
            number, wire = tag >> 3, tag & 7
            if wire == 0:
                value, pos = _read_varint(data, pos)
                if number in (1, 5):
                    out[number] = value
                elif number in (2, 3, 4, 6):
                    return None
            elif wire == 2:
                length, pos = _read_varint(data, pos)
                if pos + length > len(data):
                    return None
                raw = data[pos:pos + length]
                pos += length
                if number in (2, 3, 4, 6):
                    if number != 6 and length > 256:
                        return None
                    out[number] = raw.decode("utf-8")
                elif number in (1, 5):
                    return None
            elif wire == 1:
                pos += 8
            elif wire == 5:
                pos += 4
            else:
                return None
            if pos > len(data):
                return None
    except (ValueError, UnicodeDecodeError):
        return None
    if out.get(5, 0) != 0 or not all(isinstance(out.get(k), str) for k in (2, 3, 4)):
        return None
    payload = out.get(6)
    if payload is None:
        return None
    return {"source": out[2], "dest": out[3], "namespace": out[4], "payload": payload}


def read_cast_frame(read_exact: Callable[[int], bytes]) -> bytes:
    """Jedna správa s 4-bajtovou dĺžkou (big-endian); nad 64 KiB je to chyba protokolu (spojenie sa zahodí)."""
    length = struct.unpack(">I", read_exact(4))[0]
    if length > CAST_MAX_MESSAGE:
        raise CastError(T("Zariadenie poslalo príliš veľkú správu."))
    return read_exact(length) if length else b""


NS_CONNECTION = "urn:x-cast:com.google.cast.tp.connection"
NS_HEARTBEAT = "urn:x-cast:com.google.cast.tp.heartbeat"
NS_RECEIVER = "urn:x-cast:com.google.cast.receiver"
NS_MEDIA = "urn:x-cast:com.google.cast.media"


def parse_payload(text: str) -> dict | None:
    if not isinstance(text, str) or len(text) > CAST_MAX_MESSAGE:
        return None
    try:
        value = json.loads(text)
    except (ValueError, RecursionError, MemoryError):
        return None
    return value if isinstance(value, dict) else None


class CastChannel:
    """TLS spojenie s Chromecastom, čítacie vlákno a PING raz za 5 s. Certifikát zariadenia je vlastnoručne podpísaný
    (štandard Cast), preto sa neoveruje."""

    def __init__(self, host: str, port: int = CAST_PORT, sock=None):
        self.host, self.port = host, port
        self._sock = sock
        self._send_lock = threading.Lock()
        self._cond = threading.Condition()
        self._responses: dict[int, dict] = {}
        self._pending: set[int] = set()   # odpovede sa ukladajú len na žiadosti, ktoré čakajú
        self._request_id = 0
        self.last_rx = time.monotonic()
        self.live_timeout = LIVE_TIMEOUT
        self.ping_every = 5.0
        self.closed = False
        self.error: str | None = None
        self.receiver: dict = {}
        self.media: dict | None = None
        self.media_time = 0.0
        self.media_stamp = time.monotonic()
        self.transport_id: str | None = None
        self.session_id: str | None = None
        self.media_session_id: int | None = None
        self.last_failure = ""   # posledné odmietnutie od zariadenia (typ a kód), len pre hlásenie a log
        self._threads: list[threading.Thread] = []

    def connect(self) -> None:
        if self._sock is None:
            try:
                raw = socket.create_connection((self.host, self.port), timeout=SOAP_TIMEOUT)
                context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
                context.check_hostname = False   # certifikát je vlastnoručne podpísaný – takto to Cast robí
                context.verify_mode = ssl.CERT_NONE
                self._sock = context.wrap_socket(raw)
            except (OSError, ssl.SSLError) as error:
                raise CastError(T("Nepodarilo sa pripojiť k Chromecastu.")) from error
        self._sock.settimeout(1.0)
        for target in (self._reader, self._heartbeat):
            thread = threading.Thread(target=target, daemon=True)
            thread.start()
            self._threads.append(thread)
        self.send(NS_CONNECTION, {"type": "CONNECT"}, "receiver-0")

    def close(self) -> None:
        if self._sock is not None and not self.closed:
            try:
                self.send(NS_CONNECTION, {"type": "CLOSE"}, "receiver-0")
                self.closed = True
                self._finish_writing()
            except CastError:
                pass
        self.closed = True
        try:
            if self._sock is not None:
                self._sock.close()
        except OSError:
            pass
        with self._cond:
            self._cond.notify_all()

    def _finish_writing(self, limit: float = 1.0) -> None:
        """Koniec zápisu a čakanie (najviac `limit` s), kým spojenie zavrie zariadenie. Zavretie s neprečítanou odpoveďou by
        poslalo RST a zariadenie by mohlo zahodiť ešte neprečítané STOP – prehrávanie by bežalo ďalej (stáva sa na Windowse)."""
        end = time.monotonic() + limit
        try:
            self._sock.shutdown(socket.SHUT_WR)
            while (left := end - time.monotonic()) > 0:
                self._sock.settimeout(left)
                if not self._sock.recv(65536):
                    return
        except (OSError, ValueError):   # aj časový limit a ssl.SSLError
            pass

    def next_id(self) -> int:
        with self._cond:
            self._request_id += 1
            return self._request_id

    def send(self, namespace: str, payload: dict, dest: str = "receiver-0") -> None:
        if self.closed or self._sock is None:
            raise CastError(T("Spojenie so zariadením sa prerušilo."))
        data = frame_cast_message(encode_cast_message("sender-0", dest, namespace, json.dumps(payload)))
        try:
            with self._send_lock:
                self._sock.sendall(data)
        except (OSError, ssl.SSLError) as error:
            self.closed = True
            raise CastError(T("Spojenie so zariadením sa prerušilo.")) from error

    def request(self, namespace: str, payload: dict, dest: str = "receiver-0", timeout: float = 10.0) -> dict:
        rid = self.next_id()
        with self._cond:
            self._pending.add(rid)
        try:
            self.send(namespace, dict(payload, requestId=rid), dest)
            end = time.monotonic() + timeout
            with self._cond:
                while rid not in self._responses:
                    left = end - time.monotonic()
                    if left <= 0 or self.closed:
                        raise CastError(T("Zariadenie neodpovedá."))
                    self._cond.wait(min(left, 0.5))
                return self._responses.pop(rid)
        finally:
            with self._cond:
                self._pending.discard(rid)
                self._responses.pop(rid, None)

    def _read_exact(self, count: int) -> bytes:
        chunks, got = [], 0
        while got < count:
            if self.closed:
                raise CastError(T("Spojenie so zariadením sa prerušilo."))
            try:
                part = self._sock.recv(count - got)
            except socket.timeout:
                continue
            except ssl.SSLWantReadError:
                continue
            except (OSError, ssl.SSLError) as error:
                raise CastError(T("Spojenie so zariadením sa prerušilo.")) from error
            if not part:
                raise CastError(T("Spojenie so zariadením sa prerušilo."))
            chunks.append(part)
            got += len(part)
        return b"".join(chunks)

    def _reader(self) -> None:
        try:
            while not self.closed:
                message = decode_cast_message(read_cast_frame(self._read_exact))
                self.last_rx = time.monotonic()
                if message is not None:
                    self.dispatch(message)
        except CastError:
            pass
        finally:
            self.closed = True
            with self._cond:
                self._cond.notify_all()

    def _heartbeat(self) -> None:
        while not self.closed:
            for _ in range(max(1, int(self.ping_every * 10))):
                if self.closed:
                    return
                time.sleep(0.1)
            if time.monotonic() - self.last_rx > self.live_timeout:
                self.error = T("Zariadenie neodpovedá.")
                self.closed = True
                with self._cond:
                    self._cond.notify_all()
                return
            try:
                self.send(NS_HEARTBEAT, {"type": "PING"}, "receiver-0")
            except CastError:
                return

    def dispatch(self, message: dict) -> None:
        """Spracuje správu zo zariadenia; neznáme správy a zlé typy sa ignorujú."""
        payload = parse_payload(message["payload"])
        if payload is None:
            return
        kind = payload.get("type")
        namespace = message["namespace"]
        if namespace == NS_HEARTBEAT:
            if kind == "PING":
                try:
                    self.send(NS_HEARTBEAT, {"type": "PONG"}, "receiver-0")
                except CastError:
                    pass
            return
        if namespace == NS_CONNECTION:
            if kind == "CLOSE":
                self.closed = True
            return
        with self._cond:
            if namespace == NS_RECEIVER and kind == "RECEIVER_STATUS":
                status = payload.get("status")
                if isinstance(status, dict):
                    self.receiver = status
                    self._remember_app(status)
            elif namespace == NS_MEDIA and kind in ("LOAD_FAILED", "LOAD_CANCELLED", "INVALID_REQUEST", "INVALID_PLAYER_STATE"):
                self.last_failure = self._failure_text(kind, payload)
            elif namespace == NS_MEDIA and kind == "MEDIA_STATUS":
                statuses = payload.get("status")
                if isinstance(statuses, list) and statuses and isinstance(statuses[0], dict):
                    current = statuses[0]
                    self.media = current
                    if current.get("idleReason") == "ERROR":
                        self.last_failure = self._failure_text("IDLE/ERROR", current)
                    msid = current.get("mediaSessionId")
                    if isinstance(msid, int) and not isinstance(msid, bool) and 0 <= msid < 2 ** 31:
                        self.media_session_id = msid
                    value = _number(current.get("currentTime"), 0, 1e7)
                    if value is not None:
                        self.media_time, self.media_stamp = value, time.monotonic()
            rid = payload.get("requestId")
            if isinstance(rid, int) and not isinstance(rid, bool) and rid in self._pending and len(self._responses) < 64:
                self._responses[rid] = payload
            self._cond.notify_all()

    @staticmethod
    def _failure_text(kind: str, payload: dict) -> str:
        text = kind
        code = payload.get("detailedErrorCode")
        if isinstance(code, int) and not isinstance(code, bool) and 0 <= code < 10 ** 6:
            text += f" {code}"
        reason = payload.get("reason")
        if isinstance(reason, str) and re.fullmatch(r"[A-Z_]{1,40}", reason):
            text += f" {reason}"
        return text

    def _remember_app(self, status: dict) -> None:
        for app in (status.get("applications") if isinstance(status.get("applications"), list) else [])[:8]:
            if isinstance(app, dict) and app.get("appId") == CAST_APP_ID \
                    and isinstance(app.get("transportId"), str) and isinstance(app.get("sessionId"), str):
                self.transport_id = app["transportId"][:128]
                self.session_id = app["sessionId"][:128]
                return


class ChromecastBackend:
    kind = "chromecast"

    def __init__(self, device: dict, channel: CastChannel | None = None):
        self.device = device
        self.channel = channel or CastChannel(device["host"], int(device.get("port") or CAST_PORT))
        self._last_status_request = 0.0
        self._sent_connect = False

    def open(self) -> None:
        channel = self.channel
        channel.connect()
        reply = channel.request(NS_RECEIVER, {"type": "GET_STATUS"})
        if channel.transport_id is None or reply.get("type") != "RECEIVER_STATUS":
            channel.request(NS_RECEIVER, {"type": "LAUNCH", "appId": CAST_APP_ID}, timeout=15.0)
        end = time.monotonic() + 15
        while channel.transport_id is None and time.monotonic() < end and not channel.closed:
            time.sleep(0.2)
        if channel.transport_id is None:
            raise CastError(T("Chromecast nespustil prehrávač."))
        channel.send(NS_CONNECTION, {"type": "CONNECT"}, channel.transport_id)

    def close(self) -> None:
        self.channel.close()

    def load(self, url: str, item: dict, title: str, start: float = 0.0) -> None:
        channel = self.channel
        live = bool(item.get("transcode")) and item["transcode"]["mode"] != "image"
        if live:
            start = 0.0   # prúd prevodu začína od nuly (posun je už v adrese ?ss=); zariadenie v ňom nič nepretáča
        channel.media = None
        channel.media_session_id = None
        media = {"contentId": url, "contentType": item_mime(item), "streamType": "LIVE" if live else "BUFFERED",
                 "metadata": {"metadataType": 0, "title": clean_text(title, 120)}}
        reply = channel.request(NS_MEDIA, {"type": "LOAD", "autoplay": True, "currentTime": float(start), "media": media},
                                channel.transport_id, timeout=20.0)
        if reply.get("type") in ("LOAD_FAILED", "LOAD_CANCELLED", "INVALID_REQUEST"):
            raise DlnaFault(None, T("Chromecast súbor neprijal."))
        channel.media_time, channel.media_stamp = float(start), time.monotonic()

    def _control(self, kind: str, **extra) -> None:
        channel = self.channel
        if channel.media_session_id is None:
            raise CastError(T("Na zariadení sa nič nehrá."))
        channel.send(NS_MEDIA, dict({"type": kind, "mediaSessionId": channel.media_session_id,
                                     "requestId": channel.next_id()}, **extra), channel.transport_id)

    def play(self) -> None:
        self._control("PLAY")

    def pause(self) -> None:
        self._control("PAUSE")

    def seek(self, seconds: float) -> None:
        self._control("SEEK", currentTime=float(seconds))
        self.channel.media_time, self.channel.media_stamp = float(seconds), time.monotonic()

    def stop_media(self) -> None:
        if self.channel.media_session_id is not None:
            self._control("STOP")

    def stop_app(self) -> None:
        if self.channel.session_id:
            self.channel.send(NS_RECEIVER, {"type": "STOP", "sessionId": self.channel.session_id,
                                            "requestId": self.channel.next_id()})

    @property
    def volume(self) -> int | None:
        value = _number((self.channel.receiver.get("volume") or {}).get("level") if isinstance(self.channel.receiver.get("volume"), dict) else None, 0, 1)
        return None if value is None else int(round(value * 100))

    @property
    def muted(self) -> bool | None:
        volume = self.channel.receiver.get("volume")
        value = volume.get("muted") if isinstance(volume, dict) else None
        return value if isinstance(value, bool) else None

    def set_volume(self, value: int) -> None:
        level = max(0, min(100, int(value))) / 100
        self.channel.send(NS_RECEIVER, {"type": "SET_VOLUME", "volume": {"level": level}, "requestId": self.channel.next_id()})
        self.channel.receiver = dict(self.channel.receiver, volume=dict(self.channel.receiver.get("volume") or {}, level=level))

    def set_mute(self, on: bool) -> None:
        self.channel.send(NS_RECEIVER, {"type": "SET_VOLUME", "volume": {"muted": bool(on)}, "requestId": self.channel.next_id()})
        self.channel.receiver = dict(self.channel.receiver, volume=dict(self.channel.receiver.get("volume") or {}, muted=bool(on)))

    def poll(self) -> dict:
        channel = self.channel
        if channel.closed:
            raise CastError(channel.error or T("Spojenie so zariadením sa prerušilo."))
        now = time.monotonic()
        if now - self._last_status_request >= 5.0 and channel.transport_id:
            self._last_status_request = now
            try:
                channel.send(NS_MEDIA, {"type": "GET_STATUS", "requestId": channel.next_id()}, channel.transport_id)
                channel.send(NS_RECEIVER, {"type": "GET_STATUS", "requestId": channel.next_id()})
            except CastError:
                pass
        media = channel.media
        if media is None:
            return {"state": "buffering", "position": None, "duration": None, "ended": False}
        player = media.get("playerState") if isinstance(media.get("playerState"), str) else None
        reason = media.get("idleReason") if isinstance(media.get("idleReason"), str) else None
        info = media.get("media") if isinstance(media.get("media"), dict) else {}
        duration = _number(info.get("duration"), 0, 1e7)
        position = channel.media_time
        if player == "PLAYING":
            position += now - channel.media_stamp
        state = {"PLAYING": "playing", "PAUSED": "paused", "BUFFERING": "buffering", "IDLE": "stopped"}.get(player, "buffering")
        if player == "IDLE" and reason == "ERROR":
            state = "error"
        return {"state": state, "position": position, "duration": duration, "ended": player == "IDLE" and reason == "FINISHED",
                "reason": (f"{player}/{reason}" if reason else player), "detail": channel.last_failure}


# ---------------------------------------------------------------- prezentácie

def _run_tool(command: list[str], timeout: float, cancel: threading.Event | None = None) -> bool:
    """Spustí pomocný nástroj; pri `cancel` alebo časovom limite zabije celú jeho skupinu procesov."""
    if cancel is not None and cancel.is_set():
        return False
    try:
        proc = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                **_no_window())
    except (OSError, ValueError):
        return False
    end = time.monotonic() + timeout
    while True:
        try:
            proc.wait(timeout=0.1)
            break
        except subprocess.TimeoutExpired:
            if (cancel is not None and cancel.is_set()) or time.monotonic() > end:
                _kill(proc)
                proc.wait()
                return False
    return proc.returncode == 0 and not (cancel is not None and cancel.is_set())


def slide_images_in(folder: str) -> list[str]:
    """Obrázky z priečinka s prezentáciou (zoradené podľa mena, len bežné súbory .jpg/.jpeg/.png, najviac SLIDE_LIMIT)."""
    out = []
    try:
        names = sorted(os.listdir(folder), key=lambda n: [int(p) if p.isdigit() else p.lower() for p in re.split(r"(\d+)", n)])
    except OSError:
        return []
    for name in names:
        if ext_of(name) not in ("jpg", "jpeg", "png"):
            continue
        full = os.path.join(folder, name)
        try:
            if stat_mod.S_ISREG(os.lstat(full).st_mode):
                out.append(full)
        except OSError:
            continue
        if len(out) >= SLIDE_LIMIT:
            break
    return out


def valid_slides_dir(path: str) -> bool:
    """Priečinok s obrázkami prezentácie od appky: absolútny, v dočasnom priečinku systému, skutočný priečinok (nie
    odkaz), vlastní ho tento používateľ a (mimo Windowsu) nikto iný doň nepíše."""
    try:
        if not os.path.isabs(path) or "\0" in path:
            return False
        info = os.lstat(path)
        if not stat_mod.S_ISDIR(info.st_mode):
            return False
        temp = os.path.realpath(tempfile.gettempdir()).rstrip(os.sep) + os.sep
        if not os.path.realpath(path).startswith(temp):
            return False
        if not ON_WINDOWS:
            if info.st_uid != os.getuid() or info.st_mode & 0o022:
                return False
        return bool(slide_images_in(path))
    except OSError:
        return False


# ---------------------------------------------------------------- relácia

class CastSession:
    """Jedno zariadenie, jeden zoznam. Všetky metódy vracajú hneď (príkazy vybavuje vlákno relácie); stav chodí cez on_status
    z vlákna jadra."""

    def __init__(self, device: dict, items: list[str], *, ffmpeg: str | None = None, ffprobe: str | None = None,
                 on_status: Callable[[dict], None] | None = None, transcode: bool = False, start_index: int = 0,
                 pdf_converter: Callable[[str, str], str | None] | None = None, peer_ok: Callable[[str], bool] | None = None,
                 bind_ip: str | None = None, log_dir: str | None = None):
        self.device = dict(device)
        self.paths = [str(p) for p in items]
        self.ffmpeg = ffmpeg
        self.ffprobe = ffprobe
        self.on_status = on_status
        self.force = bool(transcode)
        self.start_index = max(0, int(start_index))
        self.pdf_converter = pdf_converter
        self._peer_ok = peer_ok
        self._bind_ip = bind_ip
        self.items: list[dict] = []
        self.index = 0
        self._q: queue.Queue = queue.Queue()
        self._thread: threading.Thread | None = None
        self._stopping = threading.Event()
        self.done = threading.Event()
        self._cleanup_lock = threading.Lock()
        self._cleaned: set[int] = set()   # čo už je upratané (id objektov) – neskôr vzniknuté sa upratá pri ďalšom volaní
        self.backend = None
        self.server: MediaServer | None = None
        self._tmp: str | None = None
        self._state = "buffering"
        self._position: float | None = None
        self._duration: float | None = None
        self._error = ""
        self._hint = ""
        self._items_dirty = False
        self._loaded_at = 0.0
        self._played = False
        self._ended_polls = 0
        self._fails = 0
        self._hinted = False
        self._final = False
        self._notice = ""            # trvalá poznámka k položke (napr. „farby môžu byť menej presné“)
        self.log = CastLog(log_dir)
        self._logged_status: tuple | None = None
        self._logged_at = 0.0
        self._logged_reason = None

    # --- verejné API
    def start(self) -> None:
        if self._thread is not None or self._stopping.is_set():
            return
        self._thread = threading.Thread(target=self._run, daemon=True)
        self._thread.start()

    def _cmd(self, name: str, *args) -> None:
        if not self.done.is_set():
            self._q.put((name, args))

    def play(self): self._cmd("play")
    def pause(self): self._cmd("pause")
    def toggle(self): self._cmd("toggle")
    def seek_to(self, seconds): self._cmd("seek_to", seconds)
    def seek_by(self, delta): self._cmd("seek_by", delta)
    def next(self): self._cmd("next")
    def previous(self): self._cmd("previous")
    def jump(self, index): self._cmd("jump", index)
    def set_volume(self, value): self._cmd("set_volume", value)
    def volume_by(self, delta): self._cmd("volume_by", delta)
    def mute(self, on=True): self._cmd("mute", on)

    def stop(self, wait: bool = False, timeout: float = 10.0) -> None:
        """Zastaví prehrávanie, zavrie server, zmaže dočasné súbory. S wait=True počká (najviac `timeout`) a potom upratanie
        dokončí sama, aj keď vlákno relácie visí v sieťovom volaní."""
        self._stopping.set()
        self._q.put(("stop", ()))
        if self._thread is None:
            self._cleanup()
            self.log.close()
            self.done.set()
            return
        if wait:
            if not self.done.wait(timeout):
                self._cleanup()

    # --- stav
    def _snapshot(self) -> dict:
        item = self.items[self.index] if 0 <= self.index < len(self.items) else None
        volume = muted = None
        if self.backend is not None:
            volume, muted = getattr(self.backend, "volume", None), getattr(self.backend, "muted", None)
        status = {"state": self._state, "index": self.index, "count": len(self.items) or len(self.paths),
                  "title": item["title"] if item else "", "position": self._position, "duration": self._duration,
                  "volume": volume, "muted": muted, "device": self.device.get("name", ""),
                  "error": self._error, "hint": self._hint or self._notice, "final": self._final}
        if self._items_dirty:
            status["items"] = [{"title": i["title"], "kind": i["kind"], "slide": i.get("slide")} for i in self.items]
            self._items_dirty = False
        return status

    def _foreign_peer(self, address: str) -> None:
        self._hint = T("Zariadenie sa pripája z inej adresy (%s) ako tej, na ktorej sa našlo – ak neprehráva, pripojte ho len cez jedno "
                       "sieťové pripojenie (Wi-Fi alebo kábel).") % clean_text(address, 60)
        self._emit()

    def _log_status(self, status: dict) -> None:
        key = (status["state"], status["index"], status["hint"], status["error"])
        now = time.monotonic()
        if key != self._logged_status or (status["state"] == "playing" and now - self._logged_at >= 30):
            self._logged_status, self._logged_at = key, now
            self.log.write(f"status: {status['state']} item {status['index'] + 1}/{status['count']} "
                           f"position={status['position'] if status['position'] is None else round(status['position'], 1)} "
                           f"duration={status['duration']} volume={status['volume']}"
                           + (f" hint={status['hint']}" if status["hint"] else "")
                           + (f" ERROR={status['error']}" if status["error"] else ""))

    def _emit(self) -> None:
        status = self._snapshot()
        self._log_status(status)
        if self.on_status:
            try:
                self.on_status(status)
            except Exception:   # noqa: BLE001 – chyba rozhrania nesmie zhodiť reláciu
                pass

    def _fatal(self, message: str) -> None:
        self._state, self._error, self._final = "error", message, True

    # --- príprava
    def _check(self) -> None:
        if self._stopping.is_set():
            raise CastError(T("Zastavené."))

    def _tmpdir(self) -> str:
        self._check()
        if self._tmp is None:
            self._tmp = tempfile.mkdtemp(prefix="rsc-cast-")   # 0700
        return self._tmp

    def _expand(self) -> None:
        items: list[dict] = []
        for path in self.paths[:MAX_ITEMS]:
            if not os.path.isabs(path) or "\0" in path:
                raise CastError(T("Cesta musí byť absolútna."))
            if os.path.isdir(path) and not os.path.islink(path):
                if not valid_slides_dir(path):
                    raise CastError(T("Tento priečinok sa nedá poslať."))
                images = slide_images_in(path)
                items += self._slide_items(os.path.basename(path), images)
                continue
            kind = classify(path)
            if kind is None:
                raise CastError(T("Tento druh súboru sa nedá poslať: %s") % clean_text(os.path.basename(path), 60))
            try:
                if not stat_mod.S_ISREG(os.lstat(path).st_mode):
                    raise CastError(T("Nie je to bežný súbor: %s") % clean_text(os.path.basename(path), 60))
            except OSError as error:
                raise CastError(T("Súbor sa nedá otvoriť: %s") % clean_text(os.path.basename(path), 60)) from error
            if kind == "slides":
                items += self._slide_items(os.path.basename(path), self._render_slides(path))
            else:
                items.append({"path": path, "kind": kind, "title": clean_text(os.path.basename(path), 120) or "?",
                              "transcode": None, "prepared": False})
        if not items:
            raise CastError(T("Nie je čo poslať."))
        self.items = items
        self._items_dirty = True
        self.index = min(self.start_index, len(items) - 1)

    def _slide_items(self, name: str, images: list[str]) -> list[dict]:
        if not images:
            raise CastError(T("Z prezentácie sa nepodarilo urobiť obrázky."))
        base = clean_text(name, 80)
        return [{"path": image, "kind": "image", "title": f"{base} – {T('Snímka')} {n}/{len(images)}", "slide": [n, len(images)],
                 "transcode": None, "prepared": True} for n, image in enumerate(images, 1)]

    def _render_slides(self, path: str) -> list[str]:
        """PDF → JPEG (šírka 1920): pdftoppm; ostatné prezentácie najprv do PDF cez LibreOffice, ak je."""
        out_dir = self._tmpdir()
        pdf = path
        if ext_of(path) != "pdf":
            if self.pdf_converter:
                pdf = self.pdf_converter(path, out_dir)
            else:
                office = find_tool("soffice")
                if not office:
                    raise CastError(T("Prezentáciu uložte najprv ako PDF (LibreOffice nie je nainštalovaný)."))
                profile = os.path.join(out_dir, "lo-profile")
                os.makedirs(profile, exist_ok=True)
                from pathlib import Path
                _run_tool([office, f"-env:UserInstallation={Path(profile).as_uri()}", "--headless", "--norestore",
                           "--convert-to", "pdf", "--outdir", out_dir, path], 180, self._stopping)
                pdf = os.path.join(out_dir, os.path.splitext(os.path.basename(path))[0] + ".pdf")
            if not pdf or not os.path.isfile(pdf):
                raise CastError(T("Prezentáciu sa nepodarilo previesť na PDF. Uložte ju ako PDF."))
        tool = find_tool("pdftoppm")
        if not tool:
            raise CastError(T("Chýba pdftoppm (balík poppler) – prezentáciu uložte ako PDF a nainštalujte poppler."))
        sub = tempfile.mkdtemp(prefix="s", dir=out_dir)
        prefix = os.path.join(sub, "slide")
        if not _run_tool([tool, "-jpeg", "-jpegopt", "quality=88", "-scale-to-x", str(SLIDE_WIDTH), "-scale-to-y", "-1",
                          "-l", str(SLIDE_LIMIT), os.path.abspath(pdf), prefix], 300, self._stopping):
            raise CastError(T("Z prezentácie sa nepodarilo urobiť obrázky."))
        return slide_images_in(sub)

    def _prepare_item(self, item: dict) -> None:
        if item.get("prepared"):
            return
        item["prepared"] = True
        info = None
        self.log.add_path(item["path"])
        if self.ffprobe and item["kind"] in ("video", "audio"):
            info = media_info(item["path"], self.ffprobe, cancel=self._stopping)
        item["info"] = info
        item["duration"] = info["duration"] if info else None
        item["transcode"] = decide_transcode(self.device["kind"], item["kind"], ext_of(item["path"]), info, self.force,
                                             bool(self.ffmpeg), device_caps(self.device))
        self.log.write(f"item: {item['title']} (kind {item['kind']}, extension {ext_of(item['path'])})")
        self.log.write("probe: " + (self._probe_text(info) if info else "no information (ffprobe missing or failed)"))
        self._plan_transcode(item)
        item["notice"] = self._notice

    @staticmethod
    def _probe_text(info: dict) -> str:
        video = (info.get("video") or [{}])[0]
        fields = ("codec", "profile", "level", "width", "height", "fps", "pix_fmt", "color_transfer", "color_primaries", "color_space")
        audio = ", ".join(f"{a.get('codec')} {a.get('channels')}ch {a.get('language') or '?'}" for a in (info.get("audio") or [])[:4])
        return (f"container={info.get('container')} duration={info.get('duration')} video[" +
                " ".join(f"{k}={video.get(k)}" for k in fields if video.get(k) not in (None, "")) +
                f"] audio[{audio}] subtitles={len(info.get('subs') or [])}")

    def _plan_transcode(self, item: dict) -> None:
        """Dokončí rozhodnutie o prevode: filter na HDR → SDR, kodér, prípadne meranie rýchlosti. Všetko ide do logu."""
        config = item["transcode"]
        item.setdefault("attempts", [])
        if not config:
            item["attempts"].append(T("priamo"))
            self._notice = ""
            self.log.write(f"decision: direct (no conversion) to {self.device.get('model') or self.device['kind']}")
            return
        self._notice = ""
        if config["mode"] != "video" or not self.ffmpeg:
            item["attempts"].append(T("po prevode"))
            self.log.write(f"decision: convert, mode {config['mode']}")
            return
        if config.get("vcopy"):
            item["attempts"].append(T("po prevode kontajnera a zvuku"))
            self.log.write("decision: convert container and audio only, video stream copied unchanged")
        else:
            features = ffmpeg_features(self.ffmpeg)
            filters, encoders = features["filters"], features["encoders"]
            config["tonemap"] = choose_tonemap(config.get("hdr"), features)
            config["encoder"] = "libx264" if ("libx264" in encoders or not encoders or "h264_videotoolbox" not in encoders) \
                else "h264_videotoolbox"
            config["preset"] = "veryfast"
            self._set_notice(config)
            item["attempts"].append(T("po prevode na H.264 (%s)") % (f"{config['width']}×{config['height']}" if config.get("width")
                                                                      else T("najviac 1920 bodov na šírku")))
            self.log.write("decision: convert video to H.264 "
                           + " ".join(f"{k}={config[k]}" for k in ("width", "height", "fps_cap", "level", "hdr", "tonemap", "encoder")
                                      if config.get(k) is not None)
                           + f" (ffmpeg filters: zscale={'zscale' in filters} tonemap={'tonemap' in filters} "
                             f"libplacebo={'libplacebo' in filters})")
            info = item.get("info") or {}
            first = (info.get("video") or [{}])[0]
            rate = (first.get("width") or 0) * (first.get("height") or 0) * (first.get("fps") or 25)
            if rate >= HEAVY_PIXEL_RATE or config.get("hdr"):
                self._tune(item)
        command = build_ffmpeg_command(self.ffmpeg, item["path"], config, 0.0)
        self.log.write("ffmpeg command: " + command_for_log(command, item["path"]))

    def _set_notice(self, config: dict) -> None:
        method = config.get("tonemap")
        self._notice = {"basic": T("Farby môžu byť menej presné: ffmpeg nemá filter zscale."),
                        "plain": T("Farby HDR sa nedajú správne previesť, obraz môže byť bledý: ffmpeg nemá potrebné filtre.")}.get(method, "")

    def _tune(self, item: dict) -> None:
        """Zmeria, či prevod beží rýchlejšie ako prehrávanie; ak nie, skúsi rýchlejšiu predvoľbu alebo hardvérový kodér.
        Nikdy nemlčí: pomalý prevod sa oznámi a zapíše do logu."""
        config = item["transcode"]
        features = ffmpeg_features(self.ffmpeg)
        duration = item.get("duration") or 0
        sample = min(duration * 0.1, 600.0) if duration > 120 else 0.0
        ladder = [(config["encoder"], config["preset"])]
        if "h264_videotoolbox" in features["encoders"] and config["encoder"] != "h264_videotoolbox":
            ladder.append(("h264_videotoolbox", "veryfast"))   # hardvérový kodér (macOS)
        elif config["encoder"] == "libx264":
            ladder += [("libx264", "superfast"), ("libx264", "ultrafast")]
        self._hint = T("Skúšam rýchlosť prevodu…")
        self._emit()
        best = None
        budget_end = time.monotonic() + TRIAL_BUDGET

        def left() -> float:
            return min(TRIAL_TIMEOUT, budget_end - time.monotonic())
        for encoder, preset in ladder:
            self._check()
            if left() < 2.0:
                self.log.write("trial: time budget used up, keeping the best result so far")
                break
            config["encoder"], config["preset"] = encoder, preset
            ok, speed, tail = trial_encode(self.ffmpeg, item["path"], config, sample, TRIAL_SECONDS, self._stopping, timeout=left())
            self._check()
            if not ok and config.get("tonemap") == "placebo":   # libplacebo sa nespustilo (napr. bez Vulkanu): bežné filtre
                self.log.write("trial: libplacebo failed, using the basic filters; " + tail[-300:])
                config["tonemap"] = "basic"
                self._set_notice(config)
                ok, speed, tail = trial_encode(self.ffmpeg, item["path"], config, sample, TRIAL_SECONDS, self._stopping, timeout=max(2.0, left()))
                self._check()
            self.log.write(f"trial: {encoder}/{preset} -> " + (f"{speed:.2f}x real time" if ok else "FAILED " + tail[-300:]))
            if not ok:
                continue
            if best is None or speed > best[2]:
                best = (encoder, preset, speed)
            if speed >= REALTIME_MIN:
                break
        self._hint = ""
        if best is None:
            config["encoder"], config["preset"] = ladder[0]
            self.log.write("trial: no variant worked, keeping the first choice")
            return
        config["encoder"], config["preset"] = best[0], best[1]
        self.log.write(f"decision: encoder {best[0]} preset {best[1]} ({best[2]:.2f}x real time)")
        if best[2] < 1.0:   # pod 1× naozaj nestíha; medzi 1× a 1,3× ide o rezervu, nie o problém
            slow = T("Prevod je pomalší ako prehrávanie, obraz sa môže zasekávať.")
            self._notice = (self._notice + " " + slow).strip()

    # --- vlákno relácie
    def _run(self) -> None:
        try:
            self.log.write(f"session start: device '{self.device.get('name')}' model '{self.device.get('model') or '?'}' "
                           f"kind {self.device.get('kind')} host {self.device.get('host')}; items {len(self.paths)}; "
                           f"forced conversion {self.force}; ffmpeg {'yes' if self.ffmpeg else 'no'}; "
                           f"platform {sys.platform}")
            self._state, self._hint = "buffering", T("Pripravujem…")
            self._emit()
            self._hint = ""
            self._check()
            self._expand()
            self._check()
            self._emit()
            target = self.device["host"]
            bind = self._bind_ip or local_ip(target)
            if bind.startswith("127.") and not target.startswith("127."):
                raise CastError(T("Nenašiel som sieťové rozhranie, cez ktoré sa dostane zariadenie k tomuto počítači."))
            self._check()
            self.server = MediaServer(bind, self.items, self.ffmpeg, self._peer_ok, device_host=target,
                                      on_foreign=self._foreign_peer, log=self.log)
            self.server.start()
            self._check()
            self.backend = ChromecastBackend(self.device) if self.device["kind"] == "chromecast" else DlnaBackend(self.device)
            self.backend.open()
            self._check()
            self._load(self.index)
        except CastError as error:
            if not self._stopping.is_set():
                self._fatal(str(error))
                self.log.write(f"ERROR: {error}")
        except Exception as error:   # noqa: BLE001 – nečakaná chyba nesmie nechať server bežať
            if not self._stopping.is_set():
                self._fatal(T("Neočakávaná chyba: %s") % clean_text(str(error), 100))
                self.log.write(f"ERROR (unexpected): {type(error).__name__}: {error}")
        try:
            next_poll = time.monotonic() + POLL_EVERY
            while not self._stopping.is_set() and not self._final:
                try:
                    name, args = self._q.get(timeout=max(0.05, next_poll - time.monotonic()))
                except queue.Empty:
                    name = None
                if name == "stop":
                    break
                try:
                    if name:
                        self._command(name, args)
                    if time.monotonic() >= next_poll:
                        next_poll = time.monotonic() + POLL_EVERY
                        self._poll()
                except Exception as error:   # noqa: BLE001 – relácia sa skončí s hlásením, nie ticho
                    if not self._stopping.is_set():
                        self._fatal(T("Neočakávaná chyba: %s") % clean_text(str(error), 100))
                    break
        finally:
            if self._state != "error":
                self._state = "stopped"
            self._final = True
            self._cleanup(force=True)
            self._emit()
            self.log.write(f"session end: state={self._state}" + (f" error={self._error}" if self._error else ""))
            self.log.close()
            self.done.set()

    def _load(self, index: int, start: float = 0.0) -> None:
        item = self.items[index]
        self.index = index
        self._prepare_item(item)
        self._notice = item.get("notice", "")
        item["offset"] = start if item.get("transcode") else 0.0
        self._position = start
        self._duration = item.get("duration")
        self._state, self._hint, self._error = "buffering", "", ""
        self._played = False
        self._ended_polls = 0
        self._hinted = False
        self._loaded_at = time.monotonic()
        self.server.hits.pop(index, None)
        self._emit()
        url = self.server.url(index, start if item.get("transcode") else 0.0)
        self.log.write(f"load: item {index + 1} start={start:.1f} " + ("transcoded stream" if item.get("transcode") else "original file"))
        try:
            self.backend.load(url, item, item["title"], start)
        except DlnaFault as fault:
            self.log.write(f"device refused the load: {fault} {getattr(getattr(self.backend, 'channel', None), 'last_failure', '')}")
            if not self._fallback(item, fault):
                failure = getattr(getattr(self.backend, "channel", None), "last_failure", "") or str(fault)
                self._hint = self._advice(item)
                raise CastError(T("Zariadenie súbor odmietlo (%s).") % clean_text(failure, 60)) from fault
        if item["kind"] == "image":
            self._state = "playing"
        self._emit()

    def _fallback(self, item: dict, reason) -> bool:
        """Zariadenie súbor odmietlo: raz skúsi prevod (ak je ffmpeg)."""
        current = item.get("transcode")
        if (current and not current.get("vcopy")) or item.get("tried") or not self.ffmpeg or item["kind"] == "slides":
            return False
        item["tried"] = True
        item["transcode"] = decide_transcode(self.device["kind"], item["kind"], ext_of(item["path"]), item.get("info"), True, True,
                                             device_caps(self.device))
        if not item["transcode"]:
            return False
        if item["transcode"]["mode"] == "video":
            item["transcode"].update(video_plan(((item.get("info") or {}).get("video") or [None])[0], self.device["kind"]))
            item["transcode"]["vcopy"] = False
        item["offset"] = 0.0
        self.log.write("fallback: the device did not play the original, converting")
        self._hint = T("Zariadenie súbor neprehralo, skúšam ho previesť.")
        self._plan_transcode(item)
        item["notice"] = self._notice
        self._hint = T("Zariadenie súbor neprehralo, skúšam ho previesť.")
        try:
            self.backend.load(self.server.url(self.items.index(item)), item, item["title"], 0.0)
        except CastError:
            return False
        self._loaded_at = time.monotonic()
        return True

    def _poll(self) -> None:
        item = self.items[self.index]
        try:
            result = self.backend.poll()
            self._fails = 0
        except CastError as error:
            self._fails += 1
            if self._fails >= 5 or self.backend.kind == "chromecast" and self.backend.channel.closed:
                self._fatal(str(error))
            self._emit()
            return
        elapsed = time.monotonic() - self._loaded_at
        offset = item.get("offset") or 0.0
        position = result["position"]
        self._position = (offset + position) if position is not None else self._position
        duration = item.get("duration") or result["duration"]
        self._duration = duration
        if item["kind"] == "image":
            self._state = "playing"
            self._emit()
            return
        state = result["state"]
        marker = (state, result.get("reason"), result.get("detail"))
        if marker != self._logged_reason:
            self._logged_reason = marker
            self.log.write(f"device: state={state} player/idle={result.get('reason')} last failure={result.get('detail') or '-'}")
        if state == "playing":
            self._played = True
            self._hint = ""
            self._ended_polls = 0
        hits = self.server.hits.get(self.index, 0)
        if not self._played and elapsed >= FIREWALL_WAIT and hits == 0 and not self._hinted \
                and not getattr(self.server, "_foreign_told", False):   # zariadenie z inej adresy: vlastná rada, nie firewall
            self._hinted = True
            self._hint = T("Zariadenie sa k tomuto počítaču nedostane – povoľte v bráne firewall prichádzajúce spojenia "
                           "a skontrolujte, že sú obe zariadenia v tej istej sieti.")
        if state in ("stopped", "error") and not self._played:
            if (state == "error" or elapsed >= FALLBACK_WAIT) and hits > 0 and self._fallback(item, None):
                state = "buffering"
            elif state == "error":
                self._refuse(item, result)
            else:
                state = "buffering"
        elif state in ("buffering", "stopped") and not self._played and elapsed >= LOAD_TIMEOUT and hits > 0 and not self._error:
            # zariadenie dostalo údaje, no neozvalo sa ani chybou, ani prehrávaním: berie sa to ako odmietnutie
            if not self._fallback(item, None):
                self._refuse(item, dict(result, reason=T("žiadna odpoveď")))
        if self._played and (state == "stopped" or result["ended"]) and elapsed > END_GRACE:
            self._ended_polls += 1
            if result["ended"] or self._ended_polls >= 2:
                self._state = "stopped"
                if self.index + 1 < len(self.items):
                    try:
                        self._load(self.index + 1)
                    except CastError as error:
                        self._fatal(str(error))
                        self._emit()
                else:
                    self._hint = T("Hotovo.")
                    self._final = True
                return
        if state != "error" and not self._error:
            self._state = state
        elif state == "error" and not self._error:
            self._fatal(T("Zariadenie ohlásilo chybu.") + " (" + clean_text(str(result.get("detail") or result.get("reason") or ""), 60) + ")")
            self.log.write("device error during playback: " + str(result.get("detail") or result.get("reason")))
        self._emit()

    def _advice(self, item: dict) -> str:
        """Čo sa skúšalo a čo robiť ďalej (do `hint`, ktorý ostane vidieť pri chybe)."""
        tried = T("Skúšané: %s.") % ", ".join(item.get("attempts") or [T("priamo")])
        where = self.log.path or self.log.folder
        if self.force or item.get("tried") or (item.get("transcode") or {}).get("mode") == "video" and not (item.get("transcode") or {}).get("vcopy"):
            return tried + " " + T("Skúste iný súbor alebo iné zariadenie. Podrobnosti sú v logu: %s") % where
        return tried + " " + T("Skúste zapnúť „Previesť pre TV“, iný súbor alebo iné zariadenie. Podrobnosti sú v logu: %s") % where

    def _refuse(self, item: dict, result: dict) -> None:
        reason = clean_text(str(result.get("detail") or result.get("reason") or "ERROR"), 60)
        self._fatal(T("Zariadenie súbor odmietlo (%s).") % reason)
        self._hint = self._advice(item)
        self.log.write(f"REFUSED by the device ({reason}); tried: {', '.join(item.get('attempts') or [])}")

    def _command(self, name: str, args: tuple) -> None:
        try:
            self._do(name, args)
        except DlnaFault as fault:
            self._hint = T("Zariadenie príkaz odmietlo (%s).") % clean_text(str(fault), 60)
        except CastError as error:
            self._hint = str(error)
        self._emit()

    def _do(self, name: str, args: tuple) -> None:
        item = self.items[self.index]
        if name == "play":
            self.backend.play()
        elif name == "pause":
            self.backend.pause()
        elif name == "toggle":
            if self._state == "playing":
                self.backend.pause()
                self._state = "paused"
            else:
                self.backend.play()
                self._state = "playing"
        elif name in ("seek_to", "seek_by"):
            value = _number(args[0], -1e7, 1e7)
            if value is None or item["kind"] == "image":
                return
            self._seek(item, value if name == "seek_to" else (self._position or 0.0) + value)
        elif name == "next":
            if self.index + 1 < len(self.items):
                self._load(self.index + 1)
        elif name == "previous":
            self._load(max(0, self.index - 1))
        elif name == "jump":
            if isinstance(args[0], int) and not isinstance(args[0], bool) and 0 <= args[0] < len(self.items):
                self._load(args[0])
        elif name in ("set_volume", "volume_by"):
            value = _number(args[0], -1000, 1000)
            if value is None:
                return
            if name == "volume_by":
                current = getattr(self.backend, "volume", None)
                if current is None and self.backend.kind == "dlna":
                    self.backend.get_volume()
                    current = self.backend.volume
                value = (current if current is not None else 0) + value
            self.backend.set_volume(int(max(0, min(100, value))))
        elif name == "mute":
            self.backend.set_mute(bool(args[0]))

    def _seek(self, item: dict, target: float) -> None:
        duration = item.get("duration") or self._duration
        target = max(0.0, target)
        if duration:
            target = min(target, max(0.0, duration - 1))
        if item.get("transcode"):
            if item["transcode"]["mode"] == "video" or item["transcode"]["mode"] == "audio":
                self._load(self.index, target)
            return
        self.backend.seek(target)
        self._position = target

    # --- upratanie
    def _cleanup(self, force: bool = False) -> None:
        """Upratanie sa dá volať opakovane: každé volanie urobí to, čo ešte nie je urobené (vlákno relácie môže po
        vypršaní stop(wait) vytvoriť ďalší server alebo priečinok). `force` (koniec vlákna) ide znova cez všetko."""
        with self._cleanup_lock:
            backend, server, tmp = self.backend, self.server, self._tmp
            if backend is not None and id(backend) in self._cleaned and not force:
                backend = None
            if server is not None and id(server) in self._cleaned and not force:
                server = None
            if tmp is not None and tmp in self._cleaned and not force:
                tmp = None
            self._cleaned.update(id(x) for x in (backend, server) if x is not None)
            if tmp is not None:
                self._cleaned.add(tmp)
        if backend is not None:
            for step in ("stop_media", "stop_app"):
                try:
                    getattr(backend, step, lambda: None)()
                except (CastError, OSError, AttributeError):
                    pass
            try:
                backend.close()
            except (CastError, OSError):
                pass
        if server is not None:
            server.stop()
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)
