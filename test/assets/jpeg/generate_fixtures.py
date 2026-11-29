#!/usr/bin/env python3
"""Generates the JPEG decoder test fixtures.

Requires libjpeg-turbo's cjpeg/djpeg (3.x, with 12-bit and arithmetic
support) and ImageMagick 7 (`magick`) on PATH. Writes:

  test/assets/jpeg/*.jpg          the fixtures
  test/assets/jpeg/jpeg_fixtures.dart
      base64 JPEG + the samples decoded by `djpeg -dct int -pnm`
      (libjpeg-turbo defaults: islow IDCT, fancy upsampling)

Run from the repository root:  python3 test/assets/jpeg/generate_fixtures.py
"""

import base64
import math
import os
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TMP = tempfile.mkdtemp(prefix="jpegfix_")


def pattern(x, y, w, h):
    """Photo-like test pattern: gradients, a sharp disc, fine texture."""
    r = int(127.5 + 127.4 * math.sin(x * 0.31 + y * 0.07))
    g = (x * 255) // max(1, w - 1)
    b = (y * 255) // max(1, h - 1)
    cx, cy = w * 0.6, h * 0.45
    if (x - cx) ** 2 + (y - cy) ** 2 < (min(w, h) * 0.28) ** 2:
        r, g, b = 250, 40 + (x * 3) % 60, 30
    n = ((x * 2654435761 + y * 40503) >> 13) & 31
    if ((x >> 2) + (y >> 2)) % 5 == 0:
        g = min(255, g + n)
        b = max(0, b - n)
    return r & 255, g & 255, b & 255


def write_ppm(path, w, h):
    with open(path, "wb") as f:
        f.write(b"P6\n%d %d\n255\n" % (w, h))
        buf = bytearray()
        for y in range(h):
            for x in range(w):
                buf.extend(pattern(x, y, w, h))
        f.write(bytes(buf))


def run(cmd, stdin=None):
    p = subprocess.run(cmd, input=stdin, capture_output=True)
    if p.returncode not in (0, 2):  # 2 = finished with warnings
        sys.stderr.write(p.stderr.decode())
        raise SystemExit("command failed: %s" % " ".join(cmd))
    return p.stdout


def parse_pnm(data):
    """Returns (channels, width, height, 8-bit samples)."""
    fields = []
    i = 0
    while len(fields) < 4:
        while data[i:i + 1].isspace():
            i += 1
        if data[i:i + 1] == b"#":
            while data[i:i + 1] != b"\n":
                i += 1
            continue
        j = i
        while not data[j:j + 1].isspace():
            j += 1
        fields.append(data[i:j])
        i = j
    i += 1
    magic, w, h, maxval = fields[0], int(fields[1]), int(fields[2]), int(fields[3])
    ch = 1 if magic == b"P5" else 3
    raw = data[i:]
    if maxval > 255:
        n = w * h * ch
        vals = struct.unpack(">%dH" % n, raw[:2 * n])
        raw = bytes((v * 255 + maxval // 2) // maxval for v in vals)
    else:
        raw = raw[:w * h * ch]
    return ch, w, h, raw


def djpeg(jpg_bytes):
    path = os.path.join(TMP, "in.jpg")
    with open(path, "wb") as f:
        f.write(jpg_bytes)
    return parse_pnm(run(["djpeg", "-dct", "int", "-pnm", path]))


def cjpeg(src, *args):
    return run(["cjpeg"] + list(args) + [src])


def find_markers(data, code_lo, code_hi):
    out = []
    i = 2
    while i < len(data) - 1:
        if data[i] == 0xFF and code_lo <= data[i + 1] <= code_hi:
            out.append(i)
        i += 1
    return out


def exif_app1(orientation):
    tiff = b"MM\x00\x2a\x00\x00\x00\x08" + struct.pack(">H", 1)
    tiff += struct.pack(">HHIHH", 0x0112, 3, 1, orientation, 0)
    tiff += b"\x00\x00\x00\x00"
    payload = b"Exif\x00\x00" + tiff
    return b"\xff\xe1" + struct.pack(">H", len(payload) + 2) + payload


def main():
    fixtures = []  # (name, jpeg bytes, note, tolerance)

    def src(w, h):
        p = os.path.join(TMP, "src_%dx%d.ppm" % (w, h))
        if not os.path.exists(p):
            write_ppm(p, w, h)
        return p

    s = src(37, 29)

    def add(name, data, tol=0, note=""):
        fixtures.append((name, data, tol, note))

    add("baseline_444", cjpeg(s, "-sample", "1x1", "-quality", "90"))
    add("baseline_422", cjpeg(s, "-sample", "2x1", "-quality", "90"))
    add("baseline_420", cjpeg(s, "-quality", "90"))
    add("baseline_440", cjpeg(s, "-sample", "1x2", "-quality", "90"))
    add("baseline_411", cjpeg(s, "-sample", "4x1", "-quality", "90"))
    add("baseline_chroma_big", cjpeg(s, "-sample", "1x1,2x2,1x1"))
    add("baseline_h3v2", cjpeg(s, "-sample", "3x2,1x1,1x1"))
    add("baseline_mixed", cjpeg(s, "-sample", "2x2,1x2,2x1"))
    add("baseline_gray", cjpeg(s, "-grayscale", "-quality", "85"))
    add("baseline_q10", cjpeg(s, "-quality", "10"))
    add("baseline_q95", cjpeg(s, "-quality", "95"))
    add("baseline_q100", cjpeg(s, "-quality", "100", "-sample", "1x1"))
    add("optimized_420", cjpeg(s, "-optimize", "-quality", "80"))
    add("restart_rows", cjpeg(s, "-restart", "1", "-quality", "80"))
    add("restart_blocks", cjpeg(s, "-restart", "3B", "-quality", "80"))
    add("restart_every_mcu", cjpeg(s, "-restart", "1B", "-sample", "1x1"))
    add("rgb", cjpeg(s, "-rgb", "-quality", "90"))
    add("progressive_420", cjpeg(s, "-progressive", "-quality", "85"))
    add("progressive_444", cjpeg(s, "-progressive", "-sample", "1x1"))
    add("progressive_gray", cjpeg(s, "-progressive", "-grayscale"))
    add("progressive_restart",
        cjpeg(s, "-progressive", "-restart", "2B", "-quality", "75"))
    scans = os.path.join(TMP, "scans.txt")
    with open(scans, "w") as f:
        # Non-interleaved DC scans, spectral selection without successive
        # approximation for luma, successive approximation for chroma.
        f.write("0: 0 0 0 0;\n1: 0 0 0 1;\n2: 0 0 0 1;\n1: 0 0 1 0;\n"
                "2: 0 0 1 0;\n0: 1 9 0 0;\n0: 10 63 0 0;\n1: 1 63 0 1;\n"
                "2: 1 63 0 1;\n1: 1 63 1 0;\n2: 1 63 1 0;\n")
    add("progressive_custom", cjpeg(s, "-progressive", "-scans", scans))
    add("arithmetic_420", cjpeg(s, "-arithmetic", "-quality", "85"))
    add("arithmetic_444_restart",
        cjpeg(s, "-arithmetic", "-sample", "1x1", "-restart", "2B"))
    add("arithmetic_progressive", cjpeg(s, "-arithmetic", "-progressive"))
    add("arithmetic_gray", cjpeg(s, "-arithmetic", "-grayscale"))
    note12 = ("12-bit: libjpeg upsamples/converts at 12 bits, the decoder "
              "scales to 8 bits after the IDCT")
    add("precision12", cjpeg(s, "-precision", "12", "-quality", "90"),
        tol=3, note=note12)
    add("precision12_progressive",
        cjpeg(s, "-precision", "12", "-progressive"), tol=3, note=note12)
    add("odd_17x13", cjpeg(src(17, 13), "-quality", "88"))
    add("tiny_1x1", cjpeg(src(1, 1)))
    add("tiny_2x2", cjpeg(src(2, 2)))
    add("tiny_3x5_422", cjpeg(src(3, 5), "-sample", "2x1"))
    add("wide_67x9_progressive", cjpeg(src(67, 9), "-progressive"))

    # Four-component images: ImageMagick writes Adobe YCCK (transform 2).
    ycck = run(["magick", s, "-colorspace", "CMYK", "-quality", "90",
                "jpeg:-"])
    add("ycck", ycck)
    ycck_sub = run(["magick", s, "-colorspace", "CMYK", "-sampling-factor",
                    "2x2,1x1,1x1,2x2", "-quality", "90", "jpeg:-"])
    add("ycck_subsampled", ycck_sub)
    # Same data re-labelled as plain Adobe CMYK (transform 0).
    i = ycck.find(b"Adobe")
    cmyk = bytearray(ycck)
    assert cmyk[i + 11] == 2
    cmyk[i + 11] = 0
    add("cmyk", bytes(cmyk))

    # Truncated files (libjpeg fills the missing blocks with gray).
    base = dict((f[0], f[1]) for f in fixtures)
    b420 = base["baseline_420"]
    add("truncated_baseline", b420[:len(b420) * 55 // 100])
    prog = base["progressive_420"]
    add("truncated_progressive", prog[:len(prog) * 60 // 100], tol=8,
        note="libjpeg smooths incomplete progressive blocks (not done here)")
    # A restart interval removed entirely (resync must keep the others).
    rr = base["restart_every_mcu"]
    rst = find_markers(rr, 0xD0, 0xD7)
    add("restart_lost_interval", rr[:rst[1]] + rr[rst[2]:])

    # EXIF orientation 6 (rotate 90 CW).
    add("exif_orientation6", b420[:2] + exif_app1(6) + b420[2:])

    lines = []
    lines.append("// GENERATED by test/assets/jpeg/generate_fixtures.py"
                 " - do not edit.")
    lines.append("//")
    lines.append("// JPEG fixtures embedded as base64 so tests also run on the"
                 " web (no dart:io).")
    lines.append("// `reference` holds the samples decoded by libjpeg-turbo "
                 "`djpeg -dct int -pnm`")
    lines.append("// (gray: 1 channel, otherwise RGB; 12-bit output scaled "
                 "to 8 bits).")
    lines.append("")
    lines.append("/// A JPEG fixture with libjpeg-turbo's decoded samples.")
    lines.append("class JpegFixture {")
    lines.append("  /// Fixture name (file name without extension).")
    lines.append("  final String name;")
    lines.append("")
    lines.append("  /// Base64 of the .jpg file.")
    lines.append("  final String jpeg;")
    lines.append("")
    lines.append("  /// Width reported by djpeg.")
    lines.append("  final int width;")
    lines.append("")
    lines.append("  /// Height reported by djpeg.")
    lines.append("  final int height;")
    lines.append("")
    lines.append("  /// Channels in [reference] (1 or 3).")
    lines.append("  final int channels;")
    lines.append("")
    lines.append("  /// Base64 of the djpeg samples.")
    lines.append("  final String reference;")
    lines.append("")
    lines.append("  /// Maximum expected per-sample difference.")
    lines.append("  final int tolerance;")
    lines.append("")
    lines.append("  /// Creates a fixture.")
    lines.append("  const JpegFixture(this.name, this.jpeg, this.width,"
                 " this.height,")
    lines.append("      this.channels, this.reference, this.tolerance);")
    lines.append("}")
    lines.append("")
    lines.append("/// All fixtures.")
    lines.append("const List<JpegFixture> jpegFixtures = <JpegFixture>[")
    for name, data, tol, note in fixtures:
        with open(os.path.join(HERE, name + ".jpg"), "wb") as f:
            f.write(data)
        ch, w, h, ref = djpeg(data)
        if note:
            lines.append("  // %s" % note)
        lines.append("  JpegFixture(")
        lines.append("    '%s'," % name)
        lines.append("    '%s'," % base64.b64encode(data).decode())
        lines.append("    %d," % w)
        lines.append("    %d," % h)
        lines.append("    %d," % ch)
        lines.append("    '%s'," % base64.b64encode(ref).decode())
        lines.append("    %d," % tol)
        lines.append("  ),")
    lines.append("];")
    lines.append("")
    with open(os.path.join(HERE, "jpeg_fixtures.dart"), "w") as f:
        f.write("\n".join(lines))
    print("wrote %d fixtures" % len(fixtures))


if __name__ == "__main__":
    main()
