#!/usr/bin/env python3
"""Generate the 1024x1024 App Icon (full-bleed, no alpha) with Pillow."""
import math
from PIL import Image, ImageDraw, ImageFilter

S = 2048  # supersample, downscale to 1024 at the end

# Diagonal gradient background: deep navy -> teal
top = (10, 18, 43)
bottom = (8, 92, 110)
img = Image.new("RGB", (S, S))
px = img.load()
for y in range(S):
    for x in range(0, S, 4):
        t = (x + y) / (2 * S)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        for dx in range(4):
            px[x + dx, y] = c

# Soft glow behind the gear
glow = Image.new("RGB", (S, S), (0, 0, 0))
gd = ImageDraw.Draw(glow)
gd.ellipse([S * 0.18, S * 0.18, S * 0.82, S * 0.82], fill=(0, 90, 110))
glow = glow.filter(ImageFilter.GaussianBlur(180))
img = Image.blend(img, Image.blend(img, glow, 0.55), 0.8)
d = ImageDraw.Draw(img, "RGBA")

cx = cy = S // 2

# Gear teeth
teeth = 9
r_out, r_in = S * 0.335, S * 0.255
pts = []
for i in range(teeth * 4):
    ang = (i / (teeth * 4)) * 2 * math.pi
    r = r_out if (i % 4) in (0, 1) else r_in
    pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
d.polygon(pts, fill=(240, 248, 255, 255))
d.ellipse([cx - r_in, cy - r_in, cx + r_in, cy + r_in], fill=(240, 248, 255, 255))

# Dark centre disc
r_c = S * 0.185
d.ellipse([cx - r_c, cy - r_c, cx + r_c, cy + r_c], fill=(11, 32, 56, 255))
d.ellipse([cx - r_c, cy - r_c, cx + r_c, cy + r_c], outline=(45, 212, 191, 255), width=int(S * 0.012))

# Pulse / activity line across the centre
w = S * 0.135
pulse = [
    (cx - w, cy),
    (cx - w * 0.45, cy),
    (cx - w * 0.22, cy - S * 0.075),
    (cx + w * 0.05, cy + S * 0.085),
    (cx + w * 0.30, cy - S * 0.045),
    (cx + w * 0.48, cy),
    (cx + w, cy),
]
d.line(pulse, fill=(45, 212, 191, 255), width=int(S * 0.028), joint="curve")
for x, y in (pulse[0], pulse[-1]):
    r = S * 0.016
    d.ellipse([x - r, y - r, x + r, y + r], fill=(45, 212, 191, 255))

# Four module dots in the corners (apps / processes / battery / device)
for fx, fy in [(0.145, 0.145), (0.855, 0.145), (0.145, 0.855), (0.855, 0.855)]:
    x, y, r = S * fx, S * fy, S * 0.026
    d.ellipse([x - r, y - r, x + r, y + r], fill=(125, 211, 252, 200))

img = img.resize((1024, 1024), Image.LANCZOS)
out = "JiongToolbox/Assets.xcassets/AppIcon.appiconset/icon-1024.png"
img.save(out)
print("wrote", out, img.size, img.mode)
