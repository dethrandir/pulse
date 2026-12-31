#!/usr/bin/env python3
"""Join screenshots into one labelled contact sheet: sheet.py OUT.png SHOT.png..."""
import os
import sys

from PIL import Image, ImageDraw

if len(sys.argv) < 3:
    sys.exit(__doc__)
out, paths = sys.argv[1], sys.argv[2:]
images = [Image.open(p).convert("RGB") for p in paths]
columns = 2 if len(images) > 1 else 1
w = max(i.width for i in images)
h = max(i.height for i in images)
label, gap = 16, 6
rows = (len(images) + columns - 1) // columns
sheet = Image.new("RGB", (columns * w + (columns - 1) * gap, rows * (h + label)), (90, 90, 90))
draw = ImageDraw.Draw(sheet)
for n, (path, image) in enumerate(zip(paths, images)):
    x, y = (n % columns) * (w + gap), (n // columns) * (h + label)
    draw.text((x + 4, y + 2), os.path.basename(path), fill=(255, 255, 255))
    sheet.paste(image, (x, y + label))
sheet.save(out)
