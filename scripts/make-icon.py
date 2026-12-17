# Draws the Kuralmark logo: a speech bubble with sound bars, on the brand gradient. Needs Pillow and NumPy.
#   python3 scripts/make-icon.py assets/AppIcon.png            the 1024 px picture
#   python3 scripts/make-icon.py assets/AppIcon.png icon.ico   also a Windows icon
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

K = 4
S = 1024 * K
STOPS = [(0, (15, 118, 110)), (0.55, (37, 99, 235)), (1, (124, 58, 237))]


def grad(size, stops):
    w, h = size
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    t = x / w * 0.55 + y / h * 0.45
    out = np.zeros((h, w, 3), np.float32)
    for j in range(len(stops) - 1):
        t0, c0 = stops[j]
        t1, c1 = stops[j + 1]
        u = np.clip((t - t0) / (t1 - t0), 0, 1)[..., None]
        sel = ((t >= t0) & (t <= t1))[..., None]
        out = np.where(sel, np.array(c0) + (np.array(c1) - np.array(c0)) * u, out)
    return Image.fromarray(out.astype(np.uint8), "RGB")


bg = grad((S, S), STOPS)
m, R = 100 * K, 185 * K
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([m, m, S - m, S - m], radius=R, fill=255)
icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([m, m + 16 * K, S - m, S - m + 16 * K], radius=R, fill=(0, 20, 50, 110))
icon.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(24 * K)))
icon.paste(bg, (0, 0), mask)

# A soft highlight at the top
hl = Image.new("L", (S, S), 0)
ImageDraw.Draw(hl).ellipse([m - 200 * K, m - 520 * K, S - m + 200 * K, S // 2 - 40 * K], fill=28)
hl = ImageChops.multiply(hl.filter(ImageFilter.GaussianBlur(60 * K)), mask)
icon.alpha_composite(Image.merge("RGBA", (Image.new("L", (S, S), 255),) * 3 + (hl,)))

# The speech bubble, with its tail at the bottom left
bubble = Image.new("L", (S, S), 0)
d = ImageDraw.Draw(bubble)
bx0, by0, bx1, by1 = 230 * K, 250 * K, 794 * K, 700 * K
d.rounded_rectangle([bx0, by0, bx1, by1], radius=150 * K, fill=255)
d.polygon([(330 * K, 640 * K), (300 * K, 830 * K), (470 * K, 690 * K)], fill=255)
bubble = bubble.filter(ImageFilter.GaussianBlur(1.5 * K))
drop = Image.new("RGBA", (S, S), (0, 0, 0, 0))
drop.putalpha(bubble.point(lambda v: v * 0.35))
icon.alpha_composite(drop.filter(ImageFilter.GaussianBlur(18 * K)), (0, 10 * K))
white = Image.new("RGBA", (S, S), (255, 255, 255, 0))
white.putalpha(bubble)
icon.alpha_composite(white)

# Sound bars inside the bubble, in the gradient
bars = Image.new("L", (S, S), 0)
d = ImageDraw.Draw(bars)
heights = [110, 220, 300, 190, 120]
w, gap = 52 * K, 34 * K
total = len(heights) * w + (len(heights) - 1) * gap
x = (bx0 + bx1) // 2 - total // 2
cy = (by0 + by1) // 2
for h in heights:
    h *= K
    d.rounded_rectangle([x, cy - h // 2, x + w, cy + h // 2], radius=w // 2, fill=255)
    x += w + gap
ink = grad((S, S), STOPS).convert("RGBA")
ink.putalpha(bars)
icon.alpha_composite(ink)

out = icon.resize((1024, 1024), Image.LANCZOS)
out.save(sys.argv[1])
if len(sys.argv) > 2:
    out.save(sys.argv[2], sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
