#!/usr/bin/env python3
"""Draws the app icon: assets/icon.png and apps/macos/AppIcon.icns. Needs Pillow."""
import pathlib
from PIL import Image, ImageDraw
root = pathlib.Path(__file__).parent.parent
S = 2048
im = Image.new("RGBA", (S, S))
d = ImageDraw.Draw(im)
d.rounded_rectangle((200, 200, S-200, S-200), 370, fill="#14213D")
w, gap, mid = 116, 84, 1024
hs = [260, 620, 920, 480]
x = 1024 - (len(hs)*w + len(hs)*gap + 60)/2
for h in hs:
    d.rounded_rectangle((x, mid-h/2, x+w, mid+h/2), w/2, fill="#FFFFFF"); x += w+gap
d.rounded_rectangle((x+10, mid-460, x+70, mid+460), 30, fill="#FCA311")  # the text cursor
im = im.resize((1024, 1024), Image.LANCZOS)
(root/"assets").mkdir(exist_ok=True)
im.save(root/"assets/icon.png"); im.save(root/"apps/macos/AppIcon.icns")
