#!/usr/bin/env python3
"""Build tools/mac/Pulse.icns from assets/pulse.svg.

Uses the macOS rounded-square icon grid (824x824 tile centered on a 1024x1024
transparent canvas with corner radius 185, soft drop shadow, and subtle rim so
the black tile stays legible on dark Docks). Requires rsvg-convert.
"""
import io
import re
import struct
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

# ICNS OSType -> pixel size (PNG payloads, supported since macOS 10.7/10.8).
ICNS_TYPES = [
    (b"icp4", 16),   # 16x16
    (b"icp5", 32),   # 32x32
    (b"ic11", 32),   # 16x16@2x
    (b"ic12", 64),   # 32x32@2x
    (b"ic07", 128),  # 128x128
    (b"ic13", 256),  # 128x128@2x
    (b"ic08", 256),  # 256x256
    (b"ic14", 512),  # 256x256@2x
    (b"ic09", 512),  # 512x512
    (b"ic10", 1024), # 512x512@2x
]


def parse_source_svg(svg_path: Path) -> tuple[str, str, str, str]:
    root = ET.parse(svg_path).getroot()
    ns = {"svg": "http://www.w3.org/2000/svg"}
    rect = root.find("svg:rect", ns)
    path = root.find("svg:path", ns)
    if rect is None or path is None:
        raise ValueError(f"Expected <rect> and <path> in {svg_path}")
    bg = rect.attrib["fill"]
    d = path.attrib["d"]
    stroke = path.attrib["stroke"]
    stroke_width = path.attrib["stroke-width"]
    return bg, d, stroke, stroke_width


def build_mac_svg(bg: str, d: str, stroke: str, stroke_width: str, shadow: bool) -> str:
    # Source rect is x=2 y=2 width=60 height=60 inside viewBox 0 0 64 64.
    # Map that 60x60 tile onto macOS's 824x824 icon tile at (100, 100).
    scale = 824.0 / 60.0
    tx = 100.0 - 2.0 * scale
    ty = 100.0 - 2.0 * scale
    shadow_filter = (
        '<filter id="shadow" x="-15%" y="-15%" width="130%" height="135%">'
        '<feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#000000" flood-opacity="0.32"/>'
        "</filter>"
        if shadow
        else ""
    )
    tile_filter = ' filter="url(#shadow)"' if shadow else ""
    rim_stroke = 4.0 if shadow else 16.0
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
        "  <defs>\n"
        f"    {shadow_filter}\n"
        '    <clipPath id="tile">\n'
        '      <rect x="100" y="100" width="824" height="824" rx="185" ry="185"/>\n'
        "    </clipPath>\n"
        "  </defs>\n"
        f'  <rect x="100" y="100" width="824" height="824" rx="185" ry="185" fill="{bg}"{tile_filter}/>\n'
        '  <g clip-path="url(#tile)">\n'
        f'    <g transform="translate({tx:.4f} {ty:.4f}) scale({scale:.6f})">\n'
        f'      <path d="{d}" fill="none" stroke="{stroke}" stroke-width="{stroke_width}" '
        'stroke-linecap="round" stroke-linejoin="round"/>\n'
        "    </g>\n"
        "  </g>\n"
        f'  <rect x="102" y="102" width="820" height="820" rx="183" ry="183" fill="none" '
        f'stroke="#ffffff" stroke-opacity="0.12" stroke-width="{rim_stroke:.1f}"/>\n'
        "</svg>\n"
    )


def strip_png_metadata(data: bytes) -> bytes:
    """Keep only critical and safe rendering chunks for deterministic output."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("rsvg-convert did not output a PNG")
    out = io.BytesIO()
    out.write(data[:8])
    pos = 8
    keep = {b"IHDR", b"PLTE", b"tRNS", b"IDAT", b"IEND"}
    while pos < len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        chunk_end = pos + 12 + length
        if ctype in keep:
            out.write(data[pos:chunk_end])
        pos = chunk_end
    return out.getvalue()


def render_png(svg_text: str, size: int) -> bytes:
    proc = subprocess.run(
        ["rsvg-convert", "-w", str(size), "-h", str(size), "--format=png"],
        input=svg_text.encode("utf-8"),
        capture_output=True,
        check=True,
    )
    return strip_png_metadata(proc.stdout)


def pack_icns(entries: list[tuple[bytes, bytes]]) -> bytes:
    body = bytearray()
    for ostype, payload in entries:
        if len(ostype) != 4 or not re.fullmatch(rb"[a-zA-Z0-9]{4}", ostype):
            raise ValueError(f"Invalid ICNS type: {ostype!r}")
        body.extend(ostype)
        body.extend(struct.pack(">I", len(payload) + 8))
        body.extend(payload)
    header = b"icns" + struct.pack(">I", len(body) + 8)
    return header + bytes(body)


def main() -> int:
    root = Path(__file__).resolve().parents[2]
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "assets" / "pulse.svg"
    dst = Path(sys.argv[2]) if len(sys.argv) > 2 else root / "tools" / "mac" / "Pulse.icns"

    bg, d, stroke, stroke_width = parse_source_svg(src)
    svg_large = build_mac_svg(bg, d, stroke, stroke_width, shadow=True)
    svg_small = build_mac_svg(bg, d, stroke, stroke_width, shadow=False)

    cache: dict[int, bytes] = {}
    entries: list[tuple[bytes, bytes]] = []
    for ostype, size in ICNS_TYPES:
        if size not in cache:
            svg = svg_small if size <= 32 else svg_large
            cache[size] = render_png(svg, size)
        entries.append((ostype, cache[size]))

    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(pack_icns(entries))
    print(f"Wrote {dst} ({dst.stat().st_size} bytes, {len(entries)} representations)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
