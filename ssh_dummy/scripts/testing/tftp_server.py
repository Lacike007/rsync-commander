#!/usr/bin/env python3
"""Malý TFTP server (RFC 1350, octet) len na skúšky: python3 tftp_server.py <priečinok> → vypíše port.
Počúva na 127.0.0.1, obslúži požiadavky po jednej a skončí po 60 s nečinnosti. Nie na skutočné použitie."""
from __future__ import annotations

import os
import socket
import struct
import sys

root = os.path.realpath(sys.argv[1])
server = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
server.bind(("127.0.0.1", 0))
server.settimeout(60)
print(server.getsockname()[1], flush=True)


def path_for(name: str) -> str | None:
    full = os.path.realpath(os.path.join(root, os.path.basename(name)))
    return full if full.startswith(root + os.sep) else None


def send_until_ack(sock, packet, peer, block):
    for _ in range(5):
        sock.sendto(packet, peer)
        try:
            while True:
                data, who = sock.recvfrom(65536)
                if who == peer and data[:2] == b"\x00\x04" and struct.unpack("!H", data[2:4])[0] == block:
                    return True
        except socket.timeout:
            continue
    return False


while True:
    try:
        request, peer = server.recvfrom(65536)
    except socket.timeout:
        break
    opcode = struct.unpack("!H", request[:2])[0]
    name = request[2:].split(b"\0")[0].decode("utf-8", "replace")
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", 0))
    sock.settimeout(2)
    path = path_for(name)
    if path is None:
        sock.sendto(struct.pack("!HH", 5, 2) + b"bad name\0", peer)
    elif opcode == 1:
        if not os.path.isfile(path):
            sock.sendto(struct.pack("!HH", 5, 1) + b"File not found\0", peer)
        else:
            with open(path, "rb") as handle:
                block = 1
                while True:
                    chunk = handle.read(512)
                    if not send_until_ack(sock, struct.pack("!HH", 3, block & 0xFFFF) + chunk, peer, block & 0xFFFF):
                        break
                    if len(chunk) < 512:
                        break
                    block += 1
    elif opcode == 2:
        with open(path, "wb") as handle:
            sock.sendto(struct.pack("!HH", 4, 0), peer)
            expected = 1
            while True:
                try:
                    data, who = sock.recvfrom(65536)
                except socket.timeout:
                    break
                if who != peer or data[:2] != b"\x00\x03":
                    continue
                block = struct.unpack("!H", data[2:4])[0]
                if block == expected & 0xFFFF:
                    handle.write(data[4:])
                    expected += 1
                sock.sendto(struct.pack("!HH", 4, block), peer)
                if block == (expected - 1) & 0xFFFF and len(data) - 4 < 512:
                    break
    sock.close()
