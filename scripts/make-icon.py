# Draws the Kuralmark logo: the Tamil letter கு ("ku", for kural, voice) with sound waves, on the brand
# gradient. Needs Pillow built with Raqm (for Tamil shaping) and NumPy, and the Noto Sans Tamil ExtraBold
# font (SIL Open Font License), for example from the @fontsource/noto-sans-tamil package.
#   python3 scripts/make-icon.py FONT assets/AppIcon.png            the 1024 px picture
#   python3 scripts/make-icon.py FONT assets/AppIcon.png icon.ico   also a Windows icon
import math
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops, ImageFont

FONT = sys.argv[1]
K = 4
S = 1024 * K
STOPS = [(0, (251, 146, 60)), (0.5, (225, 29, 72)), (1, (109, 40, 217))]


def grad(size, stops):
    w, h = size
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    t = x / w * 0.45 + y / h * 0.55
    out = np.zeros((h, w, 3), np.float32)
    for j in range(len(stops) - 1):
        t0, c0 = stops[j]
        t1, c1 = stops[j + 1]
        u = np.clip((t - t0) / (t1 - t0), 0, 1)[..., None]
        sel = ((t >= t0) & (t <= t1))[..., None]
        out = np.where(sel, np.array(c0) + (np.array(c1) - np.array(c0)) * u, out)
    return Image.fromarray(out.astype(np.uint8), "RGB")


def solid(level, alpha):
    return Image.merge("RGBA", [Image.new("L", (S, S), level)] * 3 + [alpha])


# The rounded square, its shadow and a soft highlight at the top
m, R = 100 * K, 185 * K
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([m, m, S - m, S - m], radius=R, fill=255)
icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ImageDraw.Draw(shadow).rounded_rectangle([m, m + 16 * K, S - m, S - m + 16 * K], radius=R, fill=(40, 0, 30, 110))
icon.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(24 * K)))
icon.paste(grad((S, S), STOPS), (0, 0), mask)
hl = Image.new("L", (S, S), 0)
ImageDraw.Draw(hl).ellipse([m - 200 * K, m - 520 * K, S - m + 200 * K, S // 2 - 40 * K], fill=30)
icon.alpha_composite(solid(255, ImageChops.multiply(hl.filter(ImageFilter.GaussianBlur(60 * K)), mask)))

# The letter and the sound waves, in white
fg = Image.new("L", (S, S), 0)
d = ImageDraw.Draw(fg)
font = ImageFont.truetype(FONT, 400 * K, layout_engine=ImageFont.Layout.RAQM)
text = "கு"
box = d.textbbox((0, 0), text, font=font, language="ta")
cx, cy = 405 * K, 520 * K
d.text((cx - (box[0] + box[2]) / 2, cy - (box[1] + box[3]) / 2), text, font=font, fill=255, language="ta")

ax, ay, half, w = 560 * K, 520 * K, 42, 30 * K
for r in (150, 225, 300):
    r *= K
    d.arc([ax - r, ay - r, ax + r, ay + r], start=-half, end=half, fill=255, width=w)
    for a in (-half, half):
        rr = r - w / 2
        x, y = ax + rr * math.cos(math.radians(a)), ay + rr * math.sin(math.radians(a))
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=255)

drop = fg.filter(ImageFilter.GaussianBlur(14 * K)).point(lambda v: int(v * 0.28))
icon.alpha_composite(solid(60, drop), (0, 10 * K))
icon.alpha_composite(solid(255, fg))

out = icon.resize((1024, 1024), Image.LANCZOS)
out.save(sys.argv[2])
if len(sys.argv) > 3:
    out.save(sys.argv[3], sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
