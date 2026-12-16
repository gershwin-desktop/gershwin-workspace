#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
"""Compare two PNG screenshots, ignoring masked rectangles.

Usage: pixeldiff.py A.png B.png [--mask x,y,w,h]... [--threshold 8]
                    [--tolerance 0.001] [--out diff.png]

A pixel differs when any colour channel differs by more than --threshold
(0-255).  The exit code is 0 when the differing fraction (of the unmasked
pixels) is at most --tolerance, 1 when it is larger or the sizes differ.
The diff image is image A dimmed, with differing pixels in red and masked
areas tinted blue.

Only 8-bit PNGs without interlacing are read (ImageMagick `import` with
-define png:color-type=2 writes those); this keeps the tool free of
third-party modules.
"""

import argparse
import json
import struct
import sys
import zlib


def read_png(path):
    """Return (width, height, bytes of RGB rows without filter bytes)."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("%s: not a PNG" % path)
    pos, idat, palette = 8, [], None
    width = height = depth = ctype = interlace = None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b"IHDR":
            width, height, depth, ctype, _, _, interlace = struct.unpack(
                ">IIBBBBB", body)
        elif kind == b"PLTE":
            palette = body
        elif kind == b"IDAT":
            idat.append(body)
        elif kind == b"IEND":
            break
    if depth != 8 or interlace != 0 or ctype not in (0, 2, 3, 4, 6):
        raise ValueError("%s: unsupported PNG (depth %s, type %s, interlace %s)"
                         % (path, depth, ctype, interlace))
    bpp = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
    raw = zlib.decompress(b"".join(idat))
    stride = width * bpp
    rows, prev = [], bytes(stride)
    pos = 0
    for _ in range(height):
        ft = raw[pos]
        line = bytearray(raw[pos + 1:pos + 1 + stride])
        pos += 1 + stride
        if ft == 1:
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 255
        elif ft == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif ft == 3:
            for i in range(stride):
                left = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 255
        elif ft == 4:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 255
        elif ft != 0:
            raise ValueError("%s: bad filter %d" % (path, ft))
        prev = bytes(line)
        rows.append(prev)
    out = []
    for r in rows:
        if ctype == 2:
            out.append(r)
        elif ctype == 6:
            out.append(bytes(r[i] for i in range(len(r)) if i % 4 != 3))
        elif ctype == 0:
            out.append(bytes(b for v in r for b in (v, v, v)))
        elif ctype == 4:
            out.append(bytes(b for v in r[0::2] for b in (v, v, v)))
        else:
            out.append(b"".join(palette[v * 3:v * 3 + 3] for v in r))
    return width, height, out


def write_png(path, width, height, rows):
    def chunk(kind, body):
        return (struct.pack(">I", len(body)) + kind + body
                + struct.pack(">I", zlib.crc32(kind + body) & 0xffffffff))
    raw = b"".join(b"\x00" + r for r in rows)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(raw, 6)))
        f.write(chunk(b"IEND", b""))


def parse_mask(text):
    x, y, w, h = (int(v) for v in text.split(","))
    return (x, y, w, h)


def compare(path_a, path_b, masks=(), threshold=8, out=None):
    """Return a dict: fraction, differing, compared, width, height, size_match."""
    wa, ha, ra = read_png(path_a)
    wb, hb, rb = read_png(path_b)
    if (wa, ha) != (wb, hb):
        return {"fraction": 1.0, "differing": None, "compared": None,
                "width": wa, "height": ha, "size_match": False,
                "other_size": [wb, hb]}
    # Per-row list of unmasked column spans keeps the inner loop short.
    masked = 0
    differing = 0
    out_rows = []
    for y in range(ha):
        a, b = ra[y], rb[y]
        spans = [(x0, x0 + w) for (x0, y0, w, h) in masks if y0 <= y < y0 + h]
        row_masked = sum(max(0, min(x1, wa) - max(x0, 0)) for x0, x1 in spans)
        masked += row_masked
        if a == b:
            if out is not None:
                out_rows.append(bytes((v + 3 * 255) // 4 for v in a))
            continue
        row_out = bytearray((v + 3 * 255) // 4 for v in a) if out is not None else None
        for x in range(wa):
            i = x * 3
            if a[i:i + 3] == b[i:i + 3]:
                continue
            if any(x0 <= x < x1 for x0, x1 in spans):
                if row_out is not None:
                    row_out[i:i + 3] = bytes((200, 200, 255))
                continue
            if (abs(a[i] - b[i]) > threshold or abs(a[i + 1] - b[i + 1]) > threshold
                    or abs(a[i + 2] - b[i + 2]) > threshold):
                differing += 1
                if row_out is not None:
                    row_out[i:i + 3] = bytes((255, 0, 0))
        if out is not None:
            out_rows.append(bytes(row_out))
    compared = wa * ha - masked
    if out is not None:
        write_png(out, wa, ha, out_rows)
    return {"fraction": differing / compared if compared else 0.0,
            "differing": differing, "compared": compared, "width": wa,
            "height": ha, "size_match": True}


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("a")
    ap.add_argument("b")
    ap.add_argument("--mask", action="append", default=[],
                    help="x,y,w,h rectangle to ignore (repeatable)")
    ap.add_argument("--threshold", type=int, default=8)
    ap.add_argument("--tolerance", type=float, default=0.001)
    ap.add_argument("--out", help="write the diff image here")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)
    res = compare(args.a, args.b, [parse_mask(m) for m in args.mask],
                  args.threshold, args.out)
    if args.json:
        print(json.dumps(res))
    elif not res["size_match"]:
        print("size differs: %dx%d vs %dx%d" % (res["width"], res["height"],
                                                 *res["other_size"]))
    else:
        print("differing %d of %d pixels, fraction %.6f"
              % (res["differing"], res["compared"], res["fraction"]))
    return 0 if res["fraction"] <= args.tolerance else 1


if __name__ == "__main__":
    sys.exit(main())
