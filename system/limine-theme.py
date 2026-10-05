#!/usr/bin/env python3
"""Add (or refresh) HyprAzur's theme block at the top of /boot/limine.conf.

Run as root by system/apply.sh. Only global appearance options are written,
between marker comments; boot entries are left to limine-entry-tool. The
wallpaper path carries its BLAKE2B hash, which CachyOS's config verification
(ENABLE_VERIFICATION=yes) expects. The caller re-enrolls the config afterwards.
"""
import hashlib
import shutil
import sys
from pathlib import Path

CONF = Path("/boot/limine.conf")
WALLPAPER_SRC = Path(sys.argv[1])
WALLPAPER_DST = Path("/boot/hyprazur-limine.png")
BEGIN, END = "# >>> HyprAzur theme >>>", "# <<< HyprAzur theme <<<"


def main() -> int:
    shutil.copyfile(WALLPAPER_SRC, WALLPAPER_DST)
    digest = hashlib.blake2b(WALLPAPER_DST.read_bytes()).hexdigest()

    block = f"""{BEGIN}
wallpaper: boot():/{WALLPAPER_DST.name}#{digest}
wallpaper_style: stretched
backdrop: 2d353b
interface_branding: HyprAzur
interface_branding_color: 7fbbb3
term_background: 30181d20
term_foreground: d3c6aa
term_background_bright: 2d353b
term_foreground_bright: d3c6aa
term_palette: 2d353b;e67e80;a7c080;dbbc7f;7fbbb3;d699b6;83c092;d3c6aa
term_palette_bright: 475258;e67e80;a7c080;dbbc7f;7fbbb3;d699b6;83c092;d3c6aa
term_margin: 64
{END}
"""
    text = CONF.read_text()
    if BEGIN in text and END in text:
        start = text.index(BEGIN)
        end = text.index(END) + len(END)
        text = text[:start] + text[end:].lstrip("\n")
    CONF.write_text(block + "\n" + text)
    print(f"    themed {CONF} (wallpaper {WALLPAPER_DST}, blake2b {digest[:12]}…)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
