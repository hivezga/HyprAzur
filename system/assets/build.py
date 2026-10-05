#!/usr/bin/env python3
"""Generate HyprAzur's boot/login assets (Plymouth logo, Limine + SDDM wallpapers).

Run from anywhere: python3 system/assets/build.py
The shipped assets use themes/everforest (the default theme); system/render-system.py
calls logo() and wallpaper() with another theme's colors and wallpaper.
"""
import sys
import tomllib
from pathlib import Path

from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
THEME = REPO / "themes" / "everforest"
FONT = "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-ExtraBold.ttf"
DROPLET = ""  # Hyprland logo glyph in Nerd Fonts

c = tomllib.loads((THEME / "colors.toml").read_text())
DEFAULT_WALLPAPER = next((THEME / "backgrounds").iterdir())


def rgb(hex_color):
    h = hex_color.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def logo(path, size=320, colors=None):
    """Droplet glyph above the HyprAzur wordmark, transparent background."""
    colors = colors or c
    img = Image.new("RGBA", (size * 2, size + size // 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    glyph = ImageFont.truetype(FONT, size // 2)
    word = ImageFont.truetype(FONT, size // 6)
    gw = d.textbbox((0, 0), DROPLET, font=glyph)
    d.text(((img.width - (gw[2] - gw[0])) / 2 - gw[0], 10), DROPLET, font=glyph, fill=rgb(colors["accent"]))
    ww = d.textbbox((0, 0), "HyprAzur", font=word)
    d.text(((img.width - (ww[2] - ww[0])) / 2 - ww[0], size * 0.72), "HyprAzur", font=word, fill=rgb(colors["foreground"]))
    img = img.crop(img.getbbox())
    img.save(path)


def wallpaper(path, size, blur=0, dim=0.75, src=None):
    img = Image.open(src or DEFAULT_WALLPAPER).convert("RGB")
    # Cover-crop to the target aspect ratio.
    tw, th = size
    scale = max(tw / img.width, th / img.height)
    img = img.resize((round(img.width * scale), round(img.height * scale)), Image.LANCZOS)
    left, top = (img.width - tw) // 2, (img.height - th) // 2
    img = img.crop((left, top, left + tw, top + th))
    if blur:
        img = img.filter(ImageFilter.GaussianBlur(blur))
    img = ImageEnhance.Brightness(img).enhance(dim)
    img.save(path, optimize=True)


def main():
    logo(HERE / "logo.png")
    wallpaper(HERE / "limine.png", (1920, 1080), blur=0, dim=0.55)
    wallpaper(HERE / "login.jpg", (2560, 1440), blur=0, dim=0.9)
    print("wrote", ", ".join(p.name for p in sorted(HERE.glob("*.*")) if p.suffix in (".png", ".jpg")))


if __name__ == "__main__":
    sys.exit(main())
