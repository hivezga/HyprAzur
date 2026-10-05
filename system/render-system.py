#!/usr/bin/env python3
"""Render the login screen (SDDM), boot splash (Plymouth) and boot menu (Limine)
for a HyprAzur theme into a staging folder. Runs as your user; system/apply.sh
then installs the result with sudo.

Usage: render-system.py <theme_dir> <out_dir> [--wallpaper FILE]

  out/sddm/hyprazur/       the SDDM theme with this theme's colors and background
  out/plymouth/hyprazur/   the Plymouth theme with this theme's colors and logo
  out/limine.png           boot menu wallpaper
  out/limine-colors.json   boot menu colors (for limine-theme.py)
"""
import json
import re
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "lib"))
sys.path.insert(0, str(HERE / "assets"))

from theme import load_palette  # noqa: E402
import build  # noqa: E402


def strip(color: str) -> str:
    return color.lstrip("#")[:6].lower()


def plymouth_rgb(color: str) -> str:
    h = strip(color)
    return ", ".join(f"{int(h[i:i + 2], 16) / 255:.3f}" for i in (0, 2, 4))


def main(argv: list[str]) -> int:
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    theme_dir, out = Path(argv[1]), Path(argv[2])
    wallpaper = None
    if "--wallpaper" in argv:
        wallpaper = Path(argv[argv.index("--wallpaper") + 1])
    if wallpaper is None:
        bgs = sorted(p for p in (theme_dir / "backgrounds").glob("*") if p.is_file()) if (theme_dir / "backgrounds").is_dir() else []
        wallpaper = bgs[0] if bgs else None
    c = load_palette(theme_dir)
    if out.exists():
        shutil.rmtree(out)

    # SDDM: the QML reads colors and the background from theme.conf.
    sddm = out / "sddm/hyprazur"
    shutil.copytree(HERE / "sddm/hyprazur", sddm)
    build.wallpaper(sddm / "background.jpg", (2560, 1440), blur=0, dim=0.9, src=wallpaper)
    build.logo(sddm / "logo.png", colors=c)
    conf = (sddm / "theme.conf").read_text()
    for key, value in {
        "background_color": c["background"], "foreground": c["foreground"], "foreground_dim": c["light_foreground"],
        "accent": c["accent"], "error": c["red"], "surface": "#cc" + strip(c["dark_background"]),
    }.items():
        conf = re.sub(rf"^{key}=.*$", f"{key}={value}", conf, flags=re.M)
    (sddm / "theme.conf").write_text(conf)

    # Plymouth: background gradient, text colors, logo and progress dot.
    ply = out / "plymouth/hyprazur"
    shutil.copytree(HERE / "plymouth/hyprazur", ply)
    build.logo(ply / "logo.png", colors=c)
    script = (ply / "hyprazur.script").read_text()
    script = re.sub(r"SetBackgroundTopColor\([^)]*\);.*", f"SetBackgroundTopColor({plymouth_rgb(c['background'])});", script)
    script = re.sub(r"SetBackgroundBottomColor\([^)]*\);.*", f"SetBackgroundBottomColor({plymouth_rgb(c['dark_background'])});", script)
    script = script.replace("Image.Text(text, 0.83, 0.78, 0.67, 1", f"Image.Text(text, {plymouth_rgb(c['foreground'])}, 1")
    script = script.replace("Image.Text(bullet_text, 0.5, 0.73, 0.70, 1", f"Image.Text(bullet_text, {plymouth_rgb(c['accent'])}, 1")
    script = script.replace("Image.Text(text, 0.62, 0.66, 0.63, 1", f"Image.Text(text, {plymouth_rgb(c['light_foreground'])}, 1")
    (ply / "hyprazur.script").write_text(script)
    from PIL import Image
    dot = Image.new("RGBA", (14, 14), (0, 0, 0, 0))
    from PIL import ImageDraw
    ImageDraw.Draw(dot).ellipse((0, 0, 13, 13), fill=build.rgb(c["accent"]) + (255,))
    dot.save(ply / "dot.png")

    # Limine.
    build.wallpaper(out / "limine.png", (1920, 1080), blur=0, dim=0.55, src=wallpaper)
    palette = ";".join(strip(c[k]) for k in ("background", "red", "green", "yellow", "blue", "magenta", "cyan", "foreground"))
    bright = ";".join(strip(c[k]) for k in ("muted", "bright_red", "bright_green", "bright_yellow", "bright_blue", "bright_magenta", "bright_cyan", "bright_foreground"))
    (out / "limine-colors.json").write_text(json.dumps({
        "backdrop": strip(c["background"]), "interface_branding_color": strip(c["accent"]),
        "term_background": "30" + strip(c["darker_background"]), "term_foreground": strip(c["foreground"]),
        "term_background_bright": strip(c["background"]), "term_foreground_bright": strip(c["foreground"]),
        "term_palette": palette, "term_palette_bright": bright,
    }, indent=2) + "\n")
    print(f"rendered {theme_dir.name} into {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
