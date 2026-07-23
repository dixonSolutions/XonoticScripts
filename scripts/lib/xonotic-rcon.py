#!/usr/bin/env python3
"""Minimal DarkPlaces/Xonotic RCON client (no external deps).

Supports:
  type 0 — insecure:  \\xff*4 rcon <pass> <cmd>
  type 1 — secure time HMAC-MD4 (default in many Xonotic builds)

Used by xonotic-cheats.sh for terminal-only injection (no window focus).
"""
from __future__ import annotations

import argparse
import hmac
import socket
import struct
import sys
import time


def md4(data: bytes) -> bytes:
    """RFC 1320 MD4 (needed for DP srcon; OpenSSL often lacks MD4)."""
    data = bytearray(data)
    orig_len_bits = len(data) * 8
    data.append(0x80)
    while (len(data) % 64) != 56:
        data.append(0)
    data += struct.pack("<Q", orig_len_bits)

    a, b, c, d = 0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476

    def f(x, y, z):
        return (x & y) | (~x & z)

    def g(x, y, z):
        return (x & y) | (x & z) | (y & z)

    def h(x, y, z):
        return x ^ y ^ z

    def lrot(x, n):
        return ((x << n) | (x >> (32 - n))) & 0xFFFFFFFF

    for i in range(0, len(data), 64):
        x = list(struct.unpack("<16I", data[i : i + 64]))
        aa, bb, cc, dd = a, b, c, d
        s1 = [3, 7, 11, 19] * 4
        for j in range(16):
            a = lrot((a + f(b, c, d) + x[j]) & 0xFFFFFFFF, s1[j])
            a, b, c, d = d, a, b, c
        s2 = [3, 5, 9, 13] * 4
        idx2 = [0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15]
        for j in range(16):
            a = lrot((a + g(b, c, d) + x[idx2[j]] + 0x5A827999) & 0xFFFFFFFF, s2[j])
            a, b, c, d = d, a, b, c
        s3 = [3, 9, 11, 15] * 4
        idx3 = [0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15]
        for j in range(16):
            a = lrot((a + h(b, c, d) + x[idx3[j]] + 0x6ED9EBA1) & 0xFFFFFFFF, s3[j])
            a, b, c, d = d, a, b, c
        a = (a + aa) & 0xFFFFFFFF
        b = (b + bb) & 0xFFFFFFFF
        c = (c + cc) & 0xFFFFFFFF
        d = (d + dd) & 0xFFFFFFFF
    return struct.pack("<4I", a, b, c, d)


def hmac_md4_manual(key: bytes, msg: bytes) -> bytes:
    """HMAC-MD4 without relying on hashlib.md4 support."""
    block = 64
    if len(key) > block:
        key = md4(key)
    key = key.ljust(block, b"\x00")
    o_key = bytes(k ^ 0x5C for k in key)
    i_key = bytes(k ^ 0x36 for k in key)
    return md4(o_key + md4(i_key + msg))


OOB = b"\xff\xff\xff\xff"


def packet_insecure(password: str, command: str) -> bytes:
    return OOB + f"rcon {password} {command}".encode("utf-8", errors="replace")


def packet_secure_time(password: str, command: str, time_diff: float = 0.0) -> bytes:
    cur = time.time() + time_diff
    cmd_and_time = f"{cur:6f} {command}"
    digest = hmac_md4_manual(password.encode("utf-8"), cmd_and_time.encode("utf-8"))
    return OOB + b"srcon HMAC-MD4 TIME " + digest + b" " + cmd_and_time.encode("utf-8")


def rcon_execute(
    host: str,
    port: int,
    password: str,
    command: str,
    mode: int = 1,
    timeout: float = 1.0,
) -> tuple[bool, str]:
    if mode == 0:
        packet = packet_insecure(password, command)
    else:
        packet = packet_secure_time(password, command)

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(timeout)
    try:
        sock.sendto(packet, (host, port))
        chunks: list[bytes] = []
        end = time.time() + timeout
        while time.time() < end:
            try:
                data, _ = sock.recvfrom(65535)
            except socket.timeout:
                break
            except OSError as e:
                return False, str(e)
            chunks.append(data)
            # keep reading briefly for multi-packet replies
            sock.settimeout(0.15)
        if not chunks:
            return False, "no response (wrong password, rcon unset, or sv ignoring rcon)"
        text = b"".join(chunks)
        if text.startswith(OOB + b"n"):
            return True, text[5:].decode("utf-8", errors="replace")
        return True, text.decode("utf-8", errors="replace")
    finally:
        sock.close()


def main() -> int:
    ap = argparse.ArgumentParser(description="Xonotic/DarkPlaces RCON helper")
    ap.add_argument("-s", "--server", default="127.0.0.1:26000")
    ap.add_argument("-p", "--password", required=True)
    ap.add_argument("-t", "--type", type=int, choices=(0, 1), default=1, help="0=insecure 1=secure time")
    ap.add_argument("--timeout", type=float, default=1.0)
    ap.add_argument("command")
    args = ap.parse_args()
    host, _, port_s = args.server.partition(":")
    port = int(port_s or "26000")
    ok, msg = rcon_execute(host, port, args.password, args.command, mode=args.type, timeout=args.timeout)
    if msg:
        sys.stdout.write(msg)
        if not msg.endswith("\n"):
            sys.stdout.write("\n")
    return 0 if ok else 1


if __name__ == "__main__":
    # self-check md4
    assert md4(b"").hex() == "31d6cfe0d16ae931b73c59d7e0c089c0"
    raise SystemExit(main())
