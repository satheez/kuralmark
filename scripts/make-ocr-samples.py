"""Makes the pictures that the self-tests read text from: shared/tests/ocr/scan.png (one page, slightly
tilted and blurred, like a phone photo of a printed page) and scan.pdf (two scanned pages).

    python3 scripts/make-ocr-samples.py TAMIL_FONT LATIN_FONT

for example Noto Sans Tamil and Noto Sans (both Regular). Needs Pillow with Raqm (for Tamil shaping). The words are in shared/tests/ocr/pages.json.
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont, features

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "shared" / "tests" / "ocr"


class Fonts:
    """Draws Latin letters with one font and everything else with the Tamil one."""

    def __init__(self, tamil, latin, size):
        self.tamil = ImageFont.truetype(tamil, size, layout_engine=ImageFont.Layout.RAQM)
        self.latin = ImageFont.truetype(latin, size, layout_engine=ImageFont.Layout.RAQM)

    def runs(self, text):
        runs = []
        for ch in text:
            font = self.latin if ch.isascii() and ch.isalnum() else self.tamil
            if runs and runs[-1][1] is font:
                runs[-1][0] += ch
            else:
                runs.append([ch, font])
        return runs

    def getlength(self, text):
        return sum(font.getlength(part) for part, font in self.runs(text))

    def draw(self, draw, xy, text, fill):
        x, y = xy
        for part, font in self.runs(text):
            draw.text((x, y), part, font=font, fill=fill)
            x += font.getlength(part)


def page(text, fonts, size=34, width=1400, height=1000):
    font = Fonts(*fonts, size)
    img = Image.new("L", (width, height), 255)
    draw = ImageDraw.Draw(img)
    y = 90
    for para in text.split("\n\n"):
        for line in para.split("\n"):
            words, current = line.split(" "), ""
            for word in words:
                trial = (current + " " + word).strip()
                if font.getlength(trial) > width - 180 and current:
                    font.draw(draw, (90, y), current, fill=20)
                    y += int(size * 1.75)
                    current = word
                else:
                    current = trial
            font.draw(draw, (90, y), current, fill=20)
            y += int(size * 1.75)
        y += int(size * 1.2)
    return img


def scanned(img):
    return img.rotate(0.8, resample=Image.BICUBIC, fillcolor=255).filter(ImageFilter.GaussianBlur(0.7))


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    if not features.check("raqm"):
        sys.exit("Pillow was built without Raqm, so Tamil letters wouldn't join up correctly.")
    pages = json.loads((OUT / "pages.json").read_text(encoding="utf-8"))["pages"]
    images = [scanned(page(p, sys.argv[1:3])) for p in pages]
    images[0].save(OUT / "scan.png", optimize=True)
    images[0].save(OUT / "scan.pdf", save_all=True, append_images=images[1:], resolution=150, quality=80)
    print("Made", OUT / "scan.png", "and", OUT / "scan.pdf")


main()
