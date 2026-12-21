"""Zariadenia v miestnej sieti a na kábli: klient TFTP a sériová konzola (nájdenie kábla, zistenie rýchlosti,
príkaz pre tio / picocom / minicom / screen / PuTTY). Spoločné pre okno Qt (rsync_commander.py) a dvojpanelové
rozhranie rscc (rscc_tui.py) – čistý Python bez Qt. To isté robia TFTP.swift a SerialConsole.swift na macOS.

Texty pre používateľa idú cez T(); okno aj rscc_tui si pri načítaní nastavia vlastný preklad (rsc_devices.T = …).
"""
from __future__ import annotations

import errno
import os
import re
import shlex
import shutil
import socket
import sys
import tempfile
import time
from pathlib import Path

ON_WINDOWS = sys.platform == "win32"


def T(text: str) -> str:  # noqa: N802 – nahradí ho volajúci svojím prekladom
    return text


class TFTPFailed(Exception):
    """TFTP prenos zlyhal; text je pre používateľa."""


class TFTP:
    """Klient TFTP (RFC 1350, octet) na nahranie firmvéru či konfigurácie do switcha, routera a pod. a na stiahnutie
    súboru z nich. Bez hesla a šifrovania – len pre miestnu sieť. To isté ako TFTP.swift na macOS."""
    BLOCK = 512
    RETRIES = 5
    TIMEOUT = 3.0
    SIZE_LIMIT = 2 * 1024 * 1024 * 1024

    @staticmethod
    def error_text(data: bytes) -> str:
        code = int.from_bytes(data[2:4], "big") if len(data) >= 4 else 0
        message = data[4:].split(b"\0")[0].decode("utf-8", "replace") if len(data) > 4 else ""
        known = {1: T("súbor sa nenašiel"), 2: T("prístup odmietnutý"), 3: T("zariadeniu došlo miesto"), 6: T("súbor už existuje")}
        return " – ".join(part for part in (known.get(code), message) if part)

    @staticmethod
    def local_name(remote: str) -> str | None:
        name = re.split(r"[/\\]", remote)[-1] if remote else ""
        return None if name in ("", ".", "..") else name

    class _Link:
        """UDP so zariadením: prvá odpoveď určí jeho port, pakety z iných adries a portov sa zahadzujú."""

        def __init__(self, host: str, port: int) -> None:
            try:
                family, _type, _proto, _name, address = socket.getaddrinfo(host, port, type=socket.SOCK_DGRAM)[0]
            except (OSError, UnicodeError):
                raise TFTPFailed(T("Adresa „%s“ sa nenašla.") % host) from None
            self.sock = socket.socket(family, socket.SOCK_DGRAM)
            self.sock.settimeout(TFTP.TIMEOUT)
            self.peer = address
            self.locked = False

        def close(self) -> None:
            self.sock.close()

        def send(self, data: bytes) -> None:
            self.sock.sendto(data, self.peer)

        def receive(self) -> bytes | None:
            while True:
                try:
                    data, sender = self.sock.recvfrom(65536)
                except (socket.timeout, OSError):
                    return None
                if not self.locked:
                    if sender[0] != self.peer[0]:
                        continue
                    self.peer, self.locked = sender, True
                elif sender[:2] != self.peer[:2]:
                    continue
                return data

    @staticmethod
    def _exchange(link, data: bytes, accept, cancelled) -> bytes:
        for _ in range(TFTP.RETRIES):
            if cancelled():
                raise TFTPFailed(T("Prenos bol zrušený."))
            link.send(data)
            while (reply := link.receive()) is not None:
                if reply[:2] == b"\x00\x05":
                    raise TFTPFailed(T("Zariadenie odmietlo prenos: %s") % TFTP.error_text(reply))
                if accept(reply):
                    return reply
        raise TFTPFailed(T("Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall."))

    @staticmethod
    def _request(opcode: int, name: str) -> bytes:
        return opcode.to_bytes(2, "big") + name.encode("utf-8") + b"\0octet\0"

    @staticmethod
    def _is(reply: bytes, opcode: int, block: int) -> bool:
        return len(reply) >= 4 and int.from_bytes(reply[:2], "big") == opcode and int.from_bytes(reply[2:4], "big") == block

    @staticmethod
    def put(path: str, host: str, port: int, remote: str, progress=lambda _d, _t: None, cancelled=lambda: False) -> None:
        try:
            total = os.path.getsize(path)
            handle = open(path, "rb")
        except OSError:
            raise TFTPFailed(T("Súbor sa nedá prečítať.")) from None
        if total > TFTP.SIZE_LIMIT:
            handle.close()
            raise TFTPFailed(T("Súbor je pre TFTP priveľký."))
        link = TFTP._Link(host, port)
        try:
            TFTP._exchange(link, TFTP._request(2, remote), lambda r: TFTP._is(r, 4, 0), cancelled)
            number, sent = 0, 0
            while True:
                chunk = handle.read(TFTP.BLOCK)
                number = (number + 1) & 0xFFFF
                TFTP._exchange(link, (3).to_bytes(2, "big") + number.to_bytes(2, "big") + chunk,
                               lambda r, n=number: TFTP._is(r, 4, n), cancelled)
                sent += len(chunk)
                progress(sent, total)
                if len(chunk) < TFTP.BLOCK:
                    return
        finally:
            handle.close()
            link.close()

    @staticmethod
    def get(remote: str, host: str, port: int, path: str, progress=lambda _d, _t: None, cancelled=lambda: False) -> None:
        """Stiahne súbor; cieľ vznikne až po úspešnom prenose."""
        link = TFTP._Link(host, port)
        # Náhodný názov vytvorený výhradne (O_EXCL): podstrčený odkaz s očakávaným menom by inak presmeroval zápis.
        try:
            descriptor, partial = tempfile.mkstemp(prefix=".tftp-", suffix=".part", dir=os.path.dirname(path) or ".")
        except OSError as error:
            link.close()
            raise TFTPFailed(T("Súbor sa nedá zapísať.") + f" ({error.strerror or error})") from None
        finished = False
        try:
            with os.fdopen(descriptor, "wb") as handle:
                expected, received = 1, 0
                reply = TFTP._exchange(link, TFTP._request(1, remote), lambda r: TFTP._is(r, 3, 1), cancelled)
                while True:
                    payload = reply[4:]
                    received += len(payload)
                    if received > TFTP.SIZE_LIMIT:
                        raise TFTPFailed(T("Súbor je pre TFTP priveľký."))
                    handle.write(payload)
                    progress(received, 0)
                    ack = (4).to_bytes(2, "big") + expected.to_bytes(2, "big")
                    if len(payload) < TFTP.BLOCK:
                        link.send(ack)
                        break
                    expected = (expected + 1) & 0xFFFF
                    reply = TFTP._exchange(link, ack, lambda r, n=expected: TFTP._is(r, 3, n), cancelled)
            os.replace(partial, path)
            finished = True
        except OSError as error:
            raise TFTPFailed(T("Súbor sa nedá zapísať.") + f" ({error.strerror or error})") from None
        finally:
            link.close()
            if not finished:
                try:
                    os.unlink(partial)
                except OSError:
                    pass


class SerialFailed(Exception):
    """Port sa nedá otvoriť; text je pre používateľa."""


class SerialConsole:
    """Sériová konzola switcha, routera a pod. cez USB konzolový kábel: nájde kábel, zistí rýchlosť linky (pošle Enter
    a hľadá čitateľnú odpoveď) a otvorí konzolu v externom programe – na Linuxe tio, picocom, minicom alebo screen
    v termináli, na Windowse PuTTY. To isté ako SerialConsole.swift na macOS (tam screen v Termináli)."""
    # 9600: Cisco, HP/Aruba, Juniper, väčšina switchov; 115200: MikroTik, Ubiquiti, routery s Linuxom.
    PROBE_ORDER = (9600, 115200, 38400, 19200, 57600)
    SPEEDS = (9600, 19200, 38400, 57600, 115200)
    CHIPS = {0x0403: "FTDI", 0x067B: "Prolific PL2303", 0x1A86: "WCH CH340", 0x10C4: "Silicon Labs CP210x",
             0x05A6: "Cisco USB Console", 0x0557: "ATEN", 0x2341: "Arduino"}
    # minicom až nakoniec: predvolene má zapnuté riadenie toku RTS/CTS, s ktorým konzolové káble často nič neukážu.
    LINUX_TOOLS = ("tio", "picocom", "screen", "minicom")
    MINIRC = "rsc"  # ~/.minirc.rsc: 8N1 bez riadenia toku, bez inicializácie modemu

    @staticmethod
    def describe(name: str, product: str | None, vendor_id: int | None) -> str:
        label = (product or "").strip() or SerialConsole.CHIPS.get(vendor_id or -1) or T("USB sériový port")
        return f"{label} – {name}"

    @staticmethod
    def ports() -> list[tuple[str, str]]:
        """[(cesta alebo COMx, názov)] káblov ku konzole."""
        return SerialConsole.windows_ports() if ON_WINDOWS else SerialConsole.linux_ports()

    @staticmethod
    def linux_ports(root: str = "/sys/class/tty", dev: str = "/dev") -> list[tuple[str, str]]:
        """USB sériové porty (ttyUSB*, ttyACM*); názov a výrobca z USB zariadenia v /sys."""
        found = []
        try:
            names = sorted(n for n in os.listdir(root) if re.fullmatch(r"tty(USB|ACM)\d+", n))
        except OSError:
            return []
        for name in names:
            product, vendor = None, None
            folder = os.path.realpath(os.path.join(root, name, "device"))
            for _ in range(6):  # rozhranie → USB zariadenie (má idVendor)
                if os.path.isfile(os.path.join(folder, "idVendor")):
                    try:
                        vendor = int(Path(folder, "idVendor").read_text().strip(), 16)
                        product = Path(folder, "product").read_text().strip() if os.path.isfile(os.path.join(folder, "product")) else None
                    except (OSError, ValueError):
                        pass
                    break
                folder = os.path.dirname(folder)
            found.append((os.path.join(dev, name), SerialConsole.describe(name, product, vendor)))
        return found

    @staticmethod
    def windows_ports() -> list[tuple[str, str]]:
        """COM porty zo zoznamu systému (bez Bluetooth); názov z ovládača zariadenia (FriendlyName)."""
        import winreg
        ports: list[str] = []
        try:
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r"HARDWARE\DEVICEMAP\SERIALCOMM") as key:
                index = 0
                while True:
                    try:
                        device, port, _kind = winreg.EnumValue(key, index)
                    except OSError:
                        break
                    index += 1
                    # Len skutočné „COMn“: názov ide ako argument do PuTTY a do CreateFileW.
                    if "bth" not in device.lower() and isinstance(port, str) and re.fullmatch(r"COM\d{1,3}", port, re.I):
                        ports.append(port)
        except OSError:
            return []
        names: dict[str, str] = {}

        def walk(path: str, depth: int) -> None:
            try:
                key = winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, path)
            except OSError:
                return
            with key:
                try:
                    with winreg.OpenKey(key, "Device Parameters") as params:
                        port = winreg.QueryValueEx(params, "PortName")[0]
                        friendly = winreg.QueryValueEx(key, "FriendlyName")[0]
                        if isinstance(port, str) and isinstance(friendly, str):
                            names[port.upper()] = re.sub(r"\s*\(COM\d+\)$", "", friendly)
                except OSError:
                    pass
                if depth:
                    index = 0
                    while True:
                        try:
                            child = winreg.EnumKey(key, index)
                        except OSError:
                            break
                        index += 1
                        walk(path + "\\" + child, depth - 1)
        for bus in ("USB", "FTDIBUS"):
            walk(r"SYSTEM\CurrentControlSet\Enum" + "\\" + bus, 2)
        return [(p, f"{names.get(p.upper()) or T('Sériový port')} – {p}")
                for p in sorted(ports, key=lambda p: int(re.sub(r"\D", "", p) or 0))]

    @staticmethod
    def probe(port: str, speed: int, wait: float = 0.7) -> bytes:
        """Otvorí port na danej rýchlosti (8N1, bez riadenia toku), pošle Enter a vráti, čo zariadenie odpovedalo."""
        if ON_WINDOWS:
            return SerialConsole._probe_windows(port, speed, wait)
        import termios
        try:
            fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        except OSError as error:
            if error.errno == errno.EBUSY:
                raise SerialFailed(T("Port používa iný program (napr. už otvorená konzola).")) from error
            if error.errno == errno.EACCES:
                raise SerialFailed(SerialConsole.access_hint(port)) from error
            raise SerialFailed(error.strerror or str(error)) from error
        try:
            try:
                attrs = termios.tcgetattr(fd)
                attrs[0] &= ~(termios.IGNBRK | termios.BRKINT | termios.PARMRK | termios.ISTRIP | termios.INLCR | termios.IGNCR
                              | termios.ICRNL | termios.IXON | termios.IXOFF | termios.IXANY)
                attrs[1] &= ~termios.OPOST
                attrs[2] &= ~(termios.CSIZE | termios.PARENB | termios.CSTOPB | getattr(termios, "CRTSCTS", 0))
                attrs[2] |= termios.CS8 | termios.CREAD | termios.CLOCAL
                attrs[3] &= ~(termios.ECHO | termios.ECHONL | termios.ICANON | termios.ISIG | termios.IEXTEN)
                attrs[4] = attrs[5] = getattr(termios, f"B{speed}")
                termios.tcsetattr(fd, termios.TCSANOW, attrs)
                termios.tcflush(fd, termios.TCIOFLUSH)
            except termios.error:
                pass
            os.write(fd, b"\r")
            data = b""
            end = time.monotonic() + wait
            import select
            while time.monotonic() < end and len(data) < 4096:
                ready, _w, _x = select.select([fd], [], [], 0.05)
                if ready:
                    try:
                        chunk = os.read(fd, 512)
                    except BlockingIOError:
                        continue
                    if not chunk:
                        break
                    data += chunk
            return data
        finally:
            os.close(fd)

    @staticmethod
    def _probe_windows(port: str, speed: int, wait: float) -> bytes:
        import ctypes
        from ctypes import wintypes
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.CreateFileW.restype = wintypes.HANDLE
        kernel.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p, wintypes.DWORD,
                                       wintypes.DWORD, wintypes.HANDLE]
        handle = kernel.CreateFileW("\\\\.\\" + port, 0xC0000000, 0, None, 3, 0, None)  # GENERIC_READ|WRITE, OPEN_EXISTING
        if handle in (None, wintypes.HANDLE(-1).value):
            code = ctypes.get_last_error()
            if code == 5:  # ERROR_ACCESS_DENIED: port má otvorený iný program
                raise SerialFailed(T("Port používa iný program (napr. už otvorená konzola)."))
            raise SerialFailed(ctypes.FormatError(code).strip())

        class DCB(ctypes.Structure):
            _fields_ = [("DCBlength", wintypes.DWORD), ("BaudRate", wintypes.DWORD), ("flags", wintypes.DWORD),
                        ("wReserved", wintypes.WORD), ("XonLim", wintypes.WORD), ("XoffLim", wintypes.WORD),
                        ("ByteSize", wintypes.BYTE), ("Parity", wintypes.BYTE), ("StopBits", wintypes.BYTE),
                        ("XonChar", ctypes.c_char), ("XoffChar", ctypes.c_char), ("ErrorChar", ctypes.c_char),
                        ("EofChar", ctypes.c_char), ("EvtChar", ctypes.c_char), ("wReserved1", wintypes.WORD)]

        class Timeouts(ctypes.Structure):
            _fields_ = [(name, wintypes.DWORD) for name in ("ReadInterval", "ReadMultiplier", "ReadConstant",
                                                            "WriteMultiplier", "WriteConstant")]
        try:
            dcb = DCB()
            dcb.DCBlength = ctypes.sizeof(DCB)
            kernel.GetCommState(handle, ctypes.byref(dcb))
            dcb.BaudRate, dcb.ByteSize, dcb.Parity, dcb.StopBits = speed, 8, 0, 0
            dcb.flags = 0x0001 | (1 << 4) | (1 << 12)  # fBinary, DTR a RTS zapnuté, bez riadenia toku
            if not kernel.SetCommState(handle, ctypes.byref(dcb)):
                raise SerialFailed(ctypes.FormatError(ctypes.get_last_error()).strip())
            timeouts = Timeouts(0xFFFFFFFF, 0, 0, 0, 500)  # čítanie hneď vráti, čo prišlo
            kernel.SetCommTimeouts(handle, ctypes.byref(timeouts))
            kernel.PurgeComm(handle, 0x000F)
            written = wintypes.DWORD()
            kernel.WriteFile(handle, b"\r", 1, ctypes.byref(written), None)
            data = b""
            buffer = ctypes.create_string_buffer(512)
            count = wintypes.DWORD()
            end = time.monotonic() + wait
            while time.monotonic() < end and len(data) < 4096:
                if kernel.ReadFile(handle, buffer, 512, ctypes.byref(count), None) and count.value:
                    data += buffer.raw[:count.value]
                else:
                    time.sleep(0.05)
            return data
        finally:
            kernel.CloseHandle(handle)

    @staticmethod
    def score(data: bytes) -> float:
        """0…1: podiel čitateľných znakov. Pri zlej rýchlosti prichádzajú nezmysly (vysoké bity, riadiace znaky)."""
        if len(data) < 3:
            return 0.0
        return sum(1 for b in data if 0x20 <= b <= 0x7E or b in (0x09, 0x0A, 0x0D, 0x1B)) / len(data)

    @staticmethod
    def preview(data: bytes) -> str:
        """Posledný neprázdny riadok odpovede (výzva ako „Switch>“ či „login:“)."""
        text = bytes(b for b in data if 0x20 <= b <= 0x7E or b in (0x0A, 0x0D)).decode("ascii")
        lines = [line.strip() for line in re.split(r"[\r\n]+", text) if line.strip()]
        return lines[-1][:40] if lines else ""

    @staticmethod
    def detect(port: str, cancelled=lambda: False, probe=None) -> tuple[int | None, str]:
        """(rýchlosť, na ktorej zariadenie odpovedá čitateľne – None = neodpovedalo, jeho výzva)."""
        probe = probe or (lambda p, s: SerialConsole.probe(p, s))
        best: tuple[int, float, bytes] | None = None
        for speed in SerialConsole.PROBE_ORDER:
            if cancelled():
                break
            data = probe(port, speed)
            value = SerialConsole.score(data)
            if value >= 0.9:
                return speed, SerialConsole.preview(data)
            if value > (best[1] if best else 0.6):
                best = (speed, value, data)
        return (best[0], SerialConsole.preview(best[2])) if best else (None, "")

    @staticmethod
    def access_hint(port: str) -> str:
        """Linux: port patrí skupine (dialout, uucp …), v ktorej používateľ nie je."""
        try:
            import grp
            group = grp.getgrgid(os.stat(port).st_gid).gr_name
        except (OSError, KeyError, ImportError):
            group = "dialout"
        return T("K portu nemáte prístup. Pridajte sa do skupiny %s a znova sa prihláste:\n\nsudo usermod -aG %s $USER") % (group, group)

    @staticmethod
    def putty() -> str | None:
        found = shutil.which("putty")
        if found:
            return found
        for base in (os.environ.get("ProgramFiles"), os.environ.get("ProgramFiles(x86)")):
            if base and os.path.isfile(os.path.join(base, "PuTTY", "putty.exe")):
                return os.path.join(base, "PuTTY", "putty.exe")
        return None

    @staticmethod
    def tool() -> str | None:
        """Program na konzolu: PuTTY na Windowse, inak prvý nainštalovaný z LINUX_TOOLS."""
        if ON_WINDOWS:
            return SerialConsole.putty()
        return next((t for t in SerialConsole.LINUX_TOOLS if shutil.which(t)), None)

    @staticmethod
    def tool_name(tool: str) -> str:
        """„tio“, „putty“ … z cesty k programu (aj s opačnými lomkami Windowsu)."""
        return os.path.splitext(re.split(r"[\\/]", tool)[-1])[0].lower()

    @staticmethod
    def command(tool: str, port: str, speed: int, log: str | None) -> list[str]:
        name = SerialConsole.tool_name(tool)
        if name == "putty":
            return [tool, "-serial", port, "-sercfg", f"{speed},8,n,1,N"] + (["-sessionlog", log] if log else [])
        if name == "tio":
            return [tool, "-b", str(speed), port] + (["--log", "--log-file", log] if log else [])
        if name == "picocom":
            return [tool, "-b", str(speed), port] + (["--logfile", log] if log else [])
        if name == "minicom":
            return [tool, "-o", "-D", port, "-b", str(speed)] + (["-C", log] if log else []) + [SerialConsole.MINIRC]
        command = [tool, port, str(speed)]
        return ["script", "-q", "-c", shlex.join(command), log] if log and shutil.which("script") else command

    @staticmethod
    def hint(tool: str) -> str:
        return {"tio": T("Koniec: Ctrl-T, potom Q. Break (napr. obnova hesla): Ctrl-T, potom B."),
                "picocom": T("Koniec: Ctrl-A, potom Ctrl-X. Break (napr. obnova hesla): Ctrl-A, potom Ctrl-\\."),
                "minicom": T("Koniec: Ctrl-A, potom X. Break (napr. obnova hesla): Ctrl-A, potom F."),
                "screen": T("Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B."),
                "putty": T("Break (napr. obnova hesla): pravý klik na titulok okna PuTTY → Special Command → Break.")
                }.get(SerialConsole.tool_name(tool), "")

    @staticmethod
    def free_log_path(folder: str, port: str) -> str:
        """Záznam relácie v priečinku; existujúci súbor sa neprepíše (…-2.log, …-3.log)."""
        base = os.path.join(folder, SerialConsole.log_name(port))
        path, number = base, 2
        while os.path.lexists(path):
            path = f"{base[:-4]}-{number}.log"
            number += 1
        return path

    @staticmethod
    def write_minirc(home: Path | None = None) -> None:
        """Nastavenie pre minicom (minicom … rsc): bez riadenia toku a bez reťazcov pre modem. Vlastný súbor sa neprepíše."""
        path = (home or Path.home()) / f".minirc.{SerialConsole.MINIRC}"
        if path.exists():
            return
        try:
            path.write_text("# Rsync Commander – sériová konzola (8N1, bez riadenia toku)\n"
                            "pu rtscts           No\npu xonxoff          No\npu minit\npu mreset\n", encoding="utf-8")
        except OSError:
            pass

    @staticmethod
    def log_name(port: str, when: float | None = None) -> str:
        device = re.sub(r"[^A-Za-z0-9._-]", "-", os.path.basename(port))
        return f"{T('konzola')}-{device}-{time.strftime('%Y-%m-%d-%H%M', time.localtime(when))}.log"


class EjectGroup:
    """Vysunutie disku so všetkými zväzkami toho istého fyzického disku (ako vo Finderi). Zoskupenie je čistá funkcia
    nad výpisom lsblk (Linux), vysunutie beží cez injektovaný `run` (udisksctl).
    To isté robí EjectGroup.swift na macOS. Nikdy sa nič nevynucuje."""
    REMOVABLE_MOUNTS = ("/media/", "/run/media/", "/mnt/")

    @staticmethod
    def _flag(value) -> bool:
        return value is True or str(value).strip().lower() in ("1", "true")

    @staticmethod
    def _device_path(node: dict) -> str:
        """Cesta zariadenia z lsblk (stĺpec PATH); bez nej /dev/mapper/NAME pre šifrované a LVM zväzky, inak /dev/NAME."""
        path = node.get("path")
        if path:
            return str(path)
        name = node.get("name", "")
        return ("/dev/mapper/" if node.get("type") in ("crypt", "lvm") or str(node.get("type", "")).startswith("lvm") else "/dev/") + name

    @staticmethod
    def _walk(node: dict, disk: str):
        """(cesta zariadenia, prípojný bod) všetkých pripojených potomkov disku (oddiely, LVM, šifrované zväzky)."""
        for mount in [m for m in (node.get("mountpoints") or [node.get("mountpoint")]) if m]:
            yield EjectGroup._device_path(node), mount
        for child in node.get("children") or []:
            yield from EjectGroup._walk(child, disk)

    @staticmethod
    def _mapped(node: dict) -> bool:
        """Je niektorý PRIPOJENÝ potomok uzla (alebo on sám) typu crypt/lvm? (odpojenie nechá mapovanie otvorené, vypnutie zlyhá)"""
        kind = str(node.get("type", ""))
        if (kind == "crypt" or kind.startswith("lvm")) and any(m for m in (node.get("mountpoints") or [node.get("mountpoint")])):
            return True
        return any(EjectGroup._mapped(c) for c in node.get("children") or [])

    @staticmethod
    def _title(mount: str) -> str:
        return os.path.basename(mount.rstrip("/")) or mount

    @staticmethod
    def linux_users(mounts: list, proc: str = "/proc", limit: float = 5.0) -> list:
        """Programy, ktoré majú na zväzkoch otvorený súbor alebo v nich pracujú (aktuálny priečinok), podľa /proc
        (len procesy, ktoré smie tento používateľ čítať; časový limit). Mená z /proc/PID/comm, bez opakovania."""
        import time
        roots = [m.rstrip("/") or "/" for m in mounts if m]
        def inside(target: str) -> bool:
            return any(target == r or target.startswith(r + "/") for r in roots)
        names: list = []
        deadline = time.monotonic() + limit
        try:
            pids = [e for e in os.listdir(proc) if e.isdigit()]
        except OSError:
            return names
        own = str(os.getpid())
        for pid in pids:
            if time.monotonic() > deadline:
                break
            base = os.path.join(proc, pid)
            links = []
            for name in ("cwd", "root"):
                links.append(os.path.join(base, name))
            try:
                links += [os.path.join(base, "fd", f) for f in os.listdir(os.path.join(base, "fd"))]
            except OSError:
                pass
            held = False
            for link in links:
                try:
                    if inside(os.readlink(link)):
                        held = True
                        break
                except OSError:
                    continue
            if not held:
                continue
            try:
                with open(os.path.join(base, "comm"), encoding="utf-8", errors="replace") as handle:
                    comm = handle.read().strip()
            except OSError:
                comm = ""
            label = "Rsync Commander" if pid == own else (comm or "PID " + pid)
            if label not in names:
                names.append(label)
        return names

    @staticmethod
    def busy_text(users: list, lead: str = "") -> str:
        """Text pre používateľa: disk sa nedá vysunúť, lebo sa s ním pracuje (a kto, ak sa to dá zistiť)."""
        shown = ", ".join(users[:5]) + (", …" if len(users) > 5 else "")
        return ((lead or T("Disk sa nedá vysunúť, lebo sa s ním práve pracuje.")) + "\n\n"
                + (T("Používa ho: %s") % shown if users else T("Niektorý program má na disku otvorený súbor alebo priečinok.")) + "\n\n"
                + T("Zatvorte, čo z disku máte otvorené, alebo ukončite tú aplikáciu, a skúste to znova."))

    @staticmethod
    def linux_group(lsblk_json: str, root: str) -> tuple[str, list[dict]]:
        """(fyzický disk, VŠETKY pripojené zväzky toho disku vrátane `root`) alebo ("", []). Skupina sa nevytvorí (= vysunie sa
        len jeden zväzok), ak disk nie je vymeniteľný/zasúvací, `root` na ňom nie je, alebo je ktorýkoľvek pripojený zväzok disku
        (aj vnorený – LUKS, LVM) mimo /media, /run/media, /mnt alebo je to systémový prípojný bod či swap: neznáme = bez skupiny."""
        import json
        try:
            devices = json.loads(lsblk_json).get("blockdevices") or []
        except (ValueError, AttributeError):
            return "", []
        for disk in devices:
            if disk.get("type", "disk") != "disk" or not (EjectGroup._flag(disk.get("rm")) or EjectGroup._flag(disk.get("hotplug"))):
                continue
            mounts = list(EjectGroup._walk(disk, disk.get("name", "")))
            if not any(m == root for _n, m in mounts):
                continue
            if not all(m.startswith(EjectGroup.REMOVABLE_MOUNTS) for _n, m in mounts) or EjectGroup._mapped(disk):
                return "", []
            seen: set[str] = set()
            unique = [{"mount": m, "device": n, "title": EjectGroup._title(m)} for n, m in mounts
                      if not (m in seen or seen.add(m))]
            return disk.get("name", ""), sorted(unique, key=lambda o: o["mount"])
        return "", []

    @staticmethod
    def linux_siblings(lsblk_json: str, root: str) -> tuple[str, list[dict]]:
        """(fyzický disk, ostatné pripojené zväzky toho disku) pre `root`; prázdny zoznam = nič sa nenavrhuje."""
        disk, volumes = EjectGroup.linux_group(lsblk_json, root)
        return disk, [v for v in volumes if v["mount"] != root]

    @staticmethod
    def _dev(device: str) -> str:
        return device if device.startswith("/dev/") else "/dev/" + device

    @staticmethod
    def same_group(confirmed_disk: str, confirmed: list[dict], disk: str, now: list[dict]) -> bool:
        """Je skupina zistená znova po potvrdení presne tá, ktorú používateľ potvrdil (disk, prípojné body, zariadenia)?"""
        key = lambda vs: sorted((v["mount"], v["device"]) for v in vs)  # noqa: E731
        return bool(confirmed) and confirmed_disk == disk and key(confirmed) == key(now)

    @staticmethod
    def linux_eject_all(volumes: list[dict], disk: str, run) -> tuple[list[str], str, list[str]]:
        """Odpojí všetky zväzky (`udisksctl unmount`, bez --force) a až keď sa to podarí všetkým, vypne disk
        (`udisksctl power-off`). Ak niektorý zväzok drží niečo používané, zväzky odpojené touto funkciou sa pripoja späť
        (`udisksctl mount`, v poradí odpojenia). `run(argv)` vráti (stav, text). Výsledok: (mená zväzkov, ktoré drží niečo
        používané, chyba vypnutia, mená zväzkov, ktoré sa nepodarilo pripojiť späť)."""
        busy: list[str] = []
        unmounted: list[dict] = []
        for v in volumes:
            status, _text = run(["udisksctl", "unmount", "-b", EjectGroup._dev(v["device"])])
            if status != 0:
                busy.append(v["title"])
            else:
                unmounted.append(v)
        if busy:
            not_back = [v["title"] for v in unmounted if run(["udisksctl", "mount", "-b", EjectGroup._dev(v["device"])])[0] != 0]
            return busy, "", not_back
        status, text = run(["udisksctl", "power-off", "-b", EjectGroup._dev(disk)])
        if status == 0:
            return [], "", []
        not_back = [v["title"] for v in unmounted if run(["udisksctl", "mount", "-b", EjectGroup._dev(v["device"])])[0] != 0]
        return [], (text or disk), not_back


class WindowsEject:
    """Vysunutie disku na Windowse ako „Bezpečne odstrániť hardvér“: čisté ctypes (Win32 + SetupAPI + cfgmgr32), bez PowerShellu
    a bez práv správcu. Windows vždy vysunie celé zariadenie, preto sa zoskupenie robí podľa čísla fyzického disku.
    Nikdy sa nič nevynucuje: ak disk niečo drží, Windows vysunutie zamietne a vráti dôvod (veto)."""
    DRIVE_REMOVABLE, DRIVE_REMOTE, DRIVE_CDROM = 2, 4, 5
    BUS_USB, BUS_VIRTUAL, BUS_SD, BUS_MMC = 7, 15, 12, 13
    FILE_DEVICE_DISK = 7
    IOCTL_STORAGE_GET_DEVICE_NUMBER = 0x002D1080
    IOCTL_STORAGE_QUERY_PROPERTY = 0x002D1400
    # PNP_VETO_TYPE z cfgmgr32.h
    VETO_UNKNOWN, VETO_LEGACY_DEVICE, VETO_PENDING_CLOSE, VETO_WINDOWS_APP, VETO_WINDOWS_SERVICE = 0, 1, 2, 3, 4
    VETO_OUTSTANDING_OPEN, VETO_DEVICE, VETO_DRIVER, VETO_ILLEGAL_DEVICE_REQUEST = 5, 6, 7, 8
    VETO_INSUFFICIENT_POWER, VETO_NON_DISABLEABLE, VETO_LEGACY_DRIVER, VETO_INSUFFICIENT_RIGHTS = 9, 10, 11, 12
    IN_USE_VETOES = (VETO_PENDING_CLOSE, VETO_WINDOWS_APP, VETO_WINDOWS_SERVICE, VETO_OUTSTANDING_OPEN)
    _api = None

    @classmethod
    def _load(cls):
        """Načíta Win32 funkcie s prototypmi (64-bitové handly); len na Windowse."""
        if cls._api is not None:
            return cls._api
        import ctypes
        from ctypes import wintypes
        if not hasattr(ctypes, "WinDLL"):
            raise OSError("not Windows")

        class GUID(ctypes.Structure):
            _fields_ = [("a", wintypes.DWORD), ("b", wintypes.WORD), ("c", wintypes.WORD), ("d", ctypes.c_ubyte * 8)]

        class InterfaceData(ctypes.Structure):
            _fields_ = [("size", wintypes.DWORD), ("guid", GUID), ("flags", wintypes.DWORD), ("reserved", ctypes.c_size_t)]

        class DevInfoData(ctypes.Structure):
            _fields_ = [("size", wintypes.DWORD), ("guid", GUID), ("devinst", wintypes.DWORD), ("reserved", ctypes.c_size_t)]

        class DeviceNumber(ctypes.Structure):
            _fields_ = [("type", wintypes.DWORD), ("number", wintypes.DWORD), ("partition", wintypes.DWORD)]

        k32 = ctypes.WinDLL("kernel32", use_last_error=True)
        setup = ctypes.WinDLL("setupapi", use_last_error=True)
        cfg = ctypes.WinDLL("cfgmgr32", use_last_error=True)
        vp = ctypes.c_void_p
        k32.CreateFileW.restype = vp
        k32.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, vp, wintypes.DWORD, wintypes.DWORD, vp]
        k32.CloseHandle.argtypes = [vp]
        k32.DeviceIoControl.restype = wintypes.BOOL
        k32.DeviceIoControl.argtypes = [vp, wintypes.DWORD, vp, wintypes.DWORD, vp, wintypes.DWORD, ctypes.POINTER(wintypes.DWORD), vp]
        k32.GetDriveTypeW.argtypes = [wintypes.LPCWSTR]
        k32.GetVolumeInformationW.restype = wintypes.BOOL
        k32.GetVolumeInformationW.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, wintypes.DWORD, vp, vp, vp, wintypes.LPWSTR, wintypes.DWORD]
        setup.SetupDiGetClassDevsW.restype = vp
        setup.SetupDiGetClassDevsW.argtypes = [ctypes.POINTER(GUID), wintypes.LPCWSTR, vp, wintypes.DWORD]
        setup.SetupDiEnumDeviceInterfaces.restype = wintypes.BOOL
        setup.SetupDiEnumDeviceInterfaces.argtypes = [vp, vp, ctypes.POINTER(GUID), wintypes.DWORD, ctypes.POINTER(InterfaceData)]
        setup.SetupDiGetDeviceInterfaceDetailW.restype = wintypes.BOOL
        setup.SetupDiGetDeviceInterfaceDetailW.argtypes = [vp, ctypes.POINTER(InterfaceData), vp, wintypes.DWORD,
                                                           ctypes.POINTER(wintypes.DWORD), ctypes.POINTER(DevInfoData)]
        setup.SetupDiDestroyDeviceInfoList.argtypes = [vp]
        cfg.CM_Get_Parent.argtypes = [ctypes.POINTER(wintypes.DWORD), wintypes.DWORD, wintypes.ULONG]
        cfg.CM_Request_Device_EjectW.argtypes = [wintypes.DWORD, ctypes.POINTER(ctypes.c_int), wintypes.LPWSTR, wintypes.ULONG, wintypes.ULONG]
        cls._api = dict(ctypes=ctypes, wintypes=wintypes, GUID=GUID, InterfaceData=InterfaceData, DevInfoData=DevInfoData,
                        DeviceNumber=DeviceNumber, k32=k32, setup=setup, cfg=cfg, invalid=ctypes.c_void_p(-1).value)
        return cls._api

    @classmethod
    def _open(cls, path: str):
        """Handle bez prístupových práv (len na dotazy), alebo None."""
        a = cls._load()
        handle = a["k32"].CreateFileW(path, 0, 3, None, 3, 0, None)  # share R|W, OPEN_EXISTING
        return None if handle in (None, a["invalid"]) else handle

    @classmethod
    def _ioctl(cls, handle, code: int, inbuf, size: int):
        """Zavolá DeviceIoControl; vráti bajty výstupu, alebo None pri chybe."""
        a = cls._load()
        ct = a["ctypes"]
        out = ct.create_string_buffer(size)
        returned = a["wintypes"].DWORD(0)
        inp, inlen = (ct.byref(inbuf), ct.sizeof(inbuf)) if inbuf is not None else (None, 0)
        if not a["k32"].DeviceIoControl(handle, code, inp, inlen, out, size, ct.byref(returned), None):
            return None
        return out.raw[:returned.value]

    @classmethod
    def _device_number(cls, handle):
        """Číslo fyzického disku zväzku/rozhrania disku, alebo None (zväzok na viacerých diskoch, nie disk)."""
        import struct
        raw = cls._ioctl(handle, cls.IOCTL_STORAGE_GET_DEVICE_NUMBER, None, 12)
        if not raw or len(raw) < 12:
            return None
        kind, number, _partition = struct.unpack("<III", raw[:12])
        return number if kind == cls.FILE_DEVICE_DISK else None

    @classmethod
    def _bus_type(cls, handle):
        """BusType zo STORAGE_DEVICE_DESCRIPTOR (USB 7, SD 12, MMC 13, virtuálny 15), alebo None."""
        import struct
        a = cls._load()
        ct = a["ctypes"]
        query = ct.create_string_buffer(struct.pack("<II", 0, 0) + b"\0\0\0\0")  # StorageDeviceProperty, PropertyStandardQuery
        out = ct.create_string_buffer(1024)
        returned = a["wintypes"].DWORD(0)
        if not a["k32"].DeviceIoControl(handle, cls.IOCTL_STORAGE_QUERY_PROPERTY, query, ct.sizeof(query), out, 1024,
                                        ct.byref(returned), None) or returned.value < 32:
            return None
        return struct.unpack_from("<I", out.raw, 28)[0]

    @classmethod
    def volumes(cls) -> list[dict]:
        """[{"letter": "E", "label": …, "disk": číslo disku alebo None, "removable": bool, "virtual": bool}] pre každé pripravené písmeno.
        Systémový disk (aj iné zväzky na jeho fyzickom disku), sieťové a optické jednotky nie sú nikdy vymeniteľné."""
        import os
        a = cls._load()
        ct = a["ctypes"]
        mask = a["k32"].GetLogicalDrives()
        system = os.environ.get("SystemDrive", "C:")[:1].upper()
        found: list[dict] = []
        for index in range(26):
            if not mask & (1 << index):
                continue
            letter = chr(ord("A") + index)
            root = f"{letter}:\\"
            drive_type = a["k32"].GetDriveTypeW(root)
            label = ct.create_unicode_buffer(261)
            if not a["k32"].GetVolumeInformationW(root, label, 261, None, None, None, None, 0):
                continue  # nepripravené (prázdna čítačka)
            disk, bus = None, None
            handle = cls._open(f"\\\\.\\{letter}:")
            if handle is not None:
                try:
                    disk = cls._device_number(handle)
                    bus = cls._bus_type(handle)
                finally:
                    a["k32"].CloseHandle(handle)
            virtual = bus == cls.BUS_VIRTUAL
            # Pripojený VHD/ISO sa cez CM_Request_Device_Eject vysunúť nedá (skúšané vo VM: vždy IllegalDeviceRequest), preto sa neponúka.
            removable = (drive_type == cls.DRIVE_REMOVABLE or bus in (cls.BUS_USB, cls.BUS_SD, cls.BUS_MMC)) and not virtual \
                and drive_type not in (cls.DRIVE_REMOTE, cls.DRIVE_CDROM) and letter != system
            found.append({"letter": letter, "label": label.value, "disk": disk, "removable": removable, "virtual": virtual})
        system_disk = next((v["disk"] for v in found if v["letter"] == system), None)
        if system_disk is not None:
            for v in found:
                if v["disk"] == system_disk:
                    v["removable"] = False
        return found

    @staticmethod
    def group(volumes: list[dict], letter: str) -> tuple[int | None, list[dict]]:
        """Čistá funkcia: (číslo disku, VŠETKY zväzky s písmenom na tom disku vrátane kliknutého, podľa písmena). Ak kliknuté písmeno
        nie je vymeniteľné alebo jeho disk nie je známy, je to (None, [len kliknutý]); neznáme písmeno = (None, [])."""
        letter = letter[:1].upper()
        mine = next((v for v in volumes if str(v.get("letter", "")).upper() == letter), None)
        if mine is None:
            return None, []
        if not mine.get("removable") or mine.get("disk") is None:
            return None, [mine]
        same = [v for v in volumes if v.get("disk") == mine["disk"]]
        return mine["disk"], sorted(same, key=lambda v: str(v["letter"]).upper())

    @classmethod
    def _disk_devinst(cls, number: int):
        """DevInst fyzického disku s daným číslom (cez rozhrania GUID_DEVINTERFACE_DISK), alebo None."""
        a = cls._load()
        ct, wt = a["ctypes"], a["wintypes"]
        guid = a["GUID"](0x53F56307, 0xB6BF, 0x11D0, (ct.c_ubyte * 8)(0x94, 0xF2, 0x00, 0xA0, 0xC9, 0x1E, 0xFB, 0x8B))
        info = a["setup"].SetupDiGetClassDevsW(ct.byref(guid), None, None, 0x2 | 0x10)  # PRESENT | DEVICEINTERFACE
        if info in (None, a["invalid"]):
            return None
        try:
            index = 0
            while True:
                data = a["InterfaceData"]()
                data.size = ct.sizeof(data)
                if not a["setup"].SetupDiEnumDeviceInterfaces(info, None, ct.byref(guid), index, ct.byref(data)):
                    return None
                index += 1
                need = wt.DWORD(0)
                a["setup"].SetupDiGetDeviceInterfaceDetailW(info, ct.byref(data), None, 0, ct.byref(need), None)
                if need.value < 8:
                    continue
                buffer = ct.create_string_buffer(need.value)
                ct.c_uint32.from_buffer(buffer).value = 8 if ct.sizeof(ct.c_void_p) == 8 else 6  # cbSize
                devinfo = a["DevInfoData"]()
                devinfo.size = ct.sizeof(devinfo)
                if not a["setup"].SetupDiGetDeviceInterfaceDetailW(info, ct.byref(data), buffer, need.value, None, ct.byref(devinfo)):
                    continue
                path = ct.wstring_at(ct.addressof(buffer) + 4)
                handle = cls._open(path)
                if handle is None:
                    continue
                try:
                    if cls._device_number(handle) == number:
                        return devinfo.devinst
                finally:
                    a["k32"].CloseHandle(handle)
        finally:
            a["setup"].SetupDiDestroyDeviceInfoList(info)

    @classmethod
    def eject(cls, disk_number: int) -> tuple[bool, int, str]:
        """Požiada Windows o vysunutie zariadenia, na ktorom je disk (ako „Bezpečne odstrániť hardvér“): CM_Request_Device_Eject na
        rodičovi disku, najviac 3 pokusy po 0,5 s, kým ho niečo zamieta. Nikdy sa nič nevynucuje.
        Vráti (podarilo sa, druh veta PNP_VETO_TYPE, meno veta – napr. aplikácia alebo služba)."""
        a = cls._load()
        ct = a["ctypes"]
        devinst = cls._disk_devinst(disk_number)
        if devinst is None:
            return False, cls.VETO_UNKNOWN, ""
        parent = a["wintypes"].DWORD(0)
        if a["cfg"].CM_Get_Parent(ct.byref(parent), devinst, 0) != 0:
            return False, cls.VETO_UNKNOWN, ""
        # Rodič disku = zariadenie, ktoré vysúva „Bezpečne odstrániť hardvér“ (USB). Pri pripojenom VHD/ISO ho Windows zamietne (neplatná požiadavka).
        veto, name = ct.c_int(0), ct.create_unicode_buffer(260)
        last = (False, cls.VETO_UNKNOWN, "")
        for candidate in (parent.value,):
            for attempt in range(3):
                veto.value, name.value = 0, ""
                result = a["cfg"].CM_Request_Device_EjectW(candidate, ct.byref(veto), name, 260, 0)
                if result == 0:
                    return True, 0, ""
                mine = (False, veto.value, name.value)
                if veto.value in (0, cls.VETO_ILLEGAL_DEVICE_REQUEST, cls.VETO_NON_DISABLEABLE):
                    last = mine if last[1] in (0, cls.VETO_ILLEGAL_DEVICE_REQUEST) else last
                    break  # toto zariadenie sa vysunúť nedá; skúsi sa ďalšie
                if attempt == 2:
                    return mine
                time.sleep(0.5)
        return last

    @classmethod
    def veto_reason(cls, veto_type: int, name: str = "") -> str:
        """Dôvod zamietnutia vysunutia ako veta pre používateľa (preložená)."""
        if veto_type in (cls.VETO_PENDING_CLOSE, cls.VETO_OUTSTANDING_OPEN):
            return T("Niektorý program má na disku otvorený súbor alebo priečinok.")
        if veto_type in (cls.VETO_WINDOWS_APP, cls.VETO_WINDOWS_SERVICE) and name:
            return T("Používa ho: %s") % (name.replace("/", "\\").rsplit("\\", 1)[-1] or name)
        if veto_type in (cls.VETO_WINDOWS_APP, cls.VETO_WINDOWS_SERVICE):
            return T("Niektorý program má na disku otvorený súbor alebo priečinok.")
        return T("Windows tento disk teraz nedovolí vysunúť.")
