#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Puts a project (.pck) in an official Tetherwalk executable, in place of the one it came with.

Usage: put-project.py <Tetherwalk.x86_64 | Tetherwalk.exe> <project.pck>
The project sits at the end of the file: <project> <its size, 8 bytes> "GDPC". In a Windows program the same bytes are also its last
section, "pck", whose size in the header has to follow.
"""
import struct
import sys

exe, pack = sys.argv[1], open(sys.argv[2], "rb").read()
data = bytearray(open(exe, "rb").read())
if data[-4:] != b"GDPC":
    sys.exit("no project at the end of the executable")
start = len(data) - 12 - struct.unpack("<Q", data[-12:-4])[0]
if data[start:start + 4] != b"GDPC" or pack[:4] != b"GDPC":
    sys.exit("the project is not where it should be")
# the whole section is a multiple of 8, as Godot's own export leaves it
pack += bytes((4 - len(pack)) % 8)
tail = pack + struct.pack("<Q", len(pack)) + b"GDPC"
if data[:2] == b"MZ":
    pe = struct.unpack_from("<I", data, 60)[0]
    count = struct.unpack_from("<H", data, pe + 6)[0]
    table = pe + 24 + struct.unpack_from("<H", data, pe + 20)[0]
    last = table + 40 * (count - 1)
    if data[last:last + 8].rstrip(b"\0") != b"pck" or struct.unpack_from("<I", data, last + 20)[0] != start:
        sys.exit("no section for the project in this Windows program")
    struct.pack_into("<I", data, last + 16, len(tail))
open(exe, "wb").write(data[:start] + tail)
