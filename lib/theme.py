#!/usr/bin/env python3
"""HyprAzur theme renderer.

Reads a theme's colors.toml (Omarchy-compatible schema), derives missing
colors, and renders every *.tpl template into the current-theme directory.

Template tokens:
  {{ key }}              "#rrggbb"
  {{ key_strip }}        "rrggbb"
  {{ key_rgb }}          "r,g,b"
  {{ mix a b 35% }}      a blended toward b (also mix_strip / mix_rgb)
  {{ hypr_gradient key fallback }}   Hyprland Lua color value (string or gradient table)

System Settings tokens (lib/settings.py): {{ font_ui }} {{ font_ui_size }}
{{ font_mono }} {{ font_mono_size }}; the accent and icon theme can be overridden too.

Usage: theme.py render <theme_dir> <out_dir> <template_dir>...
       theme.py colors <theme_dir>          (print resolved palette as JSON)
       theme.py overrides <theme_dir> <template_dir>...   (the theme's own config files, one per line)
       theme.py list <themes_dir>...        (JSON summary of every theme)
       theme.py save <theme_dir> '<json>' [<base_theme_dir>]   (custom theme: colors.toml + preview)
       theme.py from-image <image> [dark|light]                (a palette taken from a picture)
"""

import colorsys
import json
import re
import shutil
import subprocess
import sys
import tomllib
from pathlib import Path

HEX = re.compile(r"^#?[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$")
# One word of a color spec in colors.toml: hex, rgb()/rgba(), another palette key, or a
# gradient angle ("rgba(26a269ee) accent 45deg"). Anything else is refused: palette values
# end up inside Hyprland's Lua config, so a theme must never be able to smuggle code in.
SPEC_WORD = re.compile(r"#?[0-9a-fA-F]{6}([0-9a-fA-F]{2})?|rgba?\((?:[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?|\s*\d{1,3}\s*,\s*\d{1,3}\s*,\s*\d{1,3}\s*(?:,\s*[\d.]+\s*)?)\)|[a-z][a-z0-9_]*|-?\d+(?:\.\d+)?deg")
# Files a theme may ship to replace a rendered template. They're code (hyprlock and starship
# run commands, hyprland.lua is Lua), so only built-in themes and ones you trust use them.
TRUST_MARK = ".hyprazur-trusted"
TOKEN = re.compile(r"\{\{\s*([^}]+?)\s*\}\}")


def norm(color: str) -> str:
    color = color.strip()
    if HEX.match(color):
        return "#" + color.lstrip("#")[:6].lower()
    return color


def to_rgb(color: str) -> tuple[int, int, int]:
    h = color.lstrip("#")
    if not re.fullmatch(r"[0-9a-fA-F]{6}([0-9a-fA-F]{2})?", h):
        raise ValueError(f"not a hex color: {color}")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def mix(a: str, b: str, amount: float) -> str:
    ra, rb = to_rgb(a), to_rgb(b)
    return "#" + "".join(f"{round(x * (1 - amount) + y * amount):02x}" for x, y in zip(ra, rb))


def parse_amount(text: str) -> float:
    return float(text.rstrip("%")) / 100 if text.endswith("%") else float(text)


def settings_tokens() -> dict:
    """Fonts / accent / icon overrides from System Settings (empty if unavailable)."""
    try:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from settings import theme_tokens
        return theme_tokens()
    except Exception:
        return {}


def check_value(key: str, value):
    """A palette value as safe text, or ValueError (see SPEC_WORD)."""
    if isinstance(value, bool) or not isinstance(value, (str, int, float)):
        raise ValueError(f"{key}: not a color")
    if not isinstance(value, str):
        return value
    if not re.fullmatch(r"[a-z][a-z0-9_]*", key):
        raise ValueError(f"{key}: not a palette key name")
    words = value.split()
    if not words or len(value) > 200 or not all(SPEC_WORD.fullmatch(w) for w in words):
        raise ValueError(f"{key}: not a color: {value!r}")
    return norm(value)


def built_in_themes() -> Path:
    return Path(__file__).resolve().parent.parent / "themes"


def trusted(theme_dir: Path) -> bool:
    """Built-in themes, and ones you marked with `hyprazur theme trust <name>`."""
    real = theme_dir.resolve()
    return real.is_relative_to(built_in_themes().resolve()) or (theme_dir / TRUST_MARK).is_file()


def load_palette(theme_dir: Path, with_settings: bool = False) -> dict[str, str]:
    raw = tomllib.loads((theme_dir / "colors.toml").read_text())
    c = {k: check_value(k, v) for k, v in raw.items() if not isinstance(v, dict)}

    def default(key, value):
        if key not in c or c[key] in ("", None):
            c[key] = value

    # Legacy colorN aliases (alacritty-style palettes).
    legacy = {"color0": "black", "color1": "red", "color2": "green", "color3": "yellow", "color4": "blue",
              "color5": "magenta", "color6": "cyan", "color7": "white", "color9": "bright_red",
              "color10": "bright_green", "color11": "bright_yellow", "color12": "bright_blue",
              "color13": "bright_magenta", "color14": "bright_cyan"}
    for src, dst in legacy.items():
        if src in c and dst not in c:
            c[dst] = c[src]
    if "purple" in c:
        default("magenta", c["purple"])
    if "bright_purple" in c:
        default("bright_magenta", c["bright_purple"])

    default("mode", "dark")
    default("light_foreground", c.get("color7", c["foreground"]))
    default("bright_foreground", c.get("color15", c["foreground"]))
    default("lighter_background", c.get("color0", c["background"]))
    default("dark_foreground", c.get("color8", c["foreground"]))
    default("muted", c.get("color8", c["dark_foreground"]))
    default("selection", c.get("selection_background", c.get("color8", c["background"])))
    default("selection_background", c["selection"])
    default("selection_foreground", c["bright_foreground"])
    default("accent", c.get("blue", c["foreground"]))
    default("orange", c.get("yellow", c["foreground"]))
    default("brown", mix(c["orange"], "#000000", 0.5))
    default("dark_background", mix(c["background"], "#000000", 0.25))
    default("darker_background", mix(c["background"], "#000000", 0.5))
    for name in ("red", "yellow", "green", "cyan", "blue", "magenta"):
        default(name, c["accent"])
        default("bright_" + name, mix(c[name], "#ffffff", 0.2))
    c["cursor"] = c["bright_foreground"]
    c["theme_type"] = c["mode"]
    # Non-color helpers for templates.
    c["icon_theme"] = "Papirus-Light" if c["mode"] == "light" else "Papirus-Dark"
    c["theme_dir"] = str(Path.home() / ".local/state/hyprazur/current/theme")
    # Defaults for the settings tokens, so templates render without settings.py too.
    c.update({"font_ui": "Noto Sans", "font_ui_size": "11", "font_mono": "JetBrainsMono Nerd Font", "font_mono_size": "11",
              "mangohud_position": "top-left", "mangohud_font_size": "20", "mangohud_alpha": "0.6",
              "mangohud_toggle": "Shift_R+F12", "mangohud_fps_limit": "",
              "mangohud_metrics": "gpu_stats\ngpu_temp\ncpu_stats\ncpu_temp\nvram\nram\nfps\nframetime\nframe_timing"})
    if with_settings:
        tokens = settings_tokens()
        accent = tokens.pop("accent_override", "")
        if accent and accent in c:
            c["accent"] = c[accent]
        icon = tokens.pop("icon_theme_override", "")
        if icon:
            c["icon_theme"] = icon
        c.update(tokens)
    return c


def hypr_color(value: str) -> str:
    value = norm(value)
    if value.startswith("#"):
        return f'"rgb({value[1:]})"'
    return f'"{value}"'


def hypr_gradient(c: dict, key: str, fallback: str) -> str:
    spec = c.get(key) or c.get(fallback) or fallback
    # A fallback may itself be a multi-color spec such as "accent green 45deg".
    colors, angle = [], None
    for part in str(spec).split():
        if re.fullmatch(r"-?\d+(\.\d+)?deg", part):
            angle = part[:-3]
        else:
            colors.append(hypr_color(c.get(part, part)))
    if len(colors) <= 1:
        return colors[0] if colors else hypr_color(str(spec))
    out = "{ colors = { " + ", ".join(colors) + " }"
    if angle:
        out += f", angle = {angle}"
    return out + " }"


def resolve(c: dict, expr: str) -> str:
    parts = expr.split()
    head = parts[0]
    if head in ("mix", "mix_strip", "mix_rgb") and len(parts) == 4:
        value = mix(c[parts[1]], c[parts[2]], parse_amount(parts[3]))
        return value[1:] if head == "mix_strip" else ",".join(map(str, to_rgb(value))) if head == "mix_rgb" else value
    if head == "hypr_gradient":
        return hypr_gradient(c, parts[1], " ".join(parts[2:]) or "accent")
    if head in c:
        return str(c[head])
    for suffix in ("_strip", "_rgb"):
        if head.endswith(suffix) and head[: -len(suffix)] in c:
            value = c[head[: -len(suffix)]]
            return value[1:] if suffix == "_strip" else ",".join(map(str, to_rgb(value)))
    raise KeyError(f"unknown template token: {expr}")


def render(theme_dir: Path, out_dir: Path, template_dirs: list[Path]) -> None:
    c = load_palette(theme_dir, with_settings=True)
    out_dir.mkdir(parents=True, exist_ok=True)
    own_files = trusted(theme_dir)
    seen = set()
    # Earlier template dirs win (user overrides first).
    for tdir in template_dirs:
        if not tdir.is_dir():
            continue
        for tpl in sorted(tdir.glob("*.tpl")):
            name = tpl.name[:-4]
            if name in seen:
                continue
            seen.add(name)
            if own_files and (theme_dir / name).is_file():
                # A (trusted) theme's hand-written file beats the template.
                (out_dir / name).write_text((theme_dir / name).read_text())
                continue
            text = TOKEN.sub(lambda m: resolve(c, m.group(1)), tpl.read_text())
            (out_dir / name).write_text(text)
    (out_dir / "colors.json").write_text(json.dumps(c, indent=2) + "\n")


def overrides(theme_dir: Path, template_dirs: list[Path]) -> list[str]:
    """Files in a theme that would replace rendered templates (what `theme trust` approves)."""
    names = {t.name[:-4] for d in template_dirs if d.is_dir() for t in d.glob("*.tpl")}
    return sorted(n for n in names if (theme_dir / n).is_file())


def list_json(dirs: list[Path]) -> str:
    """Name, mode, key colors and preview image of every theme (user dirs first)."""
    seen, out = set(), []
    for base in dirs:
        if not base.is_dir():
            continue
        for d in sorted(base.iterdir()):
            if d.name in seen or not (d / "colors.toml").is_file():
                continue
            seen.add(d.name)
            try:
                c = load_palette(d)
            except Exception:
                continue
            keys = ("background", "foreground", "accent", "red", "green", "yellow", "blue", "magenta")
            # colors.json-style summary for the theme picker
            preview = next((str(d / n) for n in ("preview.png", "preview.jpg") if (d / n).is_file()), "")
            if not preview:
                bgs = sorted(p for p in (d / "backgrounds").glob("*") if p.is_file()) if (d / "backgrounds").is_dir() else []
                preview = str(bgs[0]) if bgs else ""
            # Themes in the first directory (~/.config/hyprazur/themes) are yours: editable.
            out.append({"name": d.name, "mode": c.get("mode", "dark"), "colors": {k: c[k] for k in keys}, "preview": preview,
                        "custom": base == dirs[0] and len(dirs) > 1})
    return json.dumps(out)


# ------------------------------------------------------------- custom themes --

# What a custom theme stores, in colors.toml order. Shades left empty are derived.
THEME_KEYS = ["mode", "accent", "selection", "muted",
              "background", "dark_background", "darker_background", "lighter_background",
              "foreground", "light_foreground",
              "red", "orange", "yellow", "green", "cyan", "blue", "magenta"]


def save(theme_dir: Path, data: dict, base: Path | None = None) -> dict:
    """Write a custom theme (colors.toml, preview.png); borrow the base theme's wallpapers if it has none."""
    lines = [f"# Made with System Settings > Appearance > Create a theme."]
    for key in THEME_KEYS:
        value = data.get(key)
        if key == "mode":
            lines += [f'mode = "{"light" if value == "light" else "dark"}"', ""]
            continue
        if value in (None, ""):
            continue
        if not HEX.match(str(value)):
            raise ValueError(f"{key}: not a color: {value}")
        lines.append(f'{key} = "{norm(str(value))}"')
    theme_dir.mkdir(parents=True, exist_ok=True)
    (theme_dir / "colors.toml").write_text("\n".join(lines) + "\n")
    bgs = theme_dir / "backgrounds"
    if not bgs.exists() and base and (base / "backgrounds").is_dir():
        bgs.symlink_to((base / "backgrounds").absolute())
    make_preview(theme_dir)
    return {"ok": True, "dir": str(theme_dir)}


def make_preview(theme_dir: Path) -> None:
    """A small picture of the palette for the theme picker: a window on the background, accent and colors."""
    c = load_palette(theme_dir)
    if not shutil.which("magick"):
        return
    bar = ["-fill", c["dark_background"], "-draw", "rectangle 0,0 320,22"]
    win = ["-fill", c["lighter_background"], "-draw", "roundrectangle 24,40 296,176 10,10",
           "-fill", c["accent"], "-draw", "roundrectangle 40,56 132,68 4,4",
           "-fill", c["foreground"], "-draw", "roundrectangle 40,80 250,88 3,3",
           "-fill", c["light_foreground"], "-draw", "roundrectangle 40,98 220,104 3,3",
           "-fill", c["light_foreground"], "-draw", "roundrectangle 40,112 190,118 3,3",
           "-fill", c["accent"], "-draw", "roundrectangle 210,146 282,166 8,8"]
    dots = []
    for i, key in enumerate(["red", "orange", "yellow", "green", "cyan", "blue", "magenta"]):
        x = 40 + i * 20
        dots += ["-fill", c[key], "-draw", f"circle {x},156 {x + 6},156"]
    subprocess.run(["magick", "-size", "320x200", f"xc:{c['background']}"] + bar + win + dots + [str(theme_dir / "preview.png")],
                   capture_output=True, timeout=20)


def from_image(image: Path, mode: str = "dark") -> dict:
    """A palette from a picture: background and text from its dominant tone, the accent from its
    most striking color, and the terminal colors from its hues (made up where it has none)."""
    out = subprocess.run(["magick", str(image) + "[0]", "-resize", "200x200", "-colors", "32", "-format", "%c", "histogram:info:-"],
                         capture_output=True, text=True, timeout=60).stdout
    swatches = []
    for line in out.splitlines():
        m = re.search(r"^\s*(\d+):.*?(#[0-9A-Fa-f]{6})", line)
        if m:
            r, g, b = to_rgb(m.group(2))
            h, l, sat = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
            swatches.append({"n": int(m.group(1)), "h": h * 360, "l": l, "s": sat})
    if not swatches:
        raise ValueError("couldn't read colors from that picture")
    total = sum(w["n"] for w in swatches)
    dark = mode != "light"

    def hex_of(h, l, sat):
        r, g, b = colorsys.hls_to_rgb((h % 360) / 360, max(0, min(1, l)), max(0, min(1, sat)))
        return "#" + "".join(f"{round(x * 255):02x}" for x in (r, g, b))

    # Base tone: the most common color, toned way down.
    base = max(swatches, key=lambda w: w["n"])
    tint = min(base["s"], 0.35)
    bg = (base["h"], 0.13 if dark else 0.95, tint * 0.6)
    # Accent: colorful and reasonably common.
    vivid = [w for w in swatches if w["s"] > 0.25 and 0.2 < w["l"] < 0.85] or swatches
    acc = max(vivid, key=lambda w: w["s"] * (0.3 + w["n"] / total) ** 0.5)
    text_l = 0.70 if dark else 0.42          # lightness for colors read against the background
    sat_avg = sum(w["s"] * w["n"] for w in vivid) / max(1, sum(w["n"] for w in vivid))

    def hue_color(target):
        close = [w for w in vivid if min(abs(w["h"] - target), 360 - abs(w["h"] - target)) < 28 and w["s"] > 0.2]
        if close:
            w = max(close, key=lambda w: w["n"])
            return hex_of(w["h"], text_l, max(0.45, min(0.75, w["s"])))
        return hex_of(target, text_l, max(0.45, min(0.7, sat_avg)))

    palette = {
        "mode": "dark" if dark else "light",
        "background": hex_of(*bg),
        "dark_background": hex_of(bg[0], bg[1] - 0.04 if dark else bg[1] - 0.04, bg[2]),
        "darker_background": hex_of(bg[0], bg[1] - 0.07 if dark else bg[1] - 0.08, bg[2]),
        "lighter_background": hex_of(bg[0], bg[1] + 0.06 if dark else bg[1] - 0.06, bg[2]),
        "foreground": hex_of(bg[0], 0.86 if dark else 0.2, min(0.25, tint)),
        "light_foreground": hex_of(bg[0], 0.66 if dark else 0.38, min(0.2, tint)),
        "muted": hex_of(bg[0], 0.32 if dark else 0.7, min(0.2, tint)),
        "selection": hex_of(bg[0], 0.24 if dark else 0.84, bg[2]),
        "accent": hex_of(acc["h"], text_l, max(0.5, min(0.8, acc["s"]))),
    }
    for name, target in (("red", 0), ("orange", 28), ("yellow", 48), ("green", 110), ("cyan", 175), ("blue", 215), ("magenta", 300)):
        palette[name] = hue_color(target)
    return palette


def main(argv: list[str]) -> int:
    if len(argv) >= 4 and argv[1] == "save":
        print(json.dumps(save(Path(argv[2]), json.loads(argv[3]), Path(argv[4]) if len(argv) > 4 else None)))
        return 0
    if len(argv) >= 3 and argv[1] == "from-image":
        print(json.dumps(from_image(Path(argv[2]), argv[3] if len(argv) > 3 else "dark")))
        return 0
    if len(argv) >= 4 and argv[1] == "render":
        render(Path(argv[2]), Path(argv[3]), [Path(p) for p in argv[4:]])
        return 0
    if len(argv) >= 2 and argv[1] == "list":
        print(list_json([Path(p) for p in argv[2:]]))
        return 0
    if len(argv) >= 3 and argv[1] == "overrides":
        print("\n".join(overrides(Path(argv[2]), [Path(p) for p in argv[3:]])))
        return 0
    if len(argv) == 3 and argv[1] == "colors":
        print(json.dumps(load_palette(Path(argv[2])), indent=2))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
