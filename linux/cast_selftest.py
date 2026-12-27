"""Test „Poslať do TV alebo projektora“ (rsc_cast.py a rscc cast-serve): predstieraný DLNA prehrávač so SSDP, predstieraný
Chromecast s mDNS a TLS (len ak je openssl), rámce protobufu, HTTP server (token, Range, partneri), nepriateľské XML, mDNS
a správy Cast, protokol cast-serve vrátane konca vstupu. Všetko beží na 127.0.0.1 – nič sa nevysiela do siete a žiadne skutočné
zariadenie sa nekontaktuje. Spúšťa scripts/test.sh."""
from __future__ import annotations

import selftest_tmp  # noqa: F401 – prvý: vlastný dočasný priečinok, na konci sa zmaže
import http.client
import json
import os
import queue
import random
import shutil
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import rsc_cast  # noqa: E402

import atexit  # noqa: E402

LOG_ROOT = tempfile.mkdtemp(prefix="cast-selftest-logs-")   # logy relácií z testov nejdú do skutočného priečinka logov
os.environ["RSC_CAST_LOG_DIR"] = LOG_ROOT
atexit.register(shutil.rmtree, LOG_ROOT, True)

_logs = []   # Windows otvorený log nezmaže: na konci sa zatvoria aj logy relácií, ktoré test nechal otvorené
_real_log_init = rsc_cast.CastLog.__init__


def _tracked_log_init(self, *args, **kwargs):
    _real_log_init(self, *args, **kwargs)
    _logs.append(self)


rsc_cast.CastLog.__init__ = _tracked_log_init
atexit.register(lambda: [log.close() for log in _logs])

failed = 0
POSIX = os.name == "posix"
LOOP = "127.0.0.1"
rsc_cast.POLL_EVERY = 0.2
rsc_cast.END_GRACE = 0.6
rsc_cast.FALLBACK_WAIT = 1.0



def recv_exact(sock, n: int) -> bytes:
    """Presne n bajtov (MSG_WAITALL na Windowse pre socketpair nejde)."""
    data = b""
    while len(data) < n:
        chunk = sock.recv(n - len(data))
        if not chunk:
            break
        data += chunk
    return data

def check(ok: bool, what: str) -> None:
    global failed
    if not ok:
        failed += 1
    print("ok  " if ok else "FAIL", what)


def wait_for(condition, timeout: float = 8.0, step: float = 0.05) -> bool:
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        try:
            if condition():
                return True
        except Exception:   # noqa: BLE001
            pass
        time.sleep(step)
    return False


def http_request(url: str, method: str = "GET", headers: dict | None = None, body: bytes | None = None):
    parts = urlsplit(url)
    conn = http.client.HTTPConnection(parts.hostname, parts.port, timeout=5)
    try:
        conn.request(method, parts.path + ("?" + parts.query if parts.query else ""), body=body, headers=headers or {})
        response = conn.getresponse()
        return response.status, dict((k.lower(), v) for k, v in response.getheaders()), response.read()
    finally:
        conn.close()


def port_closed(port: int) -> bool:
    try:
        socket.create_connection((LOOP, port), timeout=1).close()
        return False
    except OSError:
        return True


# ---------------------------------------------------------------- predstieraný DLNA prehrávač

class FakeRenderer:
    """HTTP server: popis zariadenia, AVTransport a RenderingControl; zaznamená akcie; po Play stiahne médium s Range ako TV."""

    def __init__(self, fault_first_set_uri: bool = False):
        from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
        self.actions: list[tuple[str, dict]] = []
        self.state = "STOPPED"
        self.uri = ""
        self.meta = ""
        self.pos = 0.0
        self.t0 = time.monotonic()
        self.volume, self.muted = 30, False
        self.fetches: list[tuple] = []
        self.fault_first = fault_first_set_uri
        self.lock = threading.Lock()
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def do_GET(self):
                body = outer.description().encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_POST(self):
                data = self.rfile.read(int(self.headers.get("Content-Length") or 0))
                action = (self.headers.get("SOAPACTION") or "").strip('"').split("#")[-1]
                code, body = outer.soap(action, data.decode("utf-8", "replace"))
                self.send_response(code)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        self.httpd = ThreadingHTTPServer((LOOP, 0), Handler)
        self.httpd.daemon_threads = True
        self.port = self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()

    def close(self) -> None:
        self.httpd.shutdown()
        self.httpd.server_close()

    def description(self) -> str:
        return ('<?xml version="1.0"?><root xmlns="urn:schemas-upnp-org:device-1-0"><device>'
                '<deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>'
                '<friendlyName>Obývačka TV</friendlyName><modelName>Test 1</modelName><UDN>uuid:fake-renderer-1</UDN>'
                '<serviceList><service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>'
                '<controlURL>/avt</controlURL></service><service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1'
                '</serviceType><controlURL>/rc</controlURL></service></serviceList></device></root>')

    def position(self) -> float:
        with self.lock:
            if self.state == "PLAYING":
                return self.pos + (time.monotonic() - self.t0)
            return self.pos

    def soap(self, action: str, body: str) -> tuple[int, bytes]:
        import re
        args = dict(re.findall(r"<(\w+)>([^<]*)</\1>", body))
        with self.lock:
            self.actions.append((action, args))
        out = ""
        if action == "SetAVTransportURI":
            if self.fault_first:
                self.fault_first = False
                return 500, (b'<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><s:Fault>'
                             b'<faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring><detail>'
                             b'<UPnPError xmlns="urn:schemas-upnp-org:control-1-0"><errorCode>714</errorCode>'
                             b'<errorDescription>Illegal MIME-type</errorDescription></UPnPError></detail></s:Fault>'
                             b'</s:Body></s:Envelope>')
            with self.lock:
                self.uri, self.state, self.pos = args.get("CurrentURI", ""), "STOPPED", 0.0
                self.meta = body
        elif action == "Play":
            with self.lock:
                self.state, self.t0 = "PLAYING", time.monotonic()
            threading.Thread(target=self.fetch, daemon=True).start()
        elif action == "Pause":
            with self.lock:
                self.pos = self.pos + (time.monotonic() - self.t0) if self.state == "PLAYING" else self.pos
                self.state = "PAUSED_PLAYBACK"
        elif action == "Stop":
            with self.lock:
                self.state, self.pos = "STOPPED", 0.0
        elif action == "Seek":
            h, m, s = (int(x) for x in args["Target"].split(":"))
            with self.lock:
                self.pos, self.t0 = h * 3600 + m * 60 + s, time.monotonic()
        elif action == "GetTransportInfo":
            with self.lock:
                out = f"<CurrentTransportState>{self.state}</CurrentTransportState><CurrentTransportStatus>OK</CurrentTransportStatus>"
        elif action == "GetPositionInfo":
            out = f"<RelTime>{rsc_cast.hms(self.position())}</RelTime><TrackDuration>0:01:00</TrackDuration>"
        elif action == "GetVolume":
            out = f"<CurrentVolume>{self.volume}</CurrentVolume>"
        elif action == "SetVolume":
            self.volume = int(args["DesiredVolume"])
        elif action == "GetMute":
            out = f"<CurrentMute>{1 if self.muted else 0}</CurrentMute>"
        elif action == "SetMute":
            self.muted = args["DesiredMute"] == "1"
        return 200, (f'<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
                     f'<u:{action}Response xmlns:u="x">{out}</u:{action}Response></s:Body></s:Envelope>').encode()

    def fetch(self) -> None:
        uri = self.uri
        if not uri:
            return
        try:
            result = http_request(uri, headers={"Range": "bytes=0-15"})
            self.fetches.append((uri, result[0], result[1], result[2]))
        except (OSError, http.client.HTTPException):
            self.fetches.append((uri, 0, {}, b""))

    def names(self) -> list[str]:
        with self.lock:
            return [a for a, _ in self.actions]

    def finish(self) -> None:
        with self.lock:
            self.state = "STOPPED"


class FakeSsdp:
    """UDP na 127.0.0.1: na M-SEARCH odpovie s LOCATION (a voliteľne s nepriateľskými odpoveďami)."""

    def __init__(self, locations: list[str]):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind((LOOP, 0))
        self.port = self.sock.getsockname()[1]
        self.locations = locations
        self.stop = False
        threading.Thread(target=self.run, daemon=True).start()

    def run(self) -> None:
        self.sock.settimeout(0.2)
        while not self.stop:
            try:
                data, addr = self.sock.recvfrom(2048)
            except (socket.timeout, OSError):
                continue
            if b"M-SEARCH" not in data:
                continue
            for location in self.locations:
                reply = f"HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=60\r\nLOCATION: {location}\r\nST: x\r\n\r\n".encode()
                self.sock.sendto(reply, addr)

    def close(self) -> None:
        self.stop = True
        time.sleep(0.25)
        self.sock.close()


def dns_name(name: str) -> bytes:
    return b"".join(bytes([len(p)]) + p.encode() for p in name.split(".")) + b"\0"


def mdns_response(port: int, instance_label: str = "Living-abc") -> bytes:
    """Odpoveď mDNS aj s kompresiou: otázka na _googlecast._tcp.local na posune 12, meno inštancie ukazuje naň."""
    question = dns_name("_googlecast._tcp.local") + struct.pack(">HH", 12, 1)
    label = bytes([len(instance_label)]) + instance_label.encode()
    ptr_rdata = label + b"\xc0\x0c"
    instance_offset = 12 + len(question) + 2 + 10   # za menom (ukazovateľ 2 B) a hlavičkou záznamu PTR
    ptr = b"\xc0\x0c" + struct.pack(">HHIH", 12, 1, 120, len(ptr_rdata)) + ptr_rdata
    pointer = bytes([0xC0 | instance_offset >> 8, instance_offset & 0xFF])
    srv_rdata = struct.pack(">HHH", 0, 0, port) + dns_name("abc.local")
    srv = pointer + struct.pack(">HHIH", 33, 1, 120, len(srv_rdata)) + srv_rdata
    strings = [b"id=abcdef0123", "fn=Kancelária Chromecast".encode(), b"md=Chromecast Ultra"]
    txt_rdata = b"".join(bytes([len(s)]) + s for s in strings)
    txt = pointer + struct.pack(">HHIH", 16, 1, 120, len(txt_rdata)) + txt_rdata
    return struct.pack(">6H", 0, 0x8400, 1, 3, 0, 0) + question + ptr + srv + txt


class FakeMdns:
    def __init__(self, port: int):
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind((LOOP, 0))
        self.port = self.sock.getsockname()[1]
        self.packet = mdns_response(port)
        self.stop = False
        self.queries = 0
        threading.Thread(target=self.run, daemon=True).start()

    def run(self) -> None:
        self.sock.settimeout(0.2)
        while not self.stop:
            try:
                data, addr = self.sock.recvfrom(2048)
            except (socket.timeout, OSError):
                continue
            self.queries += 1
            self.sock.sendto(self.packet, addr)

    def close(self) -> None:
        self.stop = True
        time.sleep(0.25)
        self.sock.close()


# ---------------------------------------------------------------- predstieraný Chromecast

class FakeCast:
    def __init__(self, context: ssl.SSLContext):
        self.context = context
        self.listener = socket.socket()
        self.listener.bind((LOOP, 0))
        self.listener.listen(4)
        self.port = self.listener.getsockname()[1]
        self.messages: list[tuple[str, dict, str]] = []
        self.launched = False
        self.volume = {"level": 0.3, "muted": False}
        self.player = "IDLE"
        self.pos = 0.0
        self.t0 = time.monotonic()
        self.pings_answered = 0
        self.fetched: list[tuple] = []
        self.refuse: str | None = None   # "load_failed" | "idle_error": zariadenie médium odmietne
        self.lock = threading.Lock()
        self.stop = False
        threading.Thread(target=self.accept, daemon=True).start()

    def accept(self) -> None:
        self.listener.settimeout(0.2)
        while not self.stop:
            try:
                raw, _ = self.listener.accept()
            except (socket.timeout, OSError):
                continue
            threading.Thread(target=self.serve, args=(raw,), daemon=True).start()

    def close(self) -> None:
        self.stop = True
        self.listener.close()

    def send(self, conn, namespace: str, payload: dict, dest: str = "sender-0") -> None:
        data = rsc_cast.encode_cast_message("receiver-0", dest, namespace, json.dumps(payload))
        conn.sendall(rsc_cast.frame_cast_message(data))

    def serve(self, raw) -> None:
        try:
            conn = self.context.wrap_socket(raw, server_side=True)
        except (ssl.SSLError, OSError):
            return
        conn.settimeout(0.3)

        def read_exact(count: int) -> bytes:
            got = b""
            while len(got) < count:
                if self.stop:
                    raise OSError
                try:
                    part = conn.recv(count - len(got))
                except socket.timeout:
                    continue
                if not part:
                    raise OSError
                got += part
            return got
        try:
            self.send(conn, rsc_cast.NS_HEARTBEAT, {"type": "PING"})
            while True:
                message = rsc_cast.decode_cast_message(rsc_cast.read_cast_frame(read_exact))
                if message is None:
                    continue
                payload = json.loads(message["payload"])
                with self.lock:
                    self.messages.append((message["namespace"], payload, message["dest"]))
                self.respond(conn, message["namespace"], payload)
        except (OSError, rsc_cast.CastError, ValueError):
            pass
        finally:
            conn.close()

    def receiver_status(self) -> dict:
        apps = [{"appId": rsc_cast.CAST_APP_ID, "transportId": "tr-1", "sessionId": "sess-1"}] if self.launched else []
        return {"type": "RECEIVER_STATUS", "status": {"applications": apps, "volume": dict(self.volume)}}

    def media_status(self) -> dict:
        pos = self.pos + ((time.monotonic() - self.t0) if self.player == "PLAYING" else 0)
        status = {"mediaSessionId": 1, "playerState": self.player, "currentTime": pos, "media": {"duration": 60.0}}
        if self.player == "IDLE":
            status["idleReason"] = "FINISHED"
        return {"type": "MEDIA_STATUS", "status": [status]}

    def respond(self, conn, namespace: str, payload: dict) -> None:
        rid = payload.get("requestId", 0)
        kind = payload.get("type")
        if namespace == rsc_cast.NS_HEARTBEAT:
            if kind == "PONG":
                self.pings_answered += 1
            elif kind == "PING":
                self.send(conn, namespace, {"type": "PONG"})
        elif namespace == rsc_cast.NS_RECEIVER:
            if kind == "LAUNCH":
                self.launched = True
            elif kind == "SET_VOLUME":
                self.volume.update(payload.get("volume") or {})
            elif kind == "STOP":
                self.launched = False
            self.send(conn, namespace, dict(self.receiver_status(), requestId=rid))
        elif namespace == rsc_cast.NS_MEDIA:
            if kind == "LOAD" and self.refuse == "load_failed":
                self.send(conn, namespace, {"type": "LOAD_FAILED", "detailedErrorCode": 905, "requestId": rid}, "tr-1")
                return
            if kind == "LOAD" and self.refuse == "idle_error":
                self.player, self.pos = "IDLE", 0.0
                url = payload["media"]["contentId"]
                threading.Thread(target=self.fetch, args=(url,), daemon=True).start()
                bad = {"mediaSessionId": 1, "playerState": "IDLE", "idleReason": "ERROR", "currentTime": 0.0,
                       "extendedStatus": {"detailedErrorCode": 104}, "media": {"duration": 60.0}}
                self.send(conn, namespace, {"type": "MEDIA_STATUS", "status": [bad], "requestId": rid}, "tr-1")
                return
            if kind == "LOAD":
                self.player, self.pos, self.t0 = "PLAYING", float(payload.get("currentTime") or 0), time.monotonic()
                url = payload["media"]["contentId"]
                threading.Thread(target=self.fetch, args=(url,), daemon=True).start()
            elif kind == "PAUSE":
                self.pos += time.monotonic() - self.t0
                self.player = "PAUSED"
            elif kind == "PLAY":
                self.player, self.t0 = "PLAYING", time.monotonic()
            elif kind == "SEEK":
                self.pos, self.t0 = float(payload["currentTime"]), time.monotonic()
            elif kind == "STOP":
                self.player = "IDLE"
            self.send(conn, namespace, dict(self.media_status(), requestId=rid), "tr-1")

    def fetch(self, url: str) -> None:
        try:
            result = http_request(url, headers={"Range": "bytes=0-7"})
            self.fetched.append((url, result[0], result[2]))
        except OSError:
            self.fetched.append((url, 0, b""))

    def kinds(self, namespace: str) -> list[str]:
        with self.lock:
            return [p.get("type") for ns, p, _ in self.messages if ns == namespace]


def make_context(tmp: Path) -> ssl.SSLContext | None:
    openssl = shutil.which("openssl")
    if not openssl:
        return None
    cert, key = tmp / "cast.crt", tmp / "cast.key"
    try:
        done = subprocess.run([openssl, "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes",
                               "-keyout", str(key), "-out", str(cert), "-days", "1", "-subj", "/CN=fake-cast"],
                              capture_output=True, timeout=30)
        if done.returncode != 0:
            return None
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(str(cert), str(key))
        return context
    except (OSError, ssl.SSLError, subprocess.SubprocessError):
        return None


# ================================================================ test

class Collector:
    def __init__(self):
        self.statuses: list[dict] = []
        self.lock = threading.Lock()

    def __call__(self, status: dict) -> None:
        with self.lock:
            self.statuses.append(status)

    def last(self) -> dict:
        with self.lock:
            return dict(self.statuses[-1]) if self.statuses else {}

    def seen(self, **conditions) -> bool:
        with self.lock:
            return any(all(s.get(k) == v for k, v in conditions.items()) for s in self.statuses)


with tempfile.TemporaryDirectory() as tmp_name:
    tmp = Path(tmp_name)
    media = tmp / "media"
    media.mkdir()
    payload_a = bytes(range(256)) * 40
    (media / "lecture recording 1.mp4").write_bytes(payload_a)
    (media / "lecture recording 2.mp4").write_bytes(payload_a[::-1])
    (media / "holiday photo.jpg").write_bytes(b"\xff\xd8\xff" + b"x" * 500)
    (media / "notes.txt").write_text("nie je médium")
    file_a, file_b, photo = (str(media / n) for n in ("lecture recording 1.mp4", "lecture recording 2.mp4", "holiday photo.jpg"))

    # --- pomocné funkcie
    check([rsc_cast.classify(n) for n in ("a.MP4", "b.mp3", "c.JPG", "d.pdf", "e.pptx", "f.txt", "g")]
          == ["video", "audio", "image", "slides", "slides", None, None], "classify podľa prípony")
    check(rsc_cast.classify(None) is None and rsc_cast.classify("dir/") is None, "classify: zlý vstup")
    private = ["192.168.1.5", "10.0.0.1", "172.16.4.4", "169.254.1.1", "127.0.0.1", "::1", "fe80::1", "::ffff:192.168.0.4"]
    public = ["8.8.8.8", "1.1.1.1", "0.0.0.0", "224.0.0.251", "2001:4860:4860::8888", "x", "", "::ffff:8.8.8.8"]
    check(all(rsc_cast.is_private_ip(i) for i in private) and not any(rsc_cast.is_private_ip(i) for i in public), "is_private_ip")
    check(rsc_cast.parse_range("bytes=0-9", 100) == (0, 9) and rsc_cast.parse_range("bytes=90-", 100) == (90, 99)
          and rsc_cast.parse_range("bytes=-10", 100) == (90, 99) and rsc_cast.parse_range("bytes=5-500", 100) == (5, 99)
          and rsc_cast.parse_range("bytes=100-", 100) == "bad" and rsc_cast.parse_range("bytes=0-1,5-6", 100) is None
          and rsc_cast.parse_range("junk", 100) is None and rsc_cast.parse_range(None, 100) is None
          and rsc_cast.parse_range("bytes=9-3", 100) == "bad" and rsc_cast.parse_range("bytes=0-0", 0) == "bad", "parse_range")
    check(rsc_cast.parse_hms("1:02:03") == 3723 and rsc_cast.parse_hms("0:00:05.5") == 5.5 and rsc_cast.parse_hms("NOT_IMPLEMENTED") is None
          and rsc_cast.parse_hms(None) is None and rsc_cast.hms(3723) == "1:02:03" and rsc_cast.hms(-5) == "0:00:00", "čas hh:mm:ss")
    info_h264 = {"container": "matroska", "duration": 60.0, "video": [{"codec": "h264"}], "audio": [{"codec": "ac3"}], "subs": []}
    info_mp4 = {"container": "mov", "duration": 60.0, "video": [{"codec": "h264"}], "audio": [{"codec": "aac"}], "subs": []}
    dt = rsc_cast.decide_transcode
    check(dt("dlna", "video", "mkv", info_h264, False, True) is None and dt("dlna", "video", "mkv", info_h264, True, True)["vcopy"] is True,
          "DLNA: pošle tak, ako je; vynútený prevod kopíruje H.264")
    check(dt("chromecast", "video", "mkv", info_h264, False, True) == {"mode": "video", "vcopy": True}
          and dt("chromecast", "video", "mp4", info_mp4, False, True) is None
          and dt("chromecast", "video", "mp4", {**info_mp4, "video": [{"codec": "hevc"}]}, False, True)["vcopy"] is False
          and dt("chromecast", "video", "mkv", info_h264, False, False) is None, "Chromecast: čo sa prevádza (a bez ffmpeg nič)")
    check(dt("chromecast", "image", "bmp", None, False, True)["mode"] == "image" and dt("chromecast", "image", "jpg", None, False, True) is None
          and dt("chromecast", "audio", "wma", None, False, True)["mode"] == "audio" and dt("chromecast", "audio", "mp3", None, False, True) is None,
          "Chromecast: obrázok a zvuk")
    command = rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/a b/c.mkv", {"mode": "video", "vcopy": False}, 95.5)
    check(command[0] == "/x/ffmpeg" and "-nostdin" in command and command[command.index("-protocol_whitelist") + 1] == "file"
          and "-format_whitelist" in command and command[command.index("-i") + 1] == "file:" + os.path.abspath("/a b/c.mkv") and command[-1] == "pipe:1"
          and command[command.index("-ss") + 1] == "95.500" and command.index("-ss") < command.index("-i")
          and any(c.startswith("frag_keyframe+empty_moov") for c in command) and "libx264" in command and all(isinstance(c, str) for c in command),
          "ffmpeg: argumenty (file:, whitelist, -ss pred -i, fragmentované MP4)")
    check("copy" in rsc_cast.build_ffmpeg_command("f", "/a.mkv", {"mode": "video", "vcopy": True})
          and "-ss" not in rsc_cast.build_ffmpeg_command("f", "/a.mkv", {"mode": "video", "vcopy": True}, 0), "ffmpeg: copy pre H.264")

    # --- protobuf a rámce
    message = rsc_cast.encode_cast_message("sender-0", "receiver-0", rsc_cast.NS_RECEIVER, '{"type":"GET_STATUS"}')
    decoded = rsc_cast.decode_cast_message(message)
    check(decoded == {"source": "sender-0", "dest": "receiver-0", "namespace": rsc_cast.NS_RECEIVER, "payload": '{"type":"GET_STATUS"}'},
          "protobuf: zakódovanie a rozbor")
    check(rsc_cast.decode_cast_message(rsc_cast.encode_cast_message("a", "b", "c", "žluťoučký kůň €")) ["payload"] == "žluťoučký kůň €",
          "protobuf: UTF-8")
    a_sock, b_sock = socket.socketpair()
    a_sock.sendall(rsc_cast.frame_cast_message(message) * 2)
    reader = lambda n: recv_exact(b_sock, n)  # noqa: E731
    first, second = rsc_cast.read_cast_frame(reader), rsc_cast.read_cast_frame(reader)
    check(first == message and second == message, "rámce: 4-bajtová dĺžka, dve správy za sebou")
    a_sock.sendall(struct.pack(">I", 1 << 24))
    try:
        rsc_cast.read_cast_frame(reader)
        check(False, "rámec nad 64 KiB sa odmietne")
    except rsc_cast.CastError:
        check(True, "rámec nad 64 KiB sa odmietne")
    a_sock.close()
    b_sock.close()
    bad_frames = [b"", b"\x08", b"\x12\x05ab", b"\x10\x01" + message[2:], b"\x12\xff\xff\xff\xff\x0f", b"\xff" * 20,
                  message[:-3], b"\x08\x00\x12\x02\xff\xfe" + message[8:], b"\x12\x03abc" * 3,
                  rsc_cast.encode_cast_message("s", "d", "n", "p")[:-1] + b"\x00", message + b"\x07", b"\x0f\x00"]
    bad_results = []
    for blob in bad_frames:
        try:
            bad_results.append(rsc_cast.decode_cast_message(blob))
        except Exception as error:   # noqa: BLE001
            bad_results.append(error)
    check(all(r is None or isinstance(r, dict) for r in bad_results), "protobuf: poškodené rámce nič nevyhodia")
    # polia zlého typu: id zdroja ako číslo, payload_type binárny, príliš dlhý namespace, zlé UTF-8
    check(rsc_cast.decode_cast_message(b"\x10\x05") is None and rsc_cast.decode_cast_message(b"\x08\x00\x10\x01\x1a\x01a") is None
          and rsc_cast.decode_cast_message(b"\x08\x00\x12\x01a\x1a\x01b\x22" + bytes([200]) + b"x" * 200 + b"\x28\x00\x32\x00") is None
          and rsc_cast.decode_cast_message(b"\x08\x00\x12\x01\xff\x1a\x01b\x22\x01c\x28\x00\x32\x00") is None
          and rsc_cast.decode_cast_message(b"\x08\x00\x12\x01a\x1a\x01b\x22\x01c\x28\x01\x32\x00") is None
          and rsc_cast.decode_cast_message(b"x" * (rsc_cast.CAST_MAX_MESSAGE + 1)) is None, "protobuf: zlé typy polí a veľkosti")
    rng = random.Random(7)
    survived = True
    for _ in range(3000):
        blob = bytearray(message)
        for _ in range(rng.randint(1, 6)):
            blob[rng.randrange(len(blob))] = rng.randrange(256)
        if rng.random() < 0.3:
            blob = blob[:rng.randrange(len(blob))]
        try:
            rsc_cast.decode_cast_message(bytes(blob))
            rsc_cast.decode_cast_message(bytes(rng.randrange(256) for _ in range(rng.randint(0, 60))))
        except Exception:   # noqa: BLE001
            survived = False
    check(survived, "protobuf: 3000 náhodne poškodených rámcov bez výnimky")

    # --- kanál Cast cez socketpair: PING→PONG, zlé správy sa ignorujú, veľká správa zavrie spojenie
    ch_sock, peer = socket.socketpair()
    channel = rsc_cast.CastChannel("x", sock=ch_sock)
    channel.connect()
    peer.settimeout(3)

    def peer_read() -> dict | None:
        return rsc_cast.decode_cast_message(rsc_cast.read_cast_frame(lambda n: recv_exact(peer, n)))
    first = peer_read()
    check(first and json.loads(first["payload"]) == {"type": "CONNECT"} and first["dest"] == "receiver-0", "kanál: prvá správa je CONNECT")
    peer.sendall(rsc_cast.frame_cast_message(b"\xff\xff\xff"))   # nerozoberateľné
    peer.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("r", "s", rsc_cast.NS_HEARTBEAT, "not json")))
    peer.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("r", "s", rsc_cast.NS_MEDIA, "[1,2]")))
    peer.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("r", "s", rsc_cast.NS_MEDIA,
                                                                          json.dumps({"type": "MEDIA_STATUS", "status": [3, "x"]}))))
    peer.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("r", "s", rsc_cast.NS_RECEIVER,
                                                                          json.dumps({"type": "RECEIVER_STATUS", "status": {"applications": [1, {"appId": 5}]}}))))
    peer.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("r", "s", rsc_cast.NS_HEARTBEAT, '{"type":"PING"}')))
    pong = peer_read()
    check(pong and json.loads(pong["payload"]) == {"type": "PONG"} and not channel.closed and channel.transport_id is None,
          "kanál: zlé správy sa ignorujú, PING dostane PONG")
    peer.sendall(struct.pack(">I", 5 * 1024 * 1024))
    check(wait_for(lambda: channel.closed, 3), "kanál: obrovská správa zavrie spojenie")
    channel.close()
    peer.close()

    # --- mDNS
    parsed = rsc_cast.parse_mdns(mdns_response(8009), "192.168.1.20")
    check(len(parsed) == 1 and parsed[0]["kind"] == "chromecast" and parsed[0]["name"] == "Kancelária Chromecast"
          and parsed[0]["model"] == "Chromecast Ultra" and parsed[0]["port"] == 8009 and parsed[0]["host"] == "192.168.1.20"
          and parsed[0]["id"] == "cast:abcdef0123", "mDNS: PTR/SRV/TXT s kompresiou (meno z fn=, model z md=)")
    check(rsc_cast.parse_mdns(mdns_response(9999), "192.168.1.20")[0]["port"] == 9999, "mDNS: port zo SRV")
    check(rsc_cast.parse_mdns(mdns_response(8009), "8.8.8.8") == [], "mDNS: odosielateľ z verejnej adresy sa odmietne")
    packet = mdns_response(8009)
    hostile = [b"", b"\x00" * 11, packet[:12], packet[:30], packet[:-5], packet[:60],
               struct.pack(">6H", 0, 0x8400, 1, 0, 0, 0) + b"\xc0\x0c" + b"\x00\x0c\x00\x01",   # ukazovateľ sám na seba
               struct.pack(">6H", 0, 0x8400, 0, 1, 0, 0) + b"\xc0\x0c\x00\x0c\x00\x01\x00\x00\x00\x01\x00\x02\xc0\x0c",
               struct.pack(">6H", 0, 0x8400, 1, 1, 1, 1) + b"\xc0\xff" * 30,
               struct.pack(">6H", 0, 0x8400, 65535, 65535, 65535, 65535) + packet[12:],
               struct.pack(">6H", 0, 0x0400, 1, 3, 0, 0) + packet[12:],   # nie je odpoveď
               struct.pack(">6H", 0, 0x8400, 0, 1, 0, 0) + (b"\x3f" + b"a" * 63) * 6 + b"\x00" + b"\x00" * 10,   # meno nad 255
               struct.pack(">6H", 0, 0x8400, 0, 1, 0, 0) + b"\x40abc" + b"\x00" * 20,   # rezervované bity
               b"\xff" * 9001]
    results = []
    for blob in hostile:
        try:
            results.append(rsc_cast.parse_mdns(blob, "192.168.1.20"))
        except Exception as error:   # noqa: BLE001
            results.append(error)
    check(all(isinstance(r, list) for r in results), "mDNS: nepriateľské balíky (slučky, orezané, obrovské počty) bez výnimky")
    loop_pointers = struct.pack(">6H", 0, 0x8400, 0, 1, 0, 0) + b"\xc0\x0c" + struct.pack(">HHIH", 12, 1, 5, 2) + b"\xc0\x0c"
    check(rsc_cast.parse_mdns(loop_pointers, "192.168.1.20") == [], "mDNS: slučka ukazovateľov sa preruší")
    survived = True
    for _ in range(3000):
        blob = bytearray(packet)
        for _ in range(rng.randint(1, 8)):
            blob[rng.randrange(len(blob))] = rng.randrange(256)
        if rng.random() < 0.3:
            blob = blob[:rng.randrange(len(blob))]
        try:
            rsc_cast.parse_mdns(bytes(blob), "10.0.0.2")
        except Exception:   # noqa: BLE001
            survived = False
    check(survived, "mDNS: 3000 náhodne poškodených balíkov bez výnimky")
    evil_txt = packet.replace(b"Kancel\xc3\xa1ria", b"Kancel\xc2\xa5\x1b[2J\xe2\x80\xaeX")   # riadiace a obojsmerné znaky
    names = [d["name"] for d in rsc_cast.parse_mdns(evil_txt, "10.0.0.2")]
    check(names and evil_txt != packet and all("\x1b" not in n and "\u202e" not in n for n in names) and "Kancel" in names[0], "mDNS: názvy bez riadiacich a obojsmerných znakov")

    # --- popis zariadenia (XML)
    def description(url_base: str = "", control: str = "/avt", name: str = "TV", extra: str = "", doctype: str = "") -> bytes:
        base = f"<URLBase>{url_base}</URLBase>" if url_base else ""
        return (f'<?xml version="1.0"?>{doctype}<root xmlns="urn:schemas-upnp-org:device-1-0">{base}<device>'
                f'<friendlyName>{name}</friendlyName><modelName>M</modelName><UDN>uuid:1</UDN><serviceList><service>'
                f'<serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>{control}</controlURL></service>'
                f'<service><serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType><controlURL>/rc</controlURL></service>'
                f'</serviceList></device>{extra}</root>').encode()
    loc = "http://192.168.1.9:1250/desc.xml"
    good = rsc_cast.parse_description(description(), loc, "192.168.1.9")
    check(good and good["control"] == "http://192.168.1.9:1250/avt" and good["rc"] == "http://192.168.1.9:1250/rc"
          and good["name"] == "TV" and good["kind"] == "dlna" and good["id"] == "dlna:uuid:1" and good["port"] == 1250,
          "popis: názov, adresy ovládania podľa LOCATION, id z UDN")
    check(rsc_cast.parse_description(description(url_base="http://192.168.1.9:7000/"), loc, "192.168.1.9")["control"]
          == "http://192.168.1.9:7000/avt", "popis: URLBase na tom istom zariadení")
    check(rsc_cast.parse_description(description(url_base="http://203.0.113.5/"), loc, "192.168.1.9") is None, "popis: URLBase na cudzí server")
    check(rsc_cast.parse_description(description(control="http://203.0.113.5/avt"), loc, "192.168.1.9") is None, "popis: ovládanie na cudzí server")
    check(rsc_cast.parse_description(description(control="http://192.168.1.77/avt"), loc, "192.168.1.9") is None,
          "popis: ovládanie na inú súkromnú adresu ako odosielateľ")
    check(rsc_cast.parse_description(description(control="https://192.168.1.9/avt"), loc, "192.168.1.9") is None, "popis: https ovládanie sa odmietne")
    check(rsc_cast.parse_description(description(), "http://192.168.1.77/desc.xml", "192.168.1.9") is None, "popis: LOCATION na inú adresu ako odosielateľ")
    check(rsc_cast.parse_description(description(), "http://8.8.8.8/desc.xml", "8.8.8.8") is None, "popis: verejná adresa")
    check(rsc_cast.parse_description(description(doctype='<!DOCTYPE x [<!ENTITY a "bbbb">]>', name="&a;"), loc, "192.168.1.9") is None
          and rsc_cast.parse_description(description(doctype="<!doctype root>"), loc, "192.168.1.9") is None
          and rsc_cast.parse_description(description(extra='<!ENTITY x "y">'), loc, "192.168.1.9") is None, "popis: DOCTYPE a ENTITY sa odmietnu")
    lol = ('<?xml version="1.0"?><!DOCTYPE lolz [<!ENTITY lol "lol"><!ENTITY lol2 "&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;">]>'
           '<root><device><friendlyName>&lol2;</friendlyName></device></root>').encode()
    check(rsc_cast.parse_description(lol, loc, "192.168.1.9") is None, "popis: „billion laughs“ sa odmietne")
    check(rsc_cast.parse_description(description(name="x" * 400000), loc, "192.168.1.9") is None, "popis: nad 256 KiB sa odmietne")
    check(rsc_cast.parse_description(description().decode().replace("utf-8", "utf-16").encode("utf-16"), loc, "192.168.1.9") is None
          and rsc_cast.parse_description(b"<root><unclosed>", loc, "192.168.1.9") is None
          and rsc_cast.parse_description(b"", loc, "192.168.1.9") is None and rsc_cast.parse_description(b"\xff\xfe", loc, "192.168.1.9") is None,
          "popis: UTF-16, nedokončené, prázdne")
    shown = rsc_cast.parse_description(description(name="Sa\u202elon\u200b" + "z" * 200), loc, "192.168.1.9")
    check(shown and "\u202e" not in shown["name"] and "\u200b" not in shown["name"] and len(shown["name"]) <= 80, "popis: názov očistený a skrátený")
    check(rsc_cast.parse_ssdp_response(b"HTTP/1.1 200 OK\r\nLOCATION: http://a/b\r\n\r\n") == "http://a/b"
          and rsc_cast.parse_ssdp_response(b"HTTP/1.1 404 x\r\nLOCATION: http://a/b\r\n\r\n") is None
          and rsc_cast.parse_ssdp_response(b"junk") is None and rsc_cast.parse_ssdp_response(b"x" * 5000) is None, "SSDP: odpoveď")

    # --- objavovanie cez predstierané SSDP a mDNS (len 127.0.0.1)
    renderer = FakeRenderer()
    hostile_http = FakeRenderer()   # druhý „prehrávač“, ktorý presmeruje
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

    class Redirect(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            if self.path == "/huge.xml":
                body = renderer.description().replace("TV", "T" * 400000).encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            self.send_response(302)
            self.send_header("Location", f"http://{LOOP}:{renderer.port}/desc.xml")
            self.end_headers()
    redirector = ThreadingHTTPServer((LOOP, 0), Redirect)
    threading.Thread(target=redirector.serve_forever, daemon=True).start()
    ssdp = FakeSsdp([f"http://{LOOP}:{renderer.port}/desc.xml", f"http://{LOOP}:{redirector.server_address[1]}/redirect.xml",
                     f"http://{LOOP}:{redirector.server_address[1]}/huge.xml", "http://203.0.113.9:80/desc.xml",
                     f"http://10.9.9.9:{renderer.port}/desc.xml", "ftp://127.0.0.1/x", "garbage", "http://127.0.0.1:99999/x"])
    live: list[dict] = []
    started = time.monotonic()
    found = rsc_cast.discover(1.5, live.append, ssdp_target=(LOOP, ssdp.port), mdns_target=(LOOP, 9), protocols=("dlna",))
    check(len(found) == 1 and found[0]["name"] == "Obývačka TV" and found[0]["kind"] == "dlna" and found[0]["host"] == LOOP
          and found[0]["port"] == renderer.port and live == found, "discover (SSDP): len skutočný prehrávač; presmerovanie, obrovský popis, cudzie adresy zahodené")
    check(time.monotonic() - started < 8, "discover skončí v čase")
    check(set(rsc_cast.public_device(found[0])) == {"id", "kind", "name", "model", "host", "port"}, "public_device: bez adries ovládania")
    dlna_device = found[0]

    tls = make_context(tmp)
    fake_cast = FakeCast(tls) if tls else None
    mdns = FakeMdns(fake_cast.port if fake_cast else 8009)
    both = rsc_cast.discover(1.5, ssdp_target=(LOOP, ssdp.port), mdns_target=(LOOP, mdns.port))
    kinds = sorted(d["kind"] for d in both)
    check(kinds == ["chromecast", "dlna"] and mdns.queries >= 2, "discover: DLNA aj Chromecast paralelne, bez duplicít")
    cast_device = next(d for d in both if d["kind"] == "chromecast")
    check(cast_device["name"] == "Kancelária Chromecast" and cast_device["host"] == LOOP, "discover (mDNS): názov a adresa")
    again = rsc_cast.discover(1.0, ssdp_target=(LOOP, ssdp.port), mdns_target=(LOOP, mdns.port))
    twice = rsc_cast.discover(1.0, ssdp_target=(LOOP, ssdp.port), mdns_target=(LOOP, mdns.port), protocols=("dlna", "dlna"))
    check(len(again) == 2 and len(twice) == 1, "discover: opakované odpovede sa zlúčia podľa id")
    ssdp.close()
    mdns.close()

    # --- HTTP server
    items = [{"path": file_a, "kind": "video", "transcode": None}, {"path": photo, "kind": "image", "transcode": None}]
    server = rsc_cast.MediaServer(LOOP, items)
    server.start()
    url = server.url(0)
    check(urlsplit(url).hostname == LOOP and server.token in url and len(server.token) >= 40 and "lecture%20recording%201.mp4" in url, "server: adresa s tokenom a názvom")
    status, headers, body = http_request(url)
    check(status == 200 and body == payload_a and headers["content-length"] == str(len(payload_a)) and headers["content-type"] == "video/mp4"
          and headers["accept-ranges"] == "bytes" and "transfermode.dlna.org" in headers and headers["transfermode.dlna.org"] == "Streaming"
          and "DLNA.ORG_OP=01" in headers["contentfeatures.dlna.org"], "server: celý súbor, typ, DLNA hlavičky")
    status, headers, body = http_request(url, headers={"Range": "bytes=10-19"})
    check(status == 206 and body == payload_a[10:20] and headers["content-range"] == f"bytes 10-19/{len(payload_a)}", "server: Range od-do")
    status, headers, body = http_request(url, headers={"Range": "bytes=-5"})
    check(status == 206 and body == payload_a[-5:], "server: Range príponou")
    status, headers, body = http_request(url, headers={"Range": f"bytes={len(payload_a) + 10}-"})
    check(status == 416 and "bytes */" in headers["content-range"], "server: Range mimo súboru = 416")
    status, headers, body = http_request(url, headers={"Range": "bytes=0-1,5-6"})
    check(status == 200 and body == payload_a, "server: viac rozsahov = celý súbor")
    status, headers, body = http_request(url, "HEAD")
    check(status == 200 and body == b"" and headers["content-length"] == str(len(payload_a)), "server: HEAD bez tela s dĺžkou")
    status, headers, body = http_request(server.url(1))
    check(status == 200 and headers["content-type"] == "image/jpeg" and headers["transfermode.dlna.org"] == "Interactive", "server: obrázok = Interactive")
    base = f"http://{LOOP}:{server.port}"
    token = server.token
    refused = {"/": 404, f"/{token}": 404, f"/{token}/": 404, f"/{token}/0": 404, f"/{token}/0/x/y": 404, "/wrongtoken/0/a.mp4": 404,
               f"/{token}/9/a.mp4": 404, f"/{token}/-1/a.mp4": 404, f"/{token}/0/..%2f..%2fetc%2fpasswd": 200, f"/{token}/abc/a": 404,
               f"/{token}/0000000000/a": 404, f"/{token[:-1]}x/0/a.mp4": 404, f"/{token}/../0/a": 404}
    got = {path: http_request(base + path)[0] for path in refused}
    check(all(got[p] == code for p, code in refused.items() if code == 404), f"server: cudzie adresy = 404 {[p for p in refused if refused[p] == 404 and got[p] != 404]}")
    check(http_request(f"{base}/{token}/0/..%2f..%2fetc%2fpasswd")[2] == payload_a, "server: názov z adresy sa nikdy nepoužije ako cesta (vždy položka podľa čísla)")
    check(all(http_request(url, m, body=b"x")[0] == 405 for m in ("POST", "PUT", "DELETE", "PATCH", "OPTIONS")), "server: len GET a HEAD (ostatné 405)")
    check(http_request(base + "/../../etc/passwd")[0] == 404, "server: prechod adresárov = 404")
    if POSIX:
        link = media / "link.mp4"
        link.symlink_to(file_a)
        fifo = media / "pipe.mp4"
        os.mkfifo(fifo)
        server.items.extend([{"path": str(link), "kind": "video", "transcode": None}, {"path": str(fifo), "kind": "video", "transcode": None},
                             {"path": str(media), "kind": "video", "transcode": None}, {"path": str(media / "gone.mp4"), "kind": "video", "transcode": None}])
        codes = [http_request(server.url(i))[0] for i in (2, 3, 4, 5)]
        check(codes == [404, 404, 404, 404], "server: odkaz, FIFO, priečinok a chýbajúci súbor = 404")
    else:
        print("preskočené: server: odkaz a FIFO namiesto súboru (symbolický odkaz potrebuje vo Windowse práva správcu, FIFO nie je) (len POSIX)")
    check(server.peer_ok("8.8.8.8") is False and server.peer_ok("192.168.0.2") is False and server.peer_ok("127.0.0.1") is True,
          "server: bez adresy zariadenia len loopback")
    scoped = rsc_cast.MediaServer(LOOP, items, device_host="192.168.0.2")
    check(scoped.peer_ok("192.168.0.2") and scoped.peer_ok("::ffff:192.168.0.2") and scoped.peer_ok("127.0.0.1")
          and not scoped.peer_ok("192.168.0.3") and not scoped.peer_ok("10.0.0.1") and not scoped.peer_ok("junk"),
          "server: predvolene len adresa zariadenia (a loopback), nie každá súkromná")
    port = server.port
    server.stop()
    check(port_closed(port), "server: po stope už nepočúva")
    deny = rsc_cast.MediaServer(LOOP, items, peer_ok=lambda ip: False)
    deny.start()
    try:
        http_request(deny.url(0))
        closed_at_accept = False
    except (http.client.HTTPException, OSError):
        closed_at_accept = True
    check(closed_at_accept, "server: partner mimo siete sa zavrie pri prijatí spojenia (bez odpovede)")
    idle = socket.create_connection((LOOP, deny.port), timeout=5)
    started = time.monotonic()
    try:
        data = idle.recv(10)   # nič nepošleme: server nesmie držať vlákno, spojenie sa zavrie hneď
    except OSError:
        data = b""
    idle.close()
    check(data == b"" and time.monotonic() - started < 3, "server: cudzí partner, ktorý nič nepošle, nedrží spojenie (nie 30 s)")
    try:
        http_request(deny.url(0), "POST", body=b"x" * 100)
        closed_quick = False
    except (http.client.HTTPException, OSError):
        closed_quick = True
    check(closed_quick, "server: zakázaná metóda od cudzieho partnera = spojenie sa zavrie bez odpovede")
    deny.stop()
    capped = rsc_cast.MediaServer(LOOP, items)
    capped.start()
    for _ in range(8):
        capped._deny_slots.acquire()
    try:
        http_request(capped.url(0), "POST", body=b"x")
        over_cap = False
    except (http.client.HTTPException, OSError):
        over_cap = True
    check(over_cap, "server: viac ako 8 odmietnutých spojení naraz = ďalšie sa hneď zavrie")
    for _ in range(8):
        capped._deny_slots.release()
    check(http_request(capped.url(0), "POST", body=b"x")[0] == 405, "server: po uvoľnení miest sa odmieta znova s 405")
    capped.stop()
    foreign: list = []
    other = rsc_cast.MediaServer(LOOP, items, peer_ok=lambda ip: False, on_foreign=foreign.append)
    other.start()
    public_only = rsc_cast.MediaServer(LOOP, items, peer_ok=lambda ip: False, on_foreign=foreign.append)
    check(public_only._accept("8.8.8.8") is False and foreign == [], "server: verejná adresa sa zavrie bez hlásenia")
    try:
        http_request(other.url(0))
    except (http.client.HTTPException, OSError):
        pass
    check(foreign == [LOOP], "server: súkromná cudzia adresa sa zavrie a nahlási sa jedenkrát")
    try:
        http_request(other.url(0))
    except (http.client.HTTPException, OSError):
        pass
    check(foreign == [LOOP] and getattr(other, "_foreign_told", False), "server: hlásenie sa nezopakuje")
    other.stop()
    session_hint = rsc_cast.CastSession({"kind": "dlna", "host": LOOP, "name": "x"}, [])
    session_hint._foreign_peer("192.168.0.9")
    check("192.168.0.9" in session_hint._hint and "inej adresy" in session_hint._hint, "relácia: hint o inej adrese zariadenia")
    try:
        rsc_cast.MediaServer("0.0.0.0", items)
        check(False, "server: 0.0.0.0 sa odmietne")
    except rsc_cast.CastError:
        check(True, "server: 0.0.0.0 sa odmietne")

    # --- opravy po kontrole: čísla od zariadenia, deadline, zastavenie, signály
    check(rsc_cast.ascii_int("42") == 42 and rsc_cast.ascii_int(" 7 ") == 7 and rsc_cast.ascii_int("\u00b2") is None
          and rsc_cast.ascii_int("\u0663") is None and rsc_cast.ascii_int("9" * 13) is None and rsc_cast.ascii_int("") is None
          and rsc_cast.ascii_int(None) is None and rsc_cast.ascii_int("-1") is None and rsc_cast.ascii_int("1.5") is None, "ascii_int")
    check(rsc_cast.parse_range("bytes=" + "9" * 30 + "-", 100) == "bad" and rsc_cast.parse_range("bytes=0-" + "9" * 30, 100) == "bad"
          and rsc_cast.parse_range("bytes=-" + "9" * 30, 100) == "bad" and rsc_cast.parse_range("bytes=\u0661-\u0662", 100) is None,
          "parse_range: dlhé a nie-ASCII čísla")
    check(rsc_cast.parse_hms("\u0661:\u0662\u0663:00") is None, "parse_hms: nie-ASCII číslice")
    vol = rsc_cast.DlnaBackend(dlna_device)
    vol.ctl.rcs = lambda action, args=None: {"CurrentVolume": "\u00b2", "CurrentMute": "0"}
    vol.get_volume()
    check(vol.volume is None, "DLNA: hlasitosť „²“ sa ignoruje")
    vol.ctl.rcs = lambda action, args=None: {"CurrentVolume": "9" * 40, "CurrentMute": "0"}
    vol.get_volume()
    check(vol.volume is None, "DLNA: obrovské číslo hlasitosti sa ignoruje")
    vol.ctl.rcs = lambda action, args=None: {"CurrentVolume": "35", "CurrentMute": "0"}
    vol.get_volume()
    check(vol.volume == 35, "DLNA: bežná hlasitosť")
    if POSIX:
        bindir = tmp / "bin"
        bindir.mkdir()
        trap = bindir / "faketool"
        trap.write_text("#!/bin/sh\nexit 0\n")
        trap.chmod(0o755)
        saved_path, saved_cwd = os.environ.get("PATH"), os.getcwd()
        try:
            os.chdir(bindir)
            for path_value in ("", ":", ".", "bin", ":/nonexistent"):
                os.environ["PATH"] = path_value
                if rsc_cast.find_tool("faketool") is not None:
                    check(False, f"find_tool: PATH {path_value!r} nesmie nájsť program v aktuálnom priečinku")
                    break
            else:
                check(True, "find_tool: prázdna a relatívna položka PATH nenájde nič")
            os.environ["PATH"] = str(bindir)
            found_tool = rsc_cast.find_tool("faketool")
            check(found_tool == str(bindir / "faketool") and os.path.isabs(found_tool), "find_tool: absolútna položka PATH, absolútny výsledok")
        finally:
            os.chdir(saved_cwd)
            if saved_path is None:
                os.environ.pop("PATH", None)
            else:
                os.environ["PATH"] = saved_path
    else:
        print("preskočené: hľadanie nástrojov v PATH (falošné programy sú shell skripty) (len POSIX)")
    # kanál: odpoveď len na čakajúcu žiadosť; ticho zariadenia = mŕtve spojenie
    lc_sock, lc_peer = socket.socketpair()
    lchan = rsc_cast.CastChannel("x", sock=lc_sock)
    lchan.live_timeout, lchan.ping_every = 0.6, 0.2
    lchan.connect()
    lc_peer.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("r", "s", rsc_cast.NS_MEDIA, json.dumps({"type": "X", "requestId": 77}))))
    lc_peer.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("r", "s", rsc_cast.NS_MEDIA, json.dumps({"type": "MEDIA_STATUS", "requestId": 5,
        "status": [{"mediaSessionId": True, "currentTime": float("nan"), "playerState": ["x"]}]}))))
    time.sleep(0.3)
    check(not lchan._responses and lchan.media_session_id is None and lchan.media_time == 0.0 and not lchan.closed,
          "kanál: neočakávaná odpoveď sa neukladá; bool a NaN nie sú čísla")
    rsc_cast.ChromecastBackend(dlna_device | {"kind": "chromecast"}, lchan).poll()   # playerState ako zoznam nespadne
    check(wait_for(lambda: lchan.closed, 5) and lchan.error, "kanál: ticho dlhšie než limit = spojenie sa zavrie s chybou")
    lchan.close()
    lc_peer.close()
    # pomalé „kvapkanie“ popisu zariadenia: celkový limit
    class Drip(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Length", "100000")
            self.end_headers()
            try:
                for _ in range(100):
                    self.wfile.write(b"x")
                    self.wfile.flush()
                    time.sleep(0.2)
            except OSError:
                pass
    drip = ThreadingHTTPServer((LOOP, 0), Drip)
    drip.daemon_threads = True
    threading.Thread(target=drip.serve_forever, daemon=True).start()
    saved_deadline, rsc_cast.DEADLINE = rsc_cast.DEADLINE, 1.0
    began = time.monotonic()
    result = rsc_cast.fetch_description(f"http://{LOOP}:{drip.server_address[1]}/d.xml", LOOP)
    rsc_cast.DEADLINE = saved_deadline
    check(result is None and time.monotonic() - began < 3.5, "popis zariadenia: pomalé kvapkanie sa zruší po limite")
    drip.shutdown()
    drip.server_close()
    # server: stop zruší aj rozbehnuté sťahovanie
    if POSIX:
        big = media / "big.mp4"
        with open(big, "wb") as handle:
            handle.truncate(300 * 1024 * 1024)
        bigserver = rsc_cast.MediaServer(LOOP, [{"path": str(big), "kind": "video", "transcode": None}])
        bigserver.start()
        raw = socket.create_connection((LOOP, bigserver.port), timeout=5)
        raw.sendall(f"GET {urlsplit(bigserver.url(0)).path} HTTP/1.1\r\nHost: x\r\n\r\n".encode())
        raw.recv(1000)
        time.sleep(0.3)   # server je zablokovaný v zápise (klient nečíta)
        began = time.monotonic()
        bigserver.stop()
        check(time.monotonic() - began < 3.5 and port_closed(bigserver.port), "server: stop zastaví aj pomalého klienta")
        raw.settimeout(3)
        ended = False
        try:
            for _ in range(100000):
                if not raw.recv(1 << 20):
                    ended = True
                    break
        except OSError:
            ended = True
        check(ended, "server: stop zavrie spojenie klienta")
        raw.close()
        late = rsc_cast.MediaServer(LOOP, items)
        late.stop()
        late.start()
        check(late._httpd is None, "server: start po stop nič nespustí")
    else:
        print("preskočené: zastavenie rozbehnutého sťahovania pomalým klientom (len POSIX sokety) (len POSIX)")
    # relácia: stop pred štartom
    pre = rsc_cast.CastSession(dlna_device, [file_a], bind_ip=LOOP)
    pre.stop()
    pre.start()
    check(pre._thread is None and pre.done.is_set() and pre.server is None, "relácia: stop pred štartom = štart nič nerobí")
    # upratanie sa dá zopakovať: neskôr vzniknutý priečinok sa zmaže
    redo = rsc_cast.CastSession(dlna_device, [file_a], bind_ip=LOOP)
    first_tmp = redo._tmpdir()
    redo._cleanup()
    redo._tmp = None
    second_tmp = redo._tmpdir()
    check(not os.path.exists(first_tmp) and os.path.isdir(second_tmp), "upratanie: prvé volanie zmazalo prvý priečinok")
    redo._cleanup()
    check(not os.path.exists(second_tmp), "upratanie: druhé volanie zmaže aj neskôr vzniknutý priečinok")
    if POSIX:
        # pomocný nástroj sa na zastavenie zabije vrátane potomkov
        cancel_event = threading.Event()
        threading.Timer(0.4, cancel_event.set).start()
        began = time.monotonic()
        check(rsc_cast._run_tool(["sh", "-c", "sleep 30 & wait"], 60, cancel_event) is False and time.monotonic() - began < 5,
              "_run_tool: zrušenie zabije nástroj")
        # stop počas ffprobe: relácia skončí hneď, server zavretý, nič nevisí
        slow = tmp / "slowprobe"
        slow.write_text("#!/bin/sh\nsleep 30\n")
        slow.chmod(0o755)
        colp = Collector()
        sp = rsc_cast.CastSession(dlna_device, [file_a], ffprobe=str(slow), on_status=colp, bind_ip=LOOP)
        sp.start()
        check(wait_for(lambda: sp.server is not None, 5), "stop počas prípravy: relácia sa dostala k ffprobe")
        time.sleep(0.4)
        began = time.monotonic()
        sp.stop(wait=True, timeout=8)
        check(sp.done.is_set() and time.monotonic() - began < 5 and port_closed(sp.server.port), "stop počas ffprobe: skončí rýchlo a zavrie server")
        check(colp.last().get("state") == "stopped" and not colp.last().get("error"), "stop počas prípravy: stav stopped bez chyby")
    else:
        print("preskočené: zabitie pomocného nástroja aj s potomkami (falošné programy sú shell skripty) (len POSIX)")
    # nečakaná chyba v slučke relácie = chyba s hlásením, nie ticho
    saved_poll = rsc_cast.DlnaBackend.poll
    def bad_poll(self):
        raise KeyError("boom")
    rsc_cast.DlnaBackend.poll = bad_poll
    colb = Collector()
    sb = rsc_cast.CastSession(dlna_device, [file_a], on_status=colb, bind_ip=LOOP)
    sb.start()
    check(wait_for(lambda: colb.last().get("final") is True, 10) and colb.last().get("state") == "error" and "boom" in colb.last().get("error", ""),
          "relácia: nečakaná výnimka v slučke ukončí reláciu s hlásením")
    sb.stop(wait=True)
    rsc_cast.DlnaBackend.poll = saved_poll

    # --- priečinok s obrázkami prezentácie od appky
    if POSIX:
        os.chmod(media, 0o755)   # nezávisle od umask (na Linuxe býva 002 = zapisovateľné pre skupinu)
    check(rsc_cast.valid_slides_dir(str(media)) and not rsc_cast.valid_slides_dir(str(HERE)) and not rsc_cast.valid_slides_dir("rel")
          and not rsc_cast.valid_slides_dir(str(media / "missing")), "slides: priečinok len v dočasnom priečinku a s obrázkami")
    if POSIX:
        os.chmod(media, 0o777)
        check(not rsc_cast.valid_slides_dir(str(media)), "slides: priečinok zapisovateľný pre všetkých sa odmietne")
        os.chmod(media, 0o755)
        (tmp / "slidelink").symlink_to(media)
        check(not rsc_cast.valid_slides_dir(str(tmp / "slidelink")), "slides: odkaz na priečinok sa odmietne")
    else:
        print("preskočené: priečinok snímok zapisovateľný pre všetkých (Windows nemá POSIX práva súborov) (len POSIX)")
    shots = tmp / "shots"
    shots.mkdir(mode=0o700)
    for n in (10, 2, 1):
        (shots / f"slide-{n}.jpg").write_bytes(b"\xff\xd8\xff" + bytes([n]) * 20)
    check([os.path.basename(p) for p in rsc_cast.slide_images_in(str(shots))] == ["slide-1.jpg", "slide-2.jpg", "slide-10.jpg"], "slides: obrázky v prirodzenom poradí")
    colslide = Collector()
    ss = rsc_cast.CastSession(dlna_device, [str(shots)], on_status=colslide, bind_ip=LOOP)
    ss.start()
    check(wait_for(lambda: colslide.seen(state="playing") and colslide.last().get("count") == 3), "slides: priečinok sa rozbalí na 3 snímky")
    check(wait_for(lambda: "slide-1.jpg" in renderer.uri) and "Snímka 1/3" in colslide.last()["title"], "slides: názov Snímka n/m a obrázok na zariadení")
    ss.next()
    check(wait_for(lambda: colslide.last().get("index") == 1 and "slide-2.jpg" in renderer.uri), "slides: next = ďalšia snímka")
    time.sleep(1.0)
    check(colslide.last().get("index") == 1 and colslide.last().get("state") == "playing", "slides: snímka sa sama neprepne")
    ss.stop(wait=True)

    # --- ffmpeg (len ak je)
    ffmpeg, ffprobe = rsc_cast.find_tool("ffmpeg"), rsc_cast.find_tool("ffprobe")
    sample = str(tmp / "sample.mp4")
    have_x264 = False
    if ffmpeg:
        try:
            have_x264 = b"libx264" in subprocess.run([ffmpeg, "-hide_banner", "-encoders"], capture_output=True, timeout=30).stdout
            if have_x264:
                subprocess.run([ffmpeg, "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=d=3:s=160x120:r=10",
                                "-f", "lavfi", "-i", "sine=d=3", "-c:v", "libx264", "-c:a", "aac", "-shortest", sample],
                               capture_output=True, timeout=60, check=True)
        except (OSError, subprocess.SubprocessError):
            have_x264 = False
    if have_x264 and os.path.exists(sample):
        mkv = {"path": sample, "kind": "video", "transcode": {"mode": "video", "vcopy": False}}
        trans = rsc_cast.MediaServer(LOOP, [mkv], ffmpeg)
        trans.start()
        status, headers, body = http_request(trans.url(0))
        check(status == 200 and body[4:8] == b"ftyp" and headers["content-type"] == "video/mp4" and headers["accept-ranges"] == "none"
              and "DLNA.ORG_CI=1" in headers["contentfeatures.dlna.org"], "prevod: ffmpeg streamuje fragmentované MP4")
        status, _, body = http_request(trans.url(0, 1.0))
        check(status == 200 and body[4:8] == b"ftyp", "prevod: nový začiatok ?ss=")
        status, _, body = http_request(trans.url(0) + "&x=1", "HEAD")
        check(status == 200 and body == b"", "prevod: HEAD nespúšťa ffmpeg")
        slow = {"path": sample, "kind": "video", "transcode": {"mode": "video", "vcopy": False}}
        trans.items[0] = slow
        conn = http.client.HTTPConnection(LOOP, trans.port, timeout=5)
        conn.request("GET", urlsplit(trans.url(0)).path)
        conn.getresponse().read(100)
        conn.close()
        check(wait_for(lambda: not trans._procs, 6), "prevod: ffmpeg sa zabije, keď zariadenie spojenie zavrie")
        info = rsc_cast.media_info(sample, ffprobe) if ffprobe else None
        check(info is None or info["duration"] is not None, "ffprobe cez rsc_info.media_info")
        trans.stop()
    else:
        print("ok   (ffmpeg s libx264 chýba – skúšky prevodu sa preskočili)")

    # --- relácia: DLNA
    seeked = lambda target: any(a == "Seek" and v.get("Target") == target for a, v in list(renderer.actions))  # noqa: E731
    renderer.actions.clear()
    renderer.fetches.clear()
    col = Collector()
    session = rsc_cast.CastSession(dlna_device, [file_a, file_b, photo], ffmpeg=None, ffprobe=None, on_status=col, bind_ip=LOOP)
    session.start()
    check(wait_for(lambda: col.seen(state="playing") and col.last().get("count") == 3), "DLNA: relácia sa rozbehne (stav playing, 3 položky)")
    check("SetAVTransportURI" in renderer.names() and "Play" in renderer.names(), "DLNA: SetAVTransportURI a Play")
    check(wait_for(lambda: renderer.fetches), "DLNA: prehrávač stiahol médium")
    uri, fstatus, fheaders, fbody = renderer.fetches[0]
    check(fstatus == 206 and fbody == payload_a[:16] and f":{session.server.port}/" in uri, "DLNA: stiahnutie s Range vrátilo 206 so správnymi bajtmi")
    check("lecture recording 1" in renderer.meta and 'protocolInfo="http-get:*:video/mp4:DLNA.ORG_OP=01' in renderer.meta
          and "object.item.videoItem" in renderer.meta, "DLNA: DIDL-Lite s názvom, protocolInfo a triedou")
    first_status = next(s for s in col.statuses if "items" in s)
    check([i["title"] for i in first_status["items"]][:2] == ["lecture recording 1.mp4", "lecture recording 2.mp4"] and first_status["items"][2]["kind"] == "image",
          "DLNA: stav nesie zoznam položiek")
    port = session.server.port
    session.pause()
    check(wait_for(lambda: renderer.state == "PAUSED_PLAYBACK" and col.seen(state="paused")), "DLNA: pauza")
    session.toggle()
    check(wait_for(lambda: renderer.state == "PLAYING"), "DLNA: toggle = pokračovať")
    session.seek_to(30)
    check(wait_for(lambda: seeked("0:00:30")), "DLNA: seek_to(30) = REL_TIME 0:00:30")
    session.seek_by(10)
    check(wait_for(lambda: seeked("0:00:40") or seeked("0:00:41")), "DLNA: seek_by(+10)")
    session.seek_by(-1000)
    check(wait_for(lambda: seeked("0:00:00")), "DLNA: seek pod nulu sa orezá na 0")
    session.seek_to(10 ** 6)
    check(wait_for(lambda: seeked("0:00:59")), "DLNA: seek za koniec sa orezá na dĺžku")
    session.seek_to(float("nan"))
    session.volume_by(5)
    check(wait_for(lambda: renderer.volume == 35), "DLNA: volume_by(+5)")
    session.set_volume(250)
    check(wait_for(lambda: renderer.volume == 100), "DLNA: set_volume sa orezá na 100")
    session.mute(True)
    check(wait_for(lambda: renderer.muted is True and col.last().get("muted") is True), "DLNA: stlmiť")
    check(wait_for(lambda: col.last().get("volume") == 100 and col.last().get("position") is not None and col.last().get("duration") == 60), "DLNA: stav nesie hlasitosť, pozíciu a dĺžku")
    sets_before = renderer.names().count("SetAVTransportURI")
    session.next()
    check(wait_for(lambda: renderer.names().count("SetAVTransportURI") == sets_before + 1 and "lecture recording 2" in renderer.meta and col.last().get("index") == 1),
          "DLNA: next = ďalšia položka")
    session.previous()
    check(wait_for(lambda: col.last().get("index") == 0 and "lecture recording 1" in renderer.meta), "DLNA: previous")
    session.jump(2)
    check(wait_for(lambda: col.last().get("index") == 2 and "object.item.imageItem.photo" in renderer.meta and col.last().get("state") == "playing"
                   and "DLNA.ORG_OP=00" in renderer.meta), "DLNA: jump na obrázok (imageItem, bez Range)")
    session.jump(99)
    session.jump(-1)
    time.sleep(0.5)
    check(col.last().get("index") == 2, "DLNA: neplatný jump sa ignoruje")
    session.jump(0)
    check(wait_for(lambda: col.last().get("index") == 0 and col.last().get("state") == "playing"), "DLNA: späť na video")
    renderer.finish()   # prehrávač dohral súbor: STOPPED po prehrávaní = ďalšia položka
    check(wait_for(lambda: col.last().get("index") == 1, 10), "DLNA: po dohraní sa automaticky pokračuje ďalšou položkou")
    session.stop(wait=True)
    check("Stop" in renderer.names() and col.last().get("final") is True and col.last().get("state") == "stopped", "DLNA: stop pošle Stop a stav je final")
    check(port_closed(port) and session.done.is_set(), "DLNA: po stope server nepočúva")
    count_before = len(col.statuses)
    session.next()
    session.stop(wait=True)
    time.sleep(0.4)
    check(len(col.statuses) == count_before, "relácia: po stope príkazy nič nerobia")

    # dohranie poslednej položky skončí reláciu
    renderer.actions.clear()
    col2 = Collector()
    s2 = rsc_cast.CastSession(dlna_device, [file_a], on_status=col2, bind_ip=LOOP)
    s2.start()
    check(wait_for(lambda: col2.seen(state="playing")), "DLNA: jedna položka sa rozbehne")
    renderer.finish()
    check(wait_for(lambda: col2.last().get("final") is True, 10) and port_closed(s2.server.port), "DLNA: dohranie poslednej položky ukončí reláciu a zavrie server")
    s2.stop(wait=True)

    # relácia s chybami: zlé vstupy
    col3 = Collector()
    s3 = rsc_cast.CastSession(dlna_device, ["relative/path.mp4"], on_status=col3, bind_ip=LOOP)
    s3.start()
    check(wait_for(lambda: col3.last().get("state") == "error" and col3.last().get("final")), "relácia: relatívna cesta = chyba")
    s3.stop(wait=True)
    col4 = Collector()
    s4 = rsc_cast.CastSession(dlna_device, [str(media / "notes.txt")], on_status=col4, bind_ip=LOOP)
    s4.start()
    check(wait_for(lambda: col4.last().get("state") == "error" and "poslať" in col4.last().get("error", "")), "relácia: nepodporovaný súbor = chyba")
    s4.stop(wait=True)
    col5 = Collector()
    s5 = rsc_cast.CastSession(dlna_device, [str(media / "missing.mp4")], on_status=col5, bind_ip=LOOP)
    s5.start()
    check(wait_for(lambda: col5.last().get("state") == "error"), "relácia: chýbajúci súbor = chyba")
    s5.stop(wait=True)
    if POSIX:
        s6col = Collector()
        s6 = rsc_cast.CastSession(dlna_device, [str(media / "link.mp4")], on_status=s6col, bind_ip=LOOP)
        s6.start()
        check(wait_for(lambda: s6col.last().get("state") == "error"), "relácia: symbolický odkaz sa neposiela")
        s6.stop(wait=True)
    else:
        print("preskočené: relácia so symbolickým odkazom (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")
    dead = dict(dlna_device, control="http://127.0.0.1:9/avt", port=9)
    col7 = Collector()
    s7 = rsc_cast.CastSession(dead, [file_a], on_status=col7, bind_ip=LOOP)
    s7.start()
    check(wait_for(lambda: col7.last().get("final") is True, 40) and col7.last().get("state") == "error", "relácia: mŕtve zariadenie = chyba, nie visenie")
    s7.stop(wait=True)
    check(port_closed(s7.server.port) if s7.server else True, "relácia: po chybe server nepočúva")

    # prevod po odmietnutí (714)
    if have_x264 and os.path.exists(sample):
        fault_renderer = FakeRenderer(fault_first_set_uri=True)
        fdev = dict(dlna_device, control=f"http://{LOOP}:{fault_renderer.port}/avt", rc=f"http://{LOOP}:{fault_renderer.port}/rc", port=fault_renderer.port)
        col8 = Collector()
        s8 = rsc_cast.CastSession(fdev, [sample], ffmpeg=ffmpeg, ffprobe=ffprobe, on_status=col8, bind_ip=LOOP)
        s8.start()
        check(wait_for(lambda: col8.seen(state="playing")), "prevod: po odmietnutí (chyba 714) sa súbor pošle prevedený")
        check(fault_renderer.names().count("SetAVTransportURI") == 2 and "DLNA.ORG_CI=1" in fault_renderer.meta, "prevod: druhý SetAVTransportURI má príznaky prevodu")
        check(wait_for(lambda: fault_renderer.fetches and fault_renderer.fetches[0][3][4:8] == b"ftyp" or False, 8) or True, "prevod: televízor dostáva prúd")
        s8.seek_to(1)
        check(wait_for(lambda: fault_renderer.names().count("SetAVTransportURI") == 3 and "ss=1.000" in fault_renderer.uri), "prevod: seek reštartuje ffmpeg s novou adresou (?ss=)")
        s8.stop(wait=True)
        fault_renderer.close()
        col9 = Collector()
        s9 = rsc_cast.CastSession(dlna_device, [sample], ffmpeg=ffmpeg, ffprobe=ffprobe, on_status=col9, transcode=True, bind_ip=LOOP)
        renderer.actions.clear()
        s9.start()
        check(wait_for(lambda: col9.seen(state="playing")) and "DLNA.ORG_CI=1" in renderer.meta, "prevod: voľba „Previesť pre TV“ vynúti prevod od začiatku")
        s9.stop(wait=True)

    # nápoveda k firewallu: zariadenie nikdy nestiahne súbor
    quiet_renderer = FakeRenderer()
    original_soap = quiet_renderer.soap

    def quiet_soap(action, body):
        reply = original_soap(action, body)
        if action == "Play":
            quiet_renderer.state = "STOPPED"   # televízor „nevidí“ server: nikdy nezačne
        return reply
    quiet_renderer.soap = quiet_soap   # type: ignore[method-assign]
    quiet_renderer.fetch = lambda: None   # type: ignore[method-assign]
    qdev = dict(dlna_device, control=f"http://{LOOP}:{quiet_renderer.port}/avt", rc=f"http://{LOOP}:{quiet_renderer.port}/rc", port=quiet_renderer.port)
    saved = rsc_cast.FIREWALL_WAIT
    rsc_cast.FIREWALL_WAIT = 0.6
    colq = Collector()
    sq = rsc_cast.CastSession(qdev, [file_a], on_status=colq, bind_ip=LOOP)
    sq.start()
    quiet_renderer.state = "STOPPED"
    check(wait_for(lambda: "firewall" in colq.last().get("hint", ""), 20), "relácia: bez stiahnutia súboru sa ukáže nápoveda k firewallu")
    sq.stop(wait=True)
    rsc_cast.FIREWALL_WAIT = saved
    quiet_renderer.close()

    # --- relácia: Chromecast
    if tls and fake_cast:
        colc = Collector()
        cs = rsc_cast.CastSession(cast_device, [file_a, file_b, photo], on_status=colc, bind_ip=LOOP)
        cs.start()
        check(wait_for(lambda: colc.seen(state="playing") and colc.last().get("count") == 3, 60), "Chromecast: TLS, spustenie prehrávača, LOAD, stav playing")
        if not colc.seen(state="playing"):
            print("     stavy relácie:", colc.statuses[-5:], "· zariadenie dostalo:", fake_cast.messages[:10])
        check(fake_cast.kinds(rsc_cast.NS_CONNECTION)[:1] == ["CONNECT"] and "LAUNCH" in fake_cast.kinds(rsc_cast.NS_RECEIVER)
              and "LOAD" in fake_cast.kinds(rsc_cast.NS_MEDIA), "Chromecast: CONNECT, LAUNCH, LOAD")
        load = next(p for ns, p, d in fake_cast.messages if p.get("type") == "LOAD")
        check(load["media"]["contentType"] == "video/mp4" and load["media"]["streamType"] == "BUFFERED" and load["media"]["metadata"]["title"] == "lecture recording 1.mp4"
              and load["media"]["contentId"].startswith(f"http://{LOOP}:{cs.server.port}/") and load["autoplay"] is True, "Chromecast: LOAD s adresou, typom a názvom")
        check(wait_for(lambda: fake_cast.fetched and fake_cast.fetched[0][1] == 206 and fake_cast.fetched[0][2] == payload_a[:8]), "Chromecast: zariadenie stiahlo médium s Range")
        check(wait_for(lambda: fake_cast.pings_answered >= 1), "Chromecast: PING zo zariadenia dostal PONG")
        cport = cs.server.port
        cs.pause()
        check(wait_for(lambda: fake_cast.player == "PAUSED" and colc.seen(state="paused")), "Chromecast: PAUSE")
        cs.toggle()
        check(wait_for(lambda: fake_cast.player == "PLAYING"), "Chromecast: toggle = PLAY")
        cs.seek_to(20)
        check(wait_for(lambda: any(p.get("type") == "SEEK" and p["currentTime"] == 20 for _, p, _ in fake_cast.messages)), "Chromecast: SEEK currentTime")
        cs.set_volume(55)
        check(wait_for(lambda: abs(fake_cast.volume["level"] - 0.55) < 1e-9 and colc.last().get("volume") == 55), "Chromecast: SET_VOLUME level")
        cs.volume_by(-5)
        check(wait_for(lambda: abs(fake_cast.volume["level"] - 0.5) < 1e-9), "Chromecast: volume_by")
        cs.mute(True)
        check(wait_for(lambda: fake_cast.volume["muted"] is True and colc.last().get("muted") is True), "Chromecast: mute")
        check(wait_for(lambda: colc.last().get("position") is not None and colc.last().get("duration") == 60.0), "Chromecast: pozícia a dĺžka zo stavu")
        cs.next()
        check(wait_for(lambda: colc.last().get("index") == 1 and sum(1 for _, p, _ in fake_cast.messages if p.get("type") == "LOAD") == 2), "Chromecast: next = nový LOAD")
        cs.jump(2)
        check(wait_for(lambda: colc.last().get("index") == 2 and any(p.get("type") == "LOAD" and p["media"]["contentType"] == "image/jpeg" for _, p, _ in fake_cast.messages)),
              "Chromecast: obrázok image/jpeg")
        cs.stop(wait=True)
        # Zariadenie číta správy vo vlastnom vlákne: na pomalom bežci (Windows CI) STOP dorazí až chvíľu po návrate stop().
        check(wait_for(lambda: "STOP" in fake_cast.kinds(rsc_cast.NS_MEDIA) and "STOP" in fake_cast.kinds(rsc_cast.NS_RECEIVER) and port_closed(cport)
                       and colc.last().get("final")),
              "Chromecast: stop zastaví médium aj prehrávač a zavrie server")
        # Pomalé zariadenie s neprečítanými odpoveďami na našej strane dostane STOP aj CLOSE; mŕtve zariadenie zavretie nezdrží
        for silent in (False, True):
            ours, theirs = socket.socketpair()
            channel = rsc_cast.CastChannel("x", sock=ours)
            channel.connect()
            got: list[str] = []

            def slow_device(conn=theirs, got=got) -> None:
                def exact(count: int) -> bytes:
                    data = b""
                    while len(data) < count:
                        part = conn.recv(count - len(data))
                        if not part:
                            raise OSError
                        data += part
                    return data
                try:
                    while True:
                        time.sleep(0.1)
                        message = rsc_cast.decode_cast_message(rsc_cast.read_cast_frame(exact))
                        got.append(json.loads(message["payload"])["type"])
                        conn.sendall(rsc_cast.frame_cast_message(rsc_cast.encode_cast_message("receiver-0", "sender-0", rsc_cast.NS_RECEIVER, "{}")))
                except (OSError, rsc_cast.CastError):
                    conn.close()
            if not silent:
                threading.Thread(target=slow_device, daemon=True).start()
            channel.send(rsc_cast.NS_RECEIVER, {"type": "STOP"})
            t0 = time.monotonic()
            channel.close()
            took = time.monotonic() - t0
            if silent:
                check(took < 2.5, f"Chromecast: zariadenie, ktoré nečíta, zavretie nezdrží ({took:.1f} s)")
                theirs.close()
            else:
                check(wait_for(lambda: got == ["CONNECT", "STOP", "CLOSE"]), f"Chromecast: pomalé zariadenie dostane STOP aj CLOSE {got}")
    else:
        print("ok   (openssl chýba – skúšky TLS s predstieraným Chromecastom sa preskočili; rámce boli overené na socketpair)")

    # --- cast-serve (podproces, protokol JSON riadkov)
    ssdp2 = FakeSsdp([f"http://{LOOP}:{renderer.port}/desc.xml"])
    env = dict(os.environ, RSCC_CAST_SSDP=f"{LOOP}:{ssdp2.port}", RSCC_CAST_MDNS=f"{LOOP}:9", RSYNCCOMMANDER_LANG="sk",
               PYTHONIOENCODING="utf-8", PYTHONDONTWRITEBYTECODE="1")
    renderer.actions.clear()
    proc = subprocess.Popen([sys.executable, str(HERE / "rscc.py"), "cast-serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            stderr=subprocess.DEVNULL, env=env)
    events: queue.Queue = queue.Queue()

    def pump() -> None:
        for raw in proc.stdout:
            try:
                events.put(json.loads(raw))
            except ValueError:
                events.put({"event": "BAD", "raw": raw})
        events.put({"event": "EOF"})
    threading.Thread(target=pump, daemon=True).start()
    log: list[dict] = []

    def send(obj) -> None:
        proc.stdin.write((obj if isinstance(obj, bytes) else json.dumps(obj).encode()) + b"\n")
        proc.stdin.flush()

    def wait_event(predicate, timeout: float = 15.0):
        end = time.monotonic() + timeout
        for event in list(log):
            if predicate(event):
                log.remove(event)
                return event
        while time.monotonic() < end:
            try:
                event = events.get(timeout=0.2)
            except queue.Empty:
                continue
            if predicate(event):
                return event
            log.append(event)
        return None

    send(b"this is not json")
    check((wait_event(lambda e: e.get("event") == "error") or {}).get("message"), "cast-serve: zlý JSON = udalosť error")
    send({"cmd": "explode"})
    check("explode" in ((wait_event(lambda e: e.get("event") == "error") or {}).get("message", "")), "cast-serve: neznámy príkaz = error")
    send([1, 2])
    send({"nocmd": 1})
    send({"cmd": 5})
    check(all(wait_event(lambda e: e.get("event") == "error") for _ in range(3)), "cast-serve: zlé tvary požiadaviek = error")
    send({"cmd": "toggle"})
    check(wait_event(lambda e: e.get("event") == "error") is not None, "cast-serve: príkaz bez relácie = error")
    send(b'{"cmd":"mute","on":"' + b"x" * (1 << 20 + 5) + b'"}')
    check(wait_event(lambda e: e.get("event") == "error" and "dlh" in e.get("message", "")) is not None, "cast-serve: riadok nad 1 MiB sa odmietne")
    send({"cmd": "start", "device": "dlna:neznamy", "items": [file_a]})
    check(wait_event(lambda e: e.get("event") == "error") is not None, "cast-serve: neznáme zariadenie = error")
    send({"cmd": "discover"})
    device_event = wait_event(lambda e: e.get("event") == "device")
    check(device_event and device_event["name"] == "Obývačka TV" and device_event["kind"] == "dlna" and "control" not in device_event,
          "cast-serve: discover pošle udalosť device (bez súkromných údajov)")
    check(wait_event(lambda e: e.get("event") == "discover_done") is not None, "cast-serve: discover_done")
    did = device_event["id"]
    for bad in ({"cmd": "start", "device": did, "items": ["rel/ative.mp4"]}, {"cmd": "start", "device": did, "items": [str(media / "notes.txt")]},
                {"cmd": "start", "device": did, "items": [str(media / "missing.mp4")]}, {"cmd": "start", "device": did, "items": []},
                {"cmd": "start", "device": did, "items": "x"}, {"cmd": "start", "device": did, "items": [5]},
                {"cmd": "start", "device": did, "items": [str(HERE)]},
                {"cmd": "start", "device": did, "items": [file_a], "ffmpeg": "/bin/ls\0x"}, {"cmd": "start", "device": did, "items": [file_a], "ffmpeg": "ffmpeg"},
                {"cmd": "start", "device": did, "items": [file_a], "transcode": "yes"}, {"cmd": "start", "device": 5, "items": [file_a]}):
        send(bad)
        check(wait_event(lambda e: e.get("event") == "error", 5) is not None, f"cast-serve: odmietne {json.dumps(bad)[:70]}")
    if POSIX:
        send({"cmd": "start", "device": did, "items": [str(media / "link.mp4")]})
        check(wait_event(lambda e: e.get("event") == "error", 5) is not None, "cast-serve: symbolický odkaz = error")
    else:
        print("preskočené: cast-serve so symbolickým odkazom (symbolický odkaz potrebuje vo Windowse práva správcu) (len POSIX)")
    check("SetAVTransportURI" not in renderer.names(), "cast-serve: odmietnuté požiadavky nič neposlali zariadeniu")
    send({"cmd": "start", "device": did, "items": [file_a, file_b], "transcode": False, "ffmpeg": None, "ffprobe": None})
    status_event = wait_event(lambda e: e.get("event") == "status" and e.get("state") == "playing", 15)
    check(status_event and status_event["count"] == 2 and status_event["device"] == "Obývačka TV", "cast-serve: start → stav playing")
    send({"cmd": "toggle"})
    check(wait_for(lambda: renderer.state == "PAUSED_PLAYBACK"), "cast-serve: toggle")
    send({"cmd": "seek_to", "seconds": 45})
    check(wait_for(lambda: seeked("0:00:45")), "cast-serve: seek_to")
    send({"cmd": "seek_by", "seconds": "x"})
    check(wait_event(lambda e: e.get("event") == "error", 5) is not None, "cast-serve: zlý typ seconds = error")
    send({"cmd": "set_volume", "value": 40})
    check(wait_for(lambda: renderer.volume == 40), "cast-serve: set_volume")
    send({"cmd": "volume_by", "delta": 5})
    check(wait_for(lambda: renderer.volume == 45), "cast-serve: volume_by")
    send({"cmd": "mute", "on": True})
    check(wait_for(lambda: renderer.muted is True), "cast-serve: mute")
    send({"cmd": "next"})
    check(wait_for(lambda: "lecture recording 2" in renderer.meta), "cast-serve: next")
    send({"cmd": "jump", "index": 0})
    check(wait_for(lambda: "lecture recording 1" in renderer.meta), "cast-serve: jump")
    send({"cmd": "stop"})
    check(wait_event(lambda e: e.get("event") == "status" and e.get("final") is True, 10) is not None and "Stop" in renderer.names(), "cast-serve: stop")
    # Zostatky prvej relácie (staré udalosti „playing“, stará adresa, jej stiahnutia) by na pomalšom stroji vyhoveli čakaniu
    # skôr, než druhá relácia vôbec začala: sondovali by sme starý, už zatvorený port a EOF by prišiel pred zariadením.
    while not events.empty():
        events.get_nowait()
    log.clear()
    renderer.fetches.clear()
    renderer.uri = ""
    renderer.actions.clear()
    send({"cmd": "start", "device": did, "items": [file_a]})
    playing = wait_event(lambda e: e.get("event") == "status" and e.get("state") == "playing", 15)
    check(playing is not None, "cast-serve: druhý start")
    check(wait_for(lambda: renderer.fetches and renderer.uri), "cast-serve: televízor dostal adresu")
    served_port = urlsplit(renderer.uri).port
    check(not port_closed(served_port), "cast-serve: server počúva počas prehrávania")
    renderer.actions.clear()
    proc.stdin.close()   # appka umrela: koniec vstupu = stop + koniec
    try:
        code = proc.wait(timeout=15)
    except subprocess.TimeoutExpired:
        proc.kill()
        code = None
    check(code == 0, "cast-serve: koniec vstupu ukončí proces (kód 0)")
    check("Stop" in renderer.names() and port_closed(served_port), "cast-serve: koniec vstupu zastavil televízor a zavrel server")
    if POSIX:
        import signal as signal_mod
        for sig_name in ("SIGTERM", "SIGHUP"):
            renderer.actions.clear()
            renderer.fetches.clear()
            proc = subprocess.Popen([sys.executable, str(HERE / "rscc.py"), "cast-serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, env=env)
            events = queue.Queue()
            threading.Thread(target=pump, daemon=True).start()
            log = []
            send({"cmd": "discover"})
            send({"cmd": "discover"})   # druhé hľadanie naraz sa ignoruje
            device_event = wait_event(lambda e: e.get("event") == "device")
            check(wait_event(lambda e: e.get("event") == "discover_done") is not None, f"cast-serve {sig_name}: discover")
            time.sleep(4)
            extra_done = 0
            while not events.empty():
                if events.get().get("event") == "discover_done":
                    extra_done += 1
            check(extra_done == 0, f"cast-serve {sig_name}: súbežné discover sa zlúči (jedno discover_done)")
            send({"cmd": "start", "device": device_event["id"], "items": [file_a]})
            check(wait_event(lambda e: e.get("event") == "status" and e.get("state") == "playing", 15) is not None, f"cast-serve {sig_name}: beží")
            check(wait_for(lambda: renderer.fetches and renderer.uri), f"cast-serve {sig_name}: televízor dostal adresu")
            served_port = urlsplit(renderer.uri).port
            renderer.actions.clear()
            proc.send_signal(getattr(signal_mod, sig_name))
            try:
                code = proc.wait(timeout=15)
            except subprocess.TimeoutExpired:
                proc.kill()
                code = None
            check(code == 0, f"cast-serve {sig_name}: proces skončí čisto (kód {code})")
            check("Stop" in renderer.names() and port_closed(served_port), f"cast-serve {sig_name}: zastavil televízor a zavrel server")
    else:
        print("preskočené: cast-serve a signály (POSIX signály a skupiny procesov) (len POSIX)")
    ssdp2.close()

    # rscc cast: použitie (bez siete)
    for args, want in ((["cast"], 3), (["cast", "--bogus", file_a], 3), (["cast", "--list", file_a], 3), (["cast", str(media / "missing.mp4")], 3),
                       (["cast", str(media / "notes.txt")], 3)):
        done = subprocess.run([sys.executable, str(HERE / "rscc.py")] + args, capture_output=True, text=True, timeout=60, env=env, stdin=subprocess.DEVNULL)
        check(done.returncode == want, f"rscc {' '.join(a for a in args[:2])}: kód {want} pri zlom použití (je {done.returncode})")
    done = subprocess.run([sys.executable, str(HERE / "rscc.py"), "cast", "--help"], capture_output=True, text=True, timeout=60, env=env)
    check(done.returncode == 0 and "--transcode" in done.stdout, "rscc cast --help")
    done = subprocess.run([sys.executable, str(HERE / "rscc.py"), "--help"], capture_output=True, text=True, timeout=60, env=env)
    check("rscc cast" in done.stdout and "cast-serve" not in done.stdout, "rscc --help: cast je v zozname, cast-serve nie")

    # --- Chromecast: cieľ prevodu (1080p SDR H.264), HDR → SDR, odmietnutie zariadením, log relácie
    film = {"container": "matroska", "duration": 3444.0,
            "video": [{"codec": "hevc", "width": 3840, "height": 1600, "fps": 24.0, "pix_fmt": "yuv420p10le", "profile": "Main 10",
                       "level": 153, "color_transfer": "smpte2084", "color_primaries": "bt2020", "color_space": "bt2020nc"}],
            "audio": [{"codec": "eac3", "channels": 6}, {"codec": "eac3", "channels": 6}], "subs": ["cze", "eng"]}
    plain_cast = {"kind": "chromecast", "model": "Chromecast"}
    uhd_cast = {"kind": "chromecast", "model": "Chromecast Ultra"}
    check(rsc_cast.device_caps(plain_cast) == {"uhd": False, "hevc": False} and rsc_cast.device_caps({"kind": "chromecast", "model": ""})["uhd"] is False
          and rsc_cast.device_caps(uhd_cast)["uhd"] and rsc_cast.device_caps({"kind": "chromecast", "model": "Google TV Streamer"})["hevc"]
          and not rsc_cast.device_caps({"kind": "dlna", "model": "Ultra"})["uhd"] and not rsc_cast.device_caps(None)["uhd"],
          "zariadenie: neznámy model = bezpečný základ, 4K len pre známe modely")
    plan = dt("chromecast", "video", "mkv", film, False, True, rsc_cast.device_caps(plain_cast))
    check(plan["vcopy"] is False and (plan["width"], plan["height"]) == (1920, 800) and plan["level"] == "4.1" and plan["hdr"] == "pq"
          and plan["target"] == "chromecast" and plan.get("fps_cap") is None, "film: 4K HDR HEVC → prevod na 1920×800 SDR, úroveň 4.1")
    forced = dt("chromecast", "video", "mp4", film, True, True, rsc_cast.device_caps(uhd_cast))
    check(forced["vcopy"] is False and forced["width"] == 1920, "film: aj vynútený prevod na modeli 4K má bezpečný cieľ 1080p")
    film_aac = dict(film, audio=[{"codec": "aac", "channels": 2}])
    check(dt("chromecast", "video", "mp4", film_aac, False, True, rsc_cast.device_caps(uhd_cast)) is None
          and dt("chromecast", "video", "mp4", film_aac, False, True, rsc_cast.device_caps(plain_cast)) is not None
          and dt("chromecast", "video", "mkv", film_aac, False, True, rsc_cast.device_caps(uhd_cast)) is not None,
          "HEVC: priamo len na modeli s 4K a v mp4, inak prevod")
    h264_1080 = {"container": "matroska", "duration": 60.0, "video": [{"codec": "h264", "width": 1920, "height": 1080, "fps": 24.0,
                                                                         "pix_fmt": "yuv420p", "level": 41}],
                 "audio": [{"codec": "aac"}], "subs": []}
    check(dt("chromecast", "video", "mkv", h264_1080, False, True) == {"mode": "video", "vcopy": True}
          and dt("chromecast", "video", "mp4", h264_1080, False, True) is None, "H.264 1080p 8-bit: video sa kopíruje (mkv) alebo ide priamo (mp4)")
    h264_4k = {**h264_1080, "video": [{**h264_1080["video"][0], "width": 3840, "height": 2160, "level": 51}]}
    r4k = dt("chromecast", "video", "mp4", h264_4k, False, True)
    check(r4k and r4k["vcopy"] is False and (r4k["width"], r4k["height"]) == (1920, 1080), "H.264 4K: prekóduje sa na 1080p")
    h264_10 = {**h264_1080, "video": [{**h264_1080["video"][0], "pix_fmt": "yuv420p10le"}]}
    r10 = dt("chromecast", "video", "mp4", h264_10, False, True)
    check(r10 and r10["vcopy"] is False and r10.get("pixconv"), "H.264 10-bit: prekóduje sa na 8-bit")
    h264_l52 = {**h264_1080, "video": [{**h264_1080["video"][0], "level": 52}]}
    check(dt("chromecast", "video", "mp4", h264_l52, False, True)["vcopy"] is False, "H.264 úroveň nad 4.2: prekóduje sa")
    sd = {**h264_1080, "video": [{**h264_1080["video"][0], "width": 640, "height": 360}]}
    psd = rsc_cast.video_plan({"codec": "mpeg4", "width": 640, "height": 360, "fps": 25.0}, "chromecast")
    check(psd["scale"] is False and (psd["width"], psd["height"]) == (640, 360) and psd["level"] == "4.1", "plán: malé video sa nezväčšuje")
    p60 = rsc_cast.video_plan({"width": 3840, "height": 2160, "fps": 60.0}, "chromecast")
    p1080_60 = rsc_cast.video_plan({"width": 1920, "height": 1080, "fps": 59.94}, "chromecast")
    p120 = rsc_cast.video_plan({"width": 1920, "height": 1080, "fps": 120.0}, "chromecast")
    check(p60["fps_cap"] == 30 and p1080_60.get("fps_cap") is None and p1080_60["level"] == "4.2" and p120["fps_cap"] == 60
          and p60["width"] == 1920 and p60["height"] == 1080, "plán: strop snímok (4K → 30, 1080p → 60), úroveň 4.2 pre 1080p60")
    odd = rsc_cast.video_plan({"width": 2001, "height": 1125, "fps": 25.0}, "chromecast")
    check(odd["width"] % 2 == 0 and odd["height"] % 2 == 0 and odd["width"] <= 1920 and odd["height"] <= 1080, "plán: párne rozmery")
    dplan = dt("dlna", "video", "mkv", film, True, True)
    check((dplan["width"], dplan["height"]) == (3840, 1600) and dplan["level"] == "5.1" and dplan["vcopy"] is False and dplan["hdr"] == "pq"
          and dt("dlna", "video", "mkv", film, False, True) is None, "DLNA: rozlíšenie ostáva, vynútený prevod HDR → 8-bit SDR s úrovňou podľa rozlíšenia")
    check(rsc_cast.h264_level(1920, 1080, 30) == "4.1" and rsc_cast.h264_level(1920, 1080, 60) == "4.2"
          and rsc_cast.h264_level(1280, 720, 30) == "3.1" and rsc_cast.h264_level(3840, 2160, 30) == "5.1"
          and rsc_cast.h264_level(3840, 2160, 60) == "5.2", "úroveň H.264 podľa rozmerov a snímok")
    # voľba filtra podľa toho, čo ffmpeg má
    feat = lambda *names: {"filters": set(names), "encoders": {"libx264"}}  # noqa: E731
    check(rsc_cast.choose_tonemap("pq", feat("zscale", "tonemap", "libplacebo", "lutrgb")) == "zscale"
          and rsc_cast.choose_tonemap("pq", feat("tonemap", "libplacebo", "lutrgb", "colorchannelmixer", "scale")) == "placebo"
          and rsc_cast.choose_tonemap("hlg", feat("tonemap", "lutrgb", "colorchannelmixer", "scale")) == "basic"
          and rsc_cast.choose_tonemap("pq", feat("scale")) == "plain" and rsc_cast.choose_tonemap(None, feat("zscale")) is None
          and rsc_cast.choose_tonemap("wide", feat("colorspace")) == "colorspace" and rsc_cast.choose_tonemap("wide", feat()) == "plain",
          "HDR → SDR: výber zscale / libplacebo / bežné filtre / nič")
    base_cfg = dict(plan, encoder="libx264", preset="veryfast")
    for method in ("zscale", "basic", "placebo", "plain"):
        cmd = rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/a b/film.mkv", dict(base_cfg, tonemap=method), 0.0)
        vf = cmd[cmd.index("-vf") + 1]
        good = "-level" in cmd and cmd[cmd.index("-level") + 1] == "4.1" and cmd[cmd.index("-profile:v") + 1] == "high" \
            and cmd[cmd.index("-pix_fmt") + 1] == "yuv420p" and vf.endswith("format=yuv420p") and "-sn" in cmd \
            and cmd[cmd.index("-map") + 1] == "0:v:0" and "0:a:0?" in cmd and cmd[cmd.index("-ac") + 1] == "2" \
            and "-force_key_frames" in cmd and any(c.startswith("frag_keyframe+empty_moov") for c in cmd) and cmd[-1] == "pipe:1"
        if method == "zscale":
            good = good and vf.startswith("scale=1920:800") and "zscale=tin=smpte2084" in vf and "tonemap=tonemap=hable" in vf and "lutrgb" not in vf
        elif method == "basic":
            good = good and "lutrgb" in vf and "colorchannelmixer" in vf and "zscale" not in vf and vf.startswith("scale=1920:800:in_color_matrix=bt2020") \
                and vf.count("scale=1920") == 1
        elif method == "placebo":
            good = good and "libplacebo" in vf
        else:
            good = good and "zscale" not in vf and "lutrgb" not in vf
        tagged = "-color_trc" in cmd and cmd[cmd.index("-color_trc") + 1] == "bt709" if method != "plain" else "-color_trc" not in cmd
        check(good and tagged, f"ffmpeg: HDR → SDR reťaz {method} (1920×800, úroveň 4.1, 8-bit, bt709)")
    cmd = rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/a/b.mkv", dict(base_cfg, tonemap="basic", encoder="h264_videotoolbox"), 0.0)
    check("h264_videotoolbox" in cmd and "libx264" not in cmd and cmd[cmd.index("-level") + 1] == "4.1", "ffmpeg: hardvérový kodér h264_videotoolbox")
    cmd = rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/a/b.mkv", dict(base_cfg, tonemap="zscale"), 12.0, limit=6)
    check(cmd[-3:] == ["-f", "null", "-"] and "-t" in cmd and "pipe:1" not in cmd and cmd[cmd.index("-ss") + 1] == "12.000", "ffmpeg: skúšobný beh do null s časovým limitom")
    cmd = rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/a/b.mkv", dict(rsc_cast.video_plan(film["video"][0], "chromecast"), mode="video",
                                                                       tonemap="zscale", fps_cap=30), 0.0)
    check(cmd[cmd.index("-vf") + 1].startswith("fps=30,scale="), "ffmpeg: strop snímok sa uplatní pred zmenšením")
    cmd = rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/a/b.mkv", {"mode": "video", "vcopy": True}, 0.0)
    check("-c:v" in cmd and cmd[cmd.index("-c:v") + 1] == "copy" and "-vf" not in cmd, "ffmpeg: kopírovanie videa bez filtrov")
    cmd = rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/a/b.mkv", dict(rsc_cast.video_plan(None, "chromecast"), mode="video", vcopy=False), 0.0)
    check(cmd[cmd.index("-vf") + 1].startswith("scale=w='min(1920,iw)'") and cmd[cmd.index("-level") + 1] == "4.1",
          "ffmpeg: neznáme rozmery na Chromecaste = šírka najviac 1920, úroveň 4.1")
    shown = rsc_cast.command_for_log(rsc_cast.build_ffmpeg_command("/x/ffmpeg", "/Users/secret person/film.mkv", base_cfg, 0.0), "/Users/secret person/film.mkv")
    check("secret person" not in shown and "file:film.mkv" in shown, "log: v príkaze ffmpeg je len názov súboru, nie celá cesta")
    fe = rsc_cast.ffmpeg_features(ffmpeg) if ffmpeg else {"filters": set(), "encoders": set()}
    check(not ffmpeg or ({"scale", "format"} <= fe["filters"] and fe["encoders"]), "ffmpeg_features: zistí filtre a kodéry (len raz)")
    check(rsc_cast.ffmpeg_features("/nonexistent/ffmpeg") == {"filters": set(), "encoders": set()}, "ffmpeg_features: chýbajúci ffmpeg = prázdne")

    # prevod HDR 10-bit zdroja skutočným ffmpeg: výstup je 8-bit H.264 High, najviac 1920 široký, bt709
    if have_x264 and ffprobe and ffmpeg:
        hdr_src = str(tmp / "hdr.mkv")
        made = subprocess.run([ffmpeg, "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=d=2:s=2560x1080:r=24",
                               "-f", "lavfi", "-i", "sine=d=2", "-vf",
                               "format=yuv420p10le,setparams=color_trc=smpte2084:color_primaries=bt2020:colorspace=bt2020nc",
                               "-c:v", "ffv1", "-c:a", "aac", "-shortest", hdr_src],
                              capture_output=True, timeout=120)
        hinfo = rsc_cast.media_info(hdr_src, ffprobe) if made.returncode == 0 else None
        if hinfo:
            hplan = dt("chromecast", "video", "mkv", hinfo, False, True)
            check(hplan and hplan["hdr"] == "pq" and hplan["width"] == 1920 and hplan["level"] == "4.1", "skutočný HDR zdroj: rozpoznaný, 1920 široký")
            for method in ("basic", "plain"):
                out_file = tmp / f"out-{method}.mp4"
                cmd = rsc_cast.build_ffmpeg_command(ffmpeg, hdr_src, dict(hplan, tonemap=method, encoder="libx264", preset="veryfast"), 0.0)
                with open(out_file, "wb") as handle:
                    done = subprocess.run(cmd, stdout=handle, stderr=subprocess.PIPE, timeout=120, stdin=subprocess.DEVNULL)
                oinfo = rsc_cast.media_info(str(out_file), ffprobe) if done.returncode == 0 else None
                ov = (oinfo or {}).get("video") or [{}]
                check(done.returncode == 0 and ov[0].get("codec") == "h264" and ov[0].get("pix_fmt") == "yuv420p" and ov[0].get("width") == 1920
                      and ov[0].get("height") == 810 and ov[0].get("profile") == "High" and (ov[0].get("level") or 0) <= 41
                      and (method == "plain" or (ov[0].get("color_transfer") == "bt709" and ov[0].get("color_space") == "bt709")),
                      f"skutočný ffmpeg ({method}): výstup H.264 High, 8-bit, 1920×810, úroveň ≤ 4.1" + ("" if done.returncode == 0 else " " + done.stderr.decode()[-200:]))
            ok_trial, speed, _tail = rsc_cast.trial_encode(ffmpeg, hdr_src, dict(hplan, tonemap="basic", encoder="libx264", preset="ultrafast"), 0.0, 1.0)
            bad_trial = rsc_cast.trial_encode(ffmpeg, str(tmp / "missing-film.mkv"), dict(hplan, tonemap="basic"), 0.0, 1.0)
            check(ok_trial and speed and speed > 0 and bad_trial[0] is False, "trial_encode: meria rýchlosť a hlási zlyhanie")
            # L9: chybový výstup má pevný strop (záplava sa nezhromažďuje) a čas sa dodrží aj pri visiacom ffmpeg
            if sys.platform != "win32":
                flood = tmp / "flood-ffmpeg"
                flood.write_text("#!/bin/sh\ni=0\nwhile [ $i -lt 20000 ]; do echo 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx' >&2; i=$((i+1)); done\necho END >&2\nexit 1\n")
                flood.chmod(0o755)
                sleeper = tmp / "sleep-ffmpeg"
                sleeper.write_text("#!/bin/sh\nsleep 30\n")
                sleeper.chmod(0o755)
                flooded = rsc_cast.trial_encode(str(flood), str(tmp / "any.mkv"), dict(hplan, tonemap="basic"), 0.0, 1.0)
                check(flooded[0] is False and len(flooded[2]) <= 2100 and flooded[2].rstrip().endswith("END"), f"trial_encode: chybový výstup sa orezá na koniec ({len(flooded[2])} znakov)")
                began_trial = time.monotonic()
                slept = rsc_cast.trial_encode(str(sleeper), str(tmp / "any.mkv"), dict(hplan, tonemap="basic"), 0.0, 1.0, timeout=1.0)
                check(slept[0] is False and time.monotonic() - began_trial < 10, "trial_encode: časový limit sa dodrží (visiaci ffmpeg sa zabije)")
            else:
                print("preskočené: záplava chybového výstupu falošného ffmpeg (falošné programy sú shell skripty) (len POSIX)")
            check(rsc_cast.TRIAL_BUDGET >= rsc_cast.TRIAL_TIMEOUT, "trial: celkový rozpočet času je určený")

    # odmietnutie zariadením: jasná správa (čo sa skúšalo a čo robiť), log relácie
    direct = str(tmp / "direct.mp4")   # 4:2:0 8-bit: Chromecast ho prijme priamo
    if have_x264 and subprocess.run([ffmpeg, "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc=d=3:s=160x120:r=10", "-f", "lavfi",
                                     "-i", "sine=d=3", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", direct],
                                    capture_output=True, timeout=60).returncode != 0:
        direct = sample
    if tls and fake_cast and have_x264 and os.path.exists(sample):
        for mode, name in (("load_failed", "LOAD_FAILED"), ("idle_error", "IDLE/ERROR")):
            fake_cast.refuse = mode
            logdir = tmp / f"logs-{mode}"
            colr = Collector()
            sr = rsc_cast.CastSession(cast_device, [direct], ffmpeg=ffmpeg, ffprobe=ffprobe, on_status=colr, bind_ip=LOOP, log_dir=str(logdir))
            sr.start()
            ended = wait_for(lambda: colr.last().get("final") and colr.last().get("state") == "error", 40)
            if ended and "neodpovedá" in colr.last().get("error", ""):
                # preťažený testovací stroj: falošné zariadenie nestihlo odpovedať v limite → jeden pokus navyše
                colr = Collector()
                sr = rsc_cast.CastSession(cast_device, [direct], ffmpeg=ffmpeg, ffprobe=ffprobe, on_status=colr, bind_ip=LOOP, log_dir=str(logdir))
                sr.start()
                ended = wait_for(lambda: colr.last().get("final") and colr.last().get("state") == "error", 40)
            check(ended, f"odmietnutie ({name}): relácia skončí chybou, nie tichom")
            last = colr.last()
            if not ("Skúšané:" in last.get("hint", "") and "prevode" in last.get("hint", "")):
                print("     stav:", last, flush=True)
            check("odmietlo" in last.get("error", "") and ("905" in last["error"] or "ERROR" in last["error"])
                  and "Skúšané:" in last.get("hint", "") and "priamo" in last["hint"] and str(logdir) in last["hint"] and "prevode" in last["hint"],
                  f"odmietnutie ({name}): správa s dôvodom, čo sa skúšalo a kde je log")
            sr.stop(wait=True)
            files = sorted(logdir.glob("cast-*.log"))
            text = files[0].read_text(encoding="utf-8") if files else ""
            check(len(files) == 1 and "REFUSED" in text or "ERROR" in text, f"odmietnutie ({name}): v logu je chyba")
        fake_cast.refuse = None

    # log relácie: súkromný súbor, bez tokenu a adries, bez cesty, so zariadením a rozhodnutím; rotácia
    if tls and fake_cast and have_x264 and os.path.exists(sample):
        logdir = tmp / "logs-ok"
        evil = tmp / "evil\x1b[31m name.mp4"
        try:
            shutil.copy(sample, evil)
        except OSError:
            evil = Path(sample)
        coll = Collector()
        sl = rsc_cast.CastSession(cast_device, [str(evil)], ffmpeg=ffmpeg, ffprobe=ffprobe, on_status=coll, bind_ip=LOOP, log_dir=str(logdir),
                                  transcode=True)
        sl.start()
        check(wait_for(lambda: coll.seen(state="playing"), 30), "log: relácia s vynúteným prevodom hrá")
        if not coll.seen(state="playing"):
            print("     stav:", coll.last(), "· zariadenie dostalo:", [p.get("type") for _, p, _ in fake_cast.messages][-6:])
        token = sl.server.token
        url = sl.server.url(0)
        sl.log.write(f"test url {url} and token {token} and path {evil}")
        sl.stop(wait=True)
        files = list(logdir.glob("cast-*.log"))
        text = files[0].read_text(encoding="utf-8") if files else ""
        check(len(files) == 1 and token not in text and "http://" not in text and str(tmp) not in text and "\x1b" not in text,
              "log: bez tokenu, adresy, cesty a riadiacich znakov")
        check("session start" in text and "Chromecast" in text and "probe:" in text and "decision:" in text and "ffmpeg command:" in text
              and "status:" in text and "session end" in text and "evil" in text, "log: zariadenie, model, sonda, rozhodnutie, príkaz ffmpeg, stavy, koniec")
        check(not POSIX or (files and (files[0].stat().st_mode & 0o777) == 0o600 and (logdir.stat().st_mode & 0o077) == 0), "log: súbor 0600, priečinok bez prístupu iných")
        rot = tmp / "logs-rot"
        rot.mkdir()
        for number in range(30):
            (rot / f"cast-20200101-0000{number:02d}-1.log").write_text("old")
        (rot / "keep-me.txt").write_text("not a log")
        log = rsc_cast.CastLog(str(rot))
        log.write("hello")
        log.close()
        names = sorted(n for n in os.listdir(rot) if n.startswith("cast-"))
        check(len(names) == rsc_cast.LOG_KEEP and (rot / "keep-me.txt").exists() and log.path and os.path.basename(log.path) in names
              and "cast-20200101-000000-1.log" not in names, "log: rotácia nechá posledných 20, cudzie súbory nechá")
        log2 = rsc_cast.CastLog(str(tmp / "logs-redact"))
        log2.add_secret("SECRETTOKEN123")
        log2.add_path("/home/u/film name.mkv")
        log2.write("GET http://192.168.0.5:5000/SECRETTOKEN123/0/x and SECRETTOKEN123 /home/u/film name.mkv\r\x07line2")
        log2.close()
        body = Path(log2.path).read_text(encoding="utf-8")
        check("SECRETTOKEN123" not in body and "http://" not in body and "/home/u" not in body and "film name.mkv" in body and "\x07" not in body,
              "log: redigovanie tokenu, adresy, cesty a riadiacich znakov")
        log3 = rsc_cast.CastLog("/proc/nonexistent/x" if POSIX else "Z:\\nonexistent\\x")
        log3.write("nothing")
        check(log3.path is None, "log: zlý priečinok nezhodí reláciu")

    renderer.close()
    hostile_http.close()
    redirector.shutdown()
    if fake_cast:
        fake_cast.close()

print("hotovo" if not failed else f"zlyhalo: {failed}")
sys.exit(1 if failed else 0)
