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
       theme.py list <themes_dir>...        (JSON summary of every theme)
"""

import json
import re
import sys
import tomllib
from pathlib import Path

HEX = re.compile(r"^#?[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$")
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


def load_palette(theme_dir: Path, with_settings: bool = False) -> dict[str, str]:
    raw = tomllib.loads((theme_dir / "colors.toml").read_text())
    c = {k: (norm(v) if isinstance(v, str) else v) for k, v in raw.items() if not isinstance(v, dict)}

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
            if (theme_dir / name).is_file():
                # A theme's hand-written file beats the template.
                (out_dir / name).write_text((theme_dir / name).read_text())
                continue
            text = TOKEN.sub(lambda m: resolve(c, m.group(1)), tpl.read_text())
            (out_dir / name).write_text(text)
    (out_dir / "colors.json").write_text(json.dumps(c, indent=2) + "\n")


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
            out.append({"name": d.name, "mode": c.get("mode", "dark"), "colors": {k: c[k] for k in keys}, "preview": preview})
    return json.dumps(out)


def main(argv: list[str]) -> int:
    if len(argv) >= 4 and argv[1] == "render":
        render(Path(argv[2]), Path(argv[3]), [Path(p) for p in argv[4:]])
        return 0
    if len(argv) >= 2 and argv[1] == "list":
        print(list_json([Path(p) for p in argv[2:]]))
        return 0
    if len(argv) == 3 and argv[1] == "colors":
        print(json.dumps(load_palette(Path(argv[2])), indent=2))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
