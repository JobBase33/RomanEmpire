"""Turns a raw building image into game art: removes a flat background if
the image has no transparency, crops tight, and saves a PNG.

    python3 tools/cutout.py <source image> <output png>

Used to import art exported from Canva. Images that already have a
transparent background are only cropped.
"""
import sys
from PIL import Image, ImageDraw, ImageFilter


def cut(src: str, dst: str, tolerance: int = 14) -> None:
    im = Image.open(src).convert("RGBA")
    w, h = im.size
    if im.getextrema()[3][0] == 255:  # fully opaque: knock out the flat background
        rgb = im.convert("RGB")
        marker = (255, 0, 255)
        for corner in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1), (w // 2, 0), (0, h // 2), (w - 1, h // 2), (w // 2, h - 1)]:
            if rgb.getpixel(corner) != marker:
                ImageDraw.floodfill(rgb, corner, marker, thresh=tolerance)
        mask = Image.new("L", (w, h), 255)
        mask.putdata([0 if p == marker else 255 for p in rgb.getdata()])
        # Soften the edge slightly so no hard fringe of background colour is left.
        mask = mask.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.6))
        im.putalpha(mask)
    box = im.getchannel("A").point(lambda a: 255 if a > 16 else 0).getbbox()
    if box:
        im = im.crop(box)
    im.save(dst)


if __name__ == "__main__":
    cut(sys.argv[1], sys.argv[2])
