#!/usr/bin/env python3
"""Build assets/fonts/PulseSymbols-Regular.ttf reproducibly from pinned Nerd Fonts v3.5.1.

Downloads NerdFontsSymbolsOnly.tar.xz (verifying SHA-256), keeps only the audited Private Use
Area symbol ranges (excluding Font Logos and all non-PUA codepoints), fits glyphs to a standard
0.60 em monospace cell with full-height Powerline separators, strips upstream Reserved Font
Names, and writes a deterministic TTF whose output is identical across repeated runs.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import lzma
import os
import sys
import tarfile
import urllib.request
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._n_a_m_e import NameRecord

SOURCE_URL = (
    "https://github.com/ryanoasis/nerd-fonts/releases/download/"
    "v3.5.1/NerdFontsSymbolsOnly.tar.xz"
)
SOURCE_SHA256 = "01172f37db8543edb102e5cb5c64101c9f4686630804d49b419aa07b23a69996"
SOURCE_MEMBER = "SymbolsNerdFontMono-Regular.ttf"

# Fixed Mac epoch timestamp (2024-01-01T00:00:00Z) for reproducible builds.
FIXED_EPOCH = 3786912000

# Monospace cell geometry targeting Menlo (UPM=2048, advance=1233, ascent=1901, descent=-483)
# rendered at Pulse's 1.1x cell height (2622 units: y in [-602, +2020], center +709).
TARGET_UPM = 2048
CELL_W = 1228
CELL_Y_MIN = -602
CELL_Y_MAX = 2020
CELL_Y_CENTER = (CELL_Y_MIN + CELL_Y_MAX) / 2.0  # 709.0

SRC_X_CENTER = 1024.0
SRC_Y_MIN = -410.0
SRC_Y_MAX = 1638.0
SRC_Y_SPAN = SRC_Y_MAX - SRC_Y_MIN  # 2048.0
SRC_Y_CENTER = (SRC_Y_MIN + SRC_Y_MAX) / 2.0  # 614.0

ICON_SCALE = 0.57
ICON_Y_PAD = 22
POWERLINE_ICON_SCALE = 0.72

# Must match src/symbols.blood.
INCLUDED_RANGES: list[tuple[str, int, int]] = [
    ("Pomicons", 0xE000, 0xE00A),
    ("Powerline Symbols (branch/ln/lock)", 0xE0A0, 0xE0A2),
    ("Powerline Extra (column)", 0xE0A3, 0xE0A3),
    ("Powerline Symbols (separators)", 0xE0B0, 0xE0B3),
    ("Powerline Extra (separators)", 0xE0B4, 0xE0C8),
    ("Powerline Extra (ice mirrored)", 0xE0CA, 0xE0CA),
    ("Powerline Extra (honeycomb/lego/inverse)", 0xE0CC, 0xE0D7),
    ("Font Awesome Extension", 0xE200, 0xE2A9),
    ("Weather Icons", 0xE300, 0xE3EB),
    ("Seti-UI + Nerd Fonts Custom", 0xE5FA, 0xE6BB),
    ("Devicons (+ Vorillaz Devicons)", 0xE700, 0xE958),
    ("Codicons", 0xEA60, 0xEC84),
    ("Font Awesome Free (+ Progress Indicators E00..E0B)", 0xED00, 0xF2FF),
    ("Octicons", 0xF400, 0xF533),
    ("Material Design Icons", 0xF0001, 0xF1AF0),
]

POWERLINE_SEPARATOR_RANGES = [
    (0xE0B0, 0xE0B3),
    (0xE0B4, 0xE0C8),
    (0xE0CA, 0xE0CA),
    (0xE0CC, 0xE0D7),
]
POWERLINE_ICON_RANGE = (0xE0A0, 0xE0A3)

EXCLUDED_RANGES = [
    (0xF300, 0xF385),  # Font Logos (unclear brand/logo licensing)
    (0x23FB, 0x23FE),  # Non-PUA IEC power symbols
    (0x2B58, 0x2B58),  # Non-PUA heavy circle
    (0x2630, 0x2630),  # Non-PUA trigram
    (0x2665, 0x2665),  # Non-PUA heart
    (0x26A1, 0x26A1),  # Non-PUA lightning
    (0x276C, 0x2771),  # Non-PUA heavy angle brackets
    (0x2500, 0x259F),  # Box drawing
    (0x2800, 0x28FF),  # Braille
]

FORBIDDEN_NAME_SUBSTRINGS = (
    "Font Awesome",
    "Pomicons",
    "Bitstream",
    "Vera",
    "Nerd Font",
    "SymbolsNFM",
)


def is_in_ranges(cp: int, ranges: list[tuple[int, int]]) -> bool:
    return any(lo <= cp <= hi for lo, hi in ranges)


def load_source_ttf(input_path: Path | None, cache_dir: Path | None) -> bytes:
    if input_path is not None:
        raw = input_path.read_bytes()
    else:
        cached = cache_dir / "NerdFontsSymbolsOnly-v3.5.1.tar.xz" if cache_dir else None
        if cached and cached.is_file():
            raw = cached.read_bytes()
        else:
            req = urllib.request.Request(SOURCE_URL, headers={"User-Agent": "pulse-font-builder"})
            with urllib.request.urlopen(req, timeout=60) as resp:
                raw = resp.read()
            if cached:
                cached.parent.mkdir(parents=True, exist_ok=True)
                cached.write_bytes(raw)
    digest = hashlib.sha256(raw).hexdigest()
    if digest != SOURCE_SHA256:
        raise RuntimeError(f"SHA-256 mismatch: expected {SOURCE_SHA256}, got {digest}")

    with tarfile.open(fileobj=io.BytesIO(lzma.decompress(raw)), mode="r:") as tf:
        for member in tf.getmembers():
            if Path(member.name).name == SOURCE_MEMBER:
                f = tf.extractfile(member)
                if f is None:
                    break
                return f.read()
    raise RuntimeError(f"{SOURCE_MEMBER} not found in archive")


def transform_glyph(glyph, glyf_table, map_xy) -> None:
    if glyph.isComposite():
        raise RuntimeError("Unexpected composite glyph in source font")
    if glyph.numberOfContours <= 0 or not hasattr(glyph, "coordinates"):
        return
    coords = glyph.coordinates
    for i in range(len(coords)):
        x, y = coords[i]
        nx, ny = map_xy(x, y)
        coords[i] = (int(round(nx)), int(round(ny)))
    glyph.recalcBounds(glyf_table)
    if hasattr(glyph, "program") and glyph.program is not None:
        glyph.program.fromBytecode(b"")


def fit_icon_transform(glyph, glyf_table, scale: float):
    glyph.recalcBounds(glyf_table)
    if glyph.numberOfContours <= 0:
        return lambda x, y: (x, y)
    x_min = (glyph.xMin - SRC_X_CENTER) * scale + CELL_W / 2.0
    x_max = (glyph.xMax - SRC_X_CENTER) * scale + CELL_W / 2.0
    y_min = (glyph.yMin - SRC_Y_CENTER) * scale + CELL_Y_CENTER
    y_max = (glyph.yMax - SRC_Y_CENTER) * scale + CELL_Y_CENTER

    s = scale
    # Shrink only outliers that would clip past the cell width or vertical bounds.
    gw = glyph.xMax - glyph.xMin
    gh = glyph.yMax - glyph.yMin
    if gw > 0 and (x_min < 0 or x_max > CELL_W):
        s = min(s, CELL_W / float(gw))
    max_h = (CELL_Y_MAX - CELL_Y_MIN) - 2 * ICON_Y_PAD
    if gh > 0 and (y_min < CELL_Y_MIN + ICON_Y_PAD or y_max > CELL_Y_MAX - ICON_Y_PAD):
        s = min(s, max_h / float(gh))

    cx = (glyph.xMin + glyph.xMax) / 2.0
    cy = (glyph.yMin + glyph.yMax) / 2.0
    dx = 0.0
    dy = 0.0
    sx_min = (glyph.xMin - SRC_X_CENTER) * s + CELL_W / 2.0
    sx_max = (glyph.xMax - SRC_X_CENTER) * s + CELL_W / 2.0
    if sx_min < 0:
        dx = -sx_min
    elif sx_max > CELL_W:
        dx = CELL_W - sx_max
    if s < scale and gw > 0:
        # Center shrunken wide outliers horizontally in the cell.
        dx = CELL_W / 2.0 - ((cx - SRC_X_CENTER) * s + CELL_W / 2.0)

    sy_min = (glyph.yMin - SRC_Y_CENTER) * s + CELL_Y_CENTER
    sy_max = (glyph.yMax - SRC_Y_CENTER) * s + CELL_Y_CENTER
    if sy_min < CELL_Y_MIN + ICON_Y_PAD:
        dy = (CELL_Y_MIN + ICON_Y_PAD) - sy_min
    elif sy_max > CELL_Y_MAX - ICON_Y_PAD:
        dy = (CELL_Y_MAX - ICON_Y_PAD) - sy_max
    if s < scale and gh > 0 and (sy_max - sy_min) >= max_h - 1:
        dy = CELL_Y_CENTER - ((cy - SRC_Y_CENTER) * s + CELL_Y_CENTER)

    return lambda x, y: (
        (x - SRC_X_CENTER) * s + CELL_W / 2.0 + dx,
        (y - SRC_Y_CENTER) * s + CELL_Y_CENTER + dy,
    )


def powerline_separator_transform(x: float, y: float) -> tuple[float, float]:
    sx = CELL_W / float(TARGET_UPM)
    # Map [-410, 1638] exactly across [CELL_Y_MIN, CELL_Y_MAX] so separators meet edge to edge.
    sy = (CELL_Y_MAX - CELL_Y_MIN) / SRC_Y_SPAN
    return (x * sx, CELL_Y_MIN + (y - SRC_Y_MIN) * sy)


def make_name_record(name_id: int, value: str, platform_id: int, plat_enc_id: int, lang_id: int) -> NameRecord:
    rec = NameRecord()
    rec.nameID = name_id
    rec.platformID = platform_id
    rec.platEncID = plat_enc_id
    rec.langID = lang_id
    rec.string = value
    return rec


def set_clean_names(font: TTFont) -> None:
    entries = {
        0: "Copyright (c) Pulse Symbols contributors and upstream icon authors. See bundled THIRD_PARTY_NOTICES.md and licenses/.",
        1: "Pulse Symbols",
        2: "Regular",
        3: "Pulse Symbols 1.000",
        4: "Pulse Symbols",
        5: "Version 1.000",
        6: "PulseSymbols-Regular",
        10: "Audited Private Use Area symbol subset with full-height Powerline separators; excludes distro logos and non-PUA glyphs.",
        13: "SIL Open Font License 1.1 (combined font); upstream notices in bundled licenses directory.",
        14: "https://scripts.sil.org/OFL",
    }
    name_table = font["name"]
    name_table.names = []
    for nid, text in sorted(entries.items()):
        for bad in FORBIDDEN_NAME_SUBSTRINGS:
            if bad.lower() in text.lower():
                raise RuntimeError(f"Forbidden RFN/upstream name {bad!r} in nameID {nid}: {text!r}")
        name_table.names.append(make_name_record(nid, text, 3, 1, 0x0409))


def build_font(src_bytes: bytes, output_path: Path) -> None:
    font = TTFont(io.BytesIO(src_bytes), recalcTimestamp=False, recalcBBoxes=True)
    if font["head"].unitsPerEm != TARGET_UPM:
        raise RuntimeError(f"Unexpected unitsPerEm: {font['head'].unitsPerEm}")

    src_cmap = font.getBestCmap()
    allowed_ranges = [(lo, hi) for _, lo, hi in INCLUDED_RANGES]
    keep_cps = sorted(cp for cp in src_cmap if is_in_ranges(cp, allowed_ranges))
    if not keep_cps:
        raise RuntimeError("No codepoints selected")
    for cp in keep_cps:
        if is_in_ranges(cp, EXCLUDED_RANGES):
            raise RuntimeError(f"Codepoint U+{cp:04X} is in both included and excluded ranges")

    # Subset strictly to keep_cps.
    options = subset.Options()
    options.layout_features = []
    options.name_IDs = ["*"]
    options.name_legacy = False
    options.name_languages = [0x0409]
    options.drop_tables += ["PfEd", "cvt ", "fpgm", "prep", "GDEF", "gasp"]
    options.recalc_timestamp = False
    options.notdef_glyph = True
    options.notdef_outline = True
    options.glyph_names = False
    options.hinting = False
    options.desubroutinize = False

    subsetter = subset.Subsetter(options=options)
    subsetter.populate(unicodes=keep_cps)
    subsetter.subset(font)

    # Re-read cmap after subsetting.
    cmap = font.getBestCmap()
    glyf = font["glyf"]
    hmtx = font["hmtx"].metrics

    # Map glyph name -> codepoint (1:1 in source).
    gn_to_cp: dict[str, int] = {}
    for cp, gn in cmap.items():
        if gn in gn_to_cp:
            raise RuntimeError(f"Shared glyph name {gn} for U+{gn_to_cp[gn]:04X} and U+{cp:04X}")
        gn_to_cp[gn] = cp

    for gn in font.getGlyphOrder():
        g = glyf[gn]
        if gn == ".notdef":
            if g.numberOfContours > 0:
                transform_glyph(g, glyf, fit_icon_transform(g, glyf, ICON_SCALE))
            hmtx[gn] = (CELL_W, g.xMin if g.numberOfContours > 0 else 0)
            continue
        cp = gn_to_cp.get(gn)
        if cp is None:
            hmtx[gn] = (CELL_W, 0)
            continue
        if is_in_ranges(cp, POWERLINE_SEPARATOR_RANGES):
            transform_glyph(g, glyf, powerline_separator_transform)
        elif POWERLINE_ICON_RANGE[0] <= cp <= POWERLINE_ICON_RANGE[1]:
            transform_glyph(g, glyf, fit_icon_transform(g, glyf, POWERLINE_ICON_SCALE))
        else:
            transform_glyph(g, glyf, fit_icon_transform(g, glyf, ICON_SCALE))
        lsb = g.xMin if g.numberOfContours > 0 else 0
        hmtx[gn] = (CELL_W, lsb)

    # Align font metrics with Menlo's line metrics used by Pulse.
    os2 = font["OS/2"]
    os2.sTypoAscender = 1901
    os2.sTypoDescender = -483
    os2.sTypoLineGap = 0
    os2.usWinAscent = CELL_Y_MAX
    os2.usWinDescent = -CELL_Y_MIN
    os2.achVendID = "PLSE"

    hhea = font["hhea"]
    hhea.ascent = 1901
    hhea.descent = -483
    hhea.lineGap = 0

    head = font["head"]
    head.created = FIXED_EPOCH
    head.modified = FIXED_EPOCH

    font["post"].formatType = 3.0
    set_clean_names(font)

    # Post-build invariant checks.
    final_cps = set(font.getBestCmap().keys())
    for lo, hi in EXCLUDED_RANGES:
        overlap = [cp for cp in final_cps if lo <= cp <= hi]
        if overlap:
            raise RuntimeError(f"Excluded range U+{lo:04X}..U+{hi:04X} leaked: {overlap[:5]}")
    for cp in final_cps:
        if not is_in_ranges(cp, allowed_ranges):
            raise RuntimeError(f"Unexpected codepoint leaked: U+{cp:04X}")
    bad_adv = [gn for gn, (w, _) in font["hmtx"].metrics.items() if w != CELL_W]
    if bad_adv:
        raise RuntimeError(f"Non-mono advance width on {bad_adv[:5]}")

    output_path.parent.mkdir(parents=True, exist_ok=True)
    buf = io.BytesIO()
    font.save(buf, reorderTables=True)
    data = buf.getvalue()
    output_path.write_bytes(data)

    sha = hashlib.sha256(data).hexdigest()
    print(f"Wrote {output_path} ({len(data)} bytes, {len(final_cps)} glyphs, sha256={sha})")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).resolve().parents[2] / "assets" / "fonts" / "PulseSymbols-Regular.ttf",
    )
    parser.add_argument("--input", type=Path, help="Local NerdFontsSymbolsOnly.tar.xz (SHA-256 still verified)")
    parser.add_argument("--cache", type=Path, help="Optional directory to cache the downloaded archive")
    args = parser.parse_args()

    src_bytes = load_source_ttf(args.input, args.cache)
    build_font(src_bytes, args.output)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
