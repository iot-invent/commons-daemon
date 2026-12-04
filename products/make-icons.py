#!/usr/bin/env python3
"""Builds the procrun icons of a product from its icon.svg (needs rsvg-convert).

    products/make-icons.py products/<product>

procrunw.ico  application icon of the service runner and the service manager
procrunr.ico  tray icon of the service manager while the service runs (green dot)
procruns.ico  tray icon while the service is stopped (red dot)

icon.svg uses a viewBox of 0 0 256 256 and marks with <!--STATUS--> where the dot goes.
The .ico files are committed next to it: build-iot.ps1 runs on Windows, where rsvg-convert
is usually missing.
"""
import pathlib, struct, subprocess, sys

SIZES = (16, 20, 24, 32, 40, 48, 64, 256)
DOT = '<circle cx="200" cy="200" r="48" fill="{}" stroke="#fff" stroke-width="12"/>'
VARIANTS = {"procrunw": None, "procrunr": "#52B64A", "procruns": "#D32F2F"}


def png(svg, size):
    return subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size)],
                          input=svg.encode(), capture_output=True, check=True).stdout


def ico(images):
    head = struct.pack("<HHH", 0, 1, len(images))
    offset = 6 + 16 * len(images)
    entries, data = b"", b""
    for size, blob in images:
        entries += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(blob), offset + len(data))
        data += blob
    return head + entries + data


for arg in sys.argv[1:] or sys.exit(__doc__):
    product = pathlib.Path(arg)
    source = (product / "icon.svg").read_text()
    for name, colour in VARIANTS.items():
        svg = source.replace("<!--STATUS-->", DOT.format(colour) if colour else "")
        (product / f"{name}.ico").write_bytes(ico([(s, png(svg, s)) for s in SIZES]))
        print(product / f"{name}.ico")
