#!/usr/bin/env python3
"""Draws the widget's animation frames as three tiny TrueType fonts (standard library only).

macOS does not run animations in widgets, but it does redraw a timer text every second. In these fonts the digits
0-9 are frames, so the last digit of a running timer plays them at one frame a second.
"""
import math, pathlib, struct

EM, CX, CY = 1000, 500, 300


def arc(cx, cy, r, start=0, end=360, n=24):
    """Clockwise points, which TrueType fills; reverse them for a hole."""
    return [(cx + r * math.cos(math.radians(-a)), cy + r * math.sin(math.radians(-a)))
            for a in (start + (end - start) * i / n for i in range(n if end - start == 360 else n + 1))]


def petal(angle, near, far, w0, w1):
    """An arm that starts at radius `near`, `w0` wide, and ends round at `far`, `w1` wide."""
    tip = far - w1 / 2
    shape = [(near, w0 / 2), (tip, w1 / 2)] + [(tip + w1 / 2 * math.cos(math.radians(a)), w1 / 2 * math.sin(math.radians(a)))
                                              for a in range(75, -90, -15)] + [(tip, -w1 / 2), (near, -w0 / 2)]
    c, s = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    return [(CX + x * c - y * s, CY + x * s + y * c) for x, y in shape]


def star(arms, far, w0, w1, near=70, core=0):
    shapes = [petal(90 + 360 / arms * i, near, far, w0, w1) for i in range(arms)]
    return shapes + ([arc(CX, CY, core)] if core else [])


def box(half, cy=CY):
    return [(CX - half, cy - half), (CX - half, cy + half), (CX + half, cy + half), (CX + half, cy - half)]


dot = [arc(CX, CY, 110)]
small = star(4, 270, 60, 90, near=0)
medium = star(8, 340, 40, 80, near=60)
large = star(6, 400, 45, 120, near=60)
full = star(6, 440, 30, 150, near=75, core=70)
bloom = star(8, 440, 40, 140, near=90, core=90)
SPARK = [dot, small, medium, large, full, bloom, full, large, medium, small]
PULSE = [[arc(CX, CY, 292)], [arc(CX, CY, 180), arc(CX, CY, 420), arc(CX, CY, 340)[::-1]]] * 5
SQUARE = [[box(292)], [box(292), box(200)[::-1]]] * 5


def glyph(contours):
    if not contours:
        return b""
    contours = [[(round(x), round(y)) for x, y in c] for c in contours]
    points = [p for c in contours for p in c]
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    out = struct.pack(">hhhhh", len(contours), min(xs), min(ys), max(xs), max(ys))
    end = -1
    for c in contours:
        end += len(c)
        out += struct.pack(">H", end)
    out += struct.pack(">H", 0) + b"\x01" * len(points)
    for axis in (xs, ys):
        out += b"".join(struct.pack(">h", b - a) for a, b in zip([0] + axis, axis))
    return out + b"\0" * (-len(out) % 4)


def font(family, frames):
    glyphs = [b"", b""] + [glyph(f) for f in frames]  # .notdef and space are empty
    n, points = len(glyphs), max(sum(map(len, f)) for f in frames)
    loca, glyf = [0], b""
    for g in glyphs:
        glyf += g
        loca.append(len(glyf))
    postscript = family.replace(" ", "") + "-Regular"
    names = {1: family, 2: "Regular", 3: postscript, 4: family, 5: "Version 1.0", 6: postscript}
    records, strings = b"", b""
    for i, text in names.items():
        data = text.encode("utf-16-be")
        records += struct.pack(">HHHHHH", 3, 1, 0x409, i, len(data), len(strings))
        strings += data
    ends, starts, deltas = (0x20, 0x39, 0xFFFF), (0x20, 0x30, 0xFFFF), (1 - 0x20, 2 - 0x30, 1)
    segments = struct.pack(">3H", *ends) + b"\0\0" + struct.pack(">3H", *starts) + struct.pack(">3h", *deltas) + b"\0" * 6
    cmap = struct.pack(">HHHHHHH", 4, 14 + len(segments), 0, 6, 4, 1, 2) + segments
    tables = {
        b"OS/2": struct.pack(">HhHHH10hh10s4L4s3H3h2H2L5H", 4, EM, 400, 5, 0, *[0] * 10, 0, b"\0" * 10, 1, 0, 0, 0, b"    ",
                             0x40, 0x20, 0x39, 800, -200, 0, 800, 200, 1, 0, 500, 700, 0, 0x20, 1),
        b"cmap": struct.pack(">HHHHL", 0, 1, 3, 1, 12) + cmap,
        b"glyf": glyf,
        b"head": struct.pack(">LLLLHHQQhhhhHHhhh", 0x10000, 0x10000, 0, 0x5F0F3CF5, 3, EM, 0, 0, 0, -200, EM, 800, 0, 8, 2, 1, 0),
        b"hhea": struct.pack(">LhhhHhhhhhhhhhhhH", 0x10000, 800, -200, 0, EM, 0, 0, EM, 1, 0, 0, 0, 0, 0, 0, 0, n),
        b"hmtx": struct.pack(">Hh", EM, 0) * 2 + b"".join(
            struct.pack(">Hh", EM, round(min(x for c in f for x, _ in c))) for f in frames),
        b"loca": struct.pack(f">{n + 1}L", *loca),
        b"maxp": struct.pack(">LHHHHHHHHHHHHHH", 0x10000, n, points, max(map(len, frames)), 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0),
        b"name": struct.pack(">HHH", 0, len(names), 6 + len(records)) + records + strings,
        b"post": struct.pack(">LLhhLLLLL", 0x30000, 0, -100, 50, 1, 0, 0, 0, 0),
    }
    checksum = lambda d: sum(struct.unpack(f">{len(d) // 4}L", d)) & 0xFFFFFFFF
    pad = lambda d: d + b"\0" * (-len(d) % 4)
    offset, directory, body = 12 + 16 * len(tables), b"", b""
    for tag, data in sorted(tables.items()):
        directory += struct.pack(">4sLLL", tag, checksum(pad(data)), offset + len(body), len(data))
        body += pad(data)
    count = len(tables)
    power = int(math.log2(count))
    out = struct.pack(">LHHHH", 0x10000, count, 16 << power, power, count * 16 - (16 << power)) + directory + body
    head = offset + sum(len(pad(tables[t])) for t in sorted(tables) if t < b"head")
    return out[:head + 8] + struct.pack(">L", (0xB1B0AFBA - checksum(out)) & 0xFFFFFFFF) + out[head + 12:]


target = pathlib.Path(__file__).resolve().parent.parent / "Widget" / "Fonts"
for name, frames in (("Spark", SPARK), ("Pulse", PULSE), ("Square", SQUARE)):
    (target / f"ClaudeChats{name}.ttf").write_bytes(font(f"ClaudeChats {name}", frames))
