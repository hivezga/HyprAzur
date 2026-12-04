#!/usr/bin/env python3
"""HyprAzur hardware profile: what CPU and GPUs this machine has, and the
settings that suit them.

Detection reads sysfs only (never lspci: reading PCI config space wakes a
runtime-suspended laptop GPU). From the profile it generates:
  ~/.local/state/hyprazur/settings/hardware.env   session variables for the GPU that drives
                                                  the displays (video decode, GL vendor,
                                                  shader cache), sourced by uwsm at login
  ~/.config/<browser>-flags.conf                  a managed block for Chromium-based browsers
                                                  (GPU video decoding on NVIDIA)

Usage: hardware.py detect            the profile as JSON
       hardware.py plan              profile + what would be applied (JSON)
       hardware.py apply             write the files above; JSON result
"""

import json
import os
import re
import shutil
import sys
from pathlib import Path

HOME = Path.home()
STATE = HOME / ".local/state/hyprazur"
OUT = STATE / "settings"
CONFIG = HOME / ".config"
PCI = Path("/sys/bus/pci/devices")
BLOCK_START = "# >>> HyprAzur (System Settings > Graphics & Hardware) >>>"
BLOCK_END = "# <<< HyprAzur <<<"

VENDORS = {"0x10de": "nvidia", "0x1002": "amd", "0x8086": "intel"}


def run_first(cmd: list[str]) -> str:
    import subprocess
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout
        return out.strip().splitlines()[0].strip() if out.strip() else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def read(path: Path, default: str = "") -> str:
    try:
        return path.read_text().strip()
    except OSError:
        return default


# ---------------------------------------------------------------------- names --

_pci_names: dict | None = None


def pci_names() -> dict:
    """(vendor, device) -> name from the hwdata PCI database."""
    global _pci_names
    if _pci_names is not None:
        return _pci_names
    _pci_names = {}
    for path in ("/usr/share/hwdata/pci.ids", "/usr/share/misc/pci.ids"):
        try:
            text = Path(path).read_text(errors="replace")
        except OSError:
            continue
        vendor = None
        for line in text.splitlines():
            if not line or line.startswith("#"):
                continue
            if not line.startswith("\t"):
                m = re.match(r"^([0-9a-f]{4})\s+(.*)$", line)
                vendor = m.group(1) if m else None
                if vendor and vendor in ("10de", "1002", "8086"):
                    _pci_names[(vendor, None)] = m.group(2)
                elif vendor:
                    vendor = None
            elif vendor and not line.startswith("\t\t"):
                m = re.match(r"^\t([0-9a-f]{4})\s+(.*)$", line)
                if m:
                    _pci_names[(vendor, m.group(1))] = m.group(2)
        break
    return _pci_names


def gpu_name(vendor_id: str, device_id: str) -> str:
    v, d = vendor_id[2:], device_id[2:]
    name = pci_names().get((v, d), "")
    # "AD104 [GeForce RTX 4070 Ti]" -> "GeForce RTX 4070 Ti"
    m = re.search(r"\[([^\]]+)\]\s*$", name)
    return m.group(1) if m else (name or f"GPU {v}:{d}")


# ----------------------------------------------------------------------- gpus --

def gpus() -> list:
    out = []
    for dev in sorted(PCI.glob("*")):
        if not read(dev / "class").startswith("0x03"):
            continue
        vendor_id = read(dev / "vendor")
        device_id = read(dev / "device")
        vendor = VENDORS.get(vendor_id, "other")
        driver = Path(os.readlink(dev / "driver")).name if (dev / "driver").exists() else ""
        g = {
            "slot": dev.name, "vendor": vendor, "vendorId": vendor_id, "deviceId": device_id,
            "name": gpu_name(vendor_id, device_id), "driver": driver,
            "bootVga": read(dev / "boot_vga") == "1",
            "card": "", "renderNode": "", "vramGiB": 0, "integrated": False,
        }
        drm = dev / "drm"
        if drm.is_dir():
            for node in drm.iterdir():
                if node.name.startswith("card"):
                    g["card"] = "/dev/dri/" + node.name
                elif node.name.startswith("renderD"):
                    g["renderNode"] = "/dev/dri/" + node.name
        vram = read(dev / "mem_info_vram_total")
        if vram.isdigit():
            g["vramGiB"] = round(int(vram) / 2**30, 1)
        if vendor == "intel":
            # Arc discrete cards (Alchemist/Battlemage) vs. integrated graphics.
            g["integrated"] = not re.match(r"0x(56|e2|e3)", device_id)
        elif vendor == "amd":
            # APUs carve out a little memory; discrete cards have gigabytes.
            if g["vramGiB"]:
                g["integrated"] = g["vramGiB"] < 4
            else:
                g["integrated"] = "Radeon Graphics" in g["name"] or ("Vega" in g["name"] and "Mobile" in g["name"])
        if vendor == "nvidia":
            g["proprietary"] = driver == "nvidia"
            g["gsp"] = int(device_id, 16) >= 0x1E00          # Turing and newer run the GSP firmware
            g["driverVersion"] = read(Path("/sys/module/nvidia/version"))
            # "NVIDIA UNIX Open Kernel Module ..." for the open modules.
            g["openModules"] = "open kernel module" in read(Path("/proc/driver/nvidia/version")).lower()
            g["modeset"] = read(Path("/sys/module/nvidia_drm/parameters/modeset")) == "Y"
            # nvidia-smi would wake a runtime-suspended (laptop) GPU just to read its memory size.
            asleep = read(dev / "power/runtime_status") == "suspended"
            if g["proprietary"] and not asleep and shutil.which("nvidia-smi"):
                mib = run_first(["nvidia-smi", f"--id={dev.name.lower()}", "--query-gpu=memory.total", "--format=csv,noheader,nounits"])
                if mib.isdigit():
                    g["vramGiB"] = round(int(mib) / 1024)
        out.append(g)
    return out


def display_gpu(gs: list) -> dict | None:
    """The GPU that drives the displays: the boot VGA device, else the first one."""
    return next((g for g in gs if g["bootVga"]), gs[0] if gs else None)


# ------------------------------------------------------------------------ cpu --

def cpu() -> dict:
    info = read(Path("/proc/cpuinfo"))
    model = (re.search(r"^model name\s*:\s*(.*)$", info, re.M) or [None, ""])[1]
    vendor = (re.search(r"^vendor_id\s*:\s*(.*)$", info, re.M) or [None, ""])[1]
    # Newer kernels list cpb under "power management", older ones under "flags".
    flags = ((re.search(r"^flags\s*:\s*(.*)$", info, re.M) or [None, ""])[1] + " " +
             (re.search(r"^power management\s*:\s*(.*)$", info, re.M) or [None, ""])[1]).split()
    threads = os.cpu_count() or 1
    cores = len({(read(p / "topology/physical_package_id"), read(p / "topology/core_id"))
                 for p in Path("/sys/devices/system/cpu").glob("cpu[0-9]*") if (p / "topology").is_dir()}) or threads
    l3 = {read(p) for p in Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cache/index3/shared_cpu_list")}
    x3d = "X3D" in model
    x3d_dev = next(Path("/sys/bus/platform/drivers/amd_x3d_vcache").glob("AMDI*"), None) \
        if Path("/sys/bus/platform/drivers/amd_x3d_vcache").is_dir() else None
    return {
        "vendor": "amd" if vendor == "AuthenticAMD" else "intel" if vendor == "GenuineIntel" else vendor,
        "model": re.sub(r"\s+", " ", model).strip(), "cores": cores, "threads": threads,
        "ccds": max(1, len(l3)),                          # L3 groups ≈ CCDs on Ryzen
        "x3d": x3d, "x3dDualCcd": x3d and len(l3) > 1,
        "x3dMode": read(x3d_dev / "amd_x3d_mode") if x3d_dev else "",
        # Intel hybrid (P- and E-cores) shows up as two PMUs.
        "hybrid": Path("/sys/devices/cpu_core").is_dir() and Path("/sys/devices/cpu_atom").is_dir(),
        "pstate": read(Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver")),
        "boost": "cpb" in flags or "ida" in flags,
    }


def browsers() -> list:
    """Installed Chromium-based browsers and the flags file their launcher reads."""
    known = [("brave-origin", "brave-origin-flags.conf"), ("brave", "brave-flags.conf"),
             ("chromium", "chromium-flags.conf"), ("google-chrome-stable", "chrome-flags.conf"),
             ("microsoft-edge-stable", "microsoft-edge-stable-flags.conf"), ("vivaldi-stable", "vivaldi-stable.conf"),
             ("helium-browser", "helium-browser-flags.conf"), ("thorium-browser", "thorium-flags.conf")]
    out = []
    for cmd, default_file in known:
        path = shutil.which(cmd)
        if not path:
            continue
        flags_file = default_file
        try:
            script = Path(path).read_text(errors="replace")[:20000]
            m = re.search(r"([\w.-]+-flags\.conf|[\w.-]+\.conf)", script)
            if m:
                flags_file = m.group(1)
        except (OSError, UnicodeDecodeError):
            pass
        out.append({"command": cmd, "flagsFile": str(CONFIG / flags_file)})
    return out


def va_present(driver: str) -> bool:
    # Tests name the installed VA-API drivers instead of looking at this machine.
    if "HYPRAZUR_HW_VA" in os.environ:
        return driver in os.environ["HYPRAZUR_HW_VA"].split(",")
    return Path(f"/usr/lib/dri/{driver}_drv_video.so").exists()


def is_laptop() -> bool:
    return any(Path("/sys/class/power_supply").glob("BAT*"))


def detect() -> dict:
    # Tests describe a machine in a JSON file instead of reading this one's sysfs.
    if os.environ.get("HYPRAZUR_HW_PROFILE"):
        return json.loads(Path(os.environ["HYPRAZUR_HW_PROFILE"]).read_text())
    gs = gpus()
    disp = display_gpu(gs)
    dgpu = next((g for g in gs if not g["integrated"] and g is not disp), None)
    mem = read(Path("/proc/meminfo"))
    kb = int((re.search(r"MemTotal:\s+(\d+)", mem) or [None, "0"])[1])
    return {
        "cpu": cpu(), "gpus": gs,
        "display": disp["slot"] if disp else "",
        # Hybrid = the screens run on integrated graphics and a stronger GPU is there for
        # offloading (laptops). A desktop with monitors on its NVIDIA card is not hybrid,
        # even when the CPU has graphics too (Ryzen 7000+).
        "hybrid": len(gs) > 1 and bool(disp and disp["integrated"]),
        "offloadGpu": dgpu["slot"] if dgpu else "",
        "laptop": is_laptop(),
        "memoryGiB": round(kb / 2**20),
        "browsers": browsers(),
    }


# ---------------------------------------------------------------------- plan --

def settings() -> dict:
    """The hardware.* settings (System Settings > Graphics & Hardware)."""
    try:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        from settings import effective_flat, flatten, load_schema, load_user
        schema = load_schema()
        eff = effective_flat(flatten(load_user(), schema), schema)
        return {k.split(".", 1)[1]: v for k, v in eff.items() if k.startswith("hardware.")}
    except Exception:
        return {"sessionEnv": True, "shaderCache": True, "browserVideo": True}


def plan(profile: dict | None = None, opts: dict | None = None) -> dict:
    p = profile or detect()
    o = opts if opts is not None else settings()
    gs = {g["slot"]: g for g in p["gpus"]}
    disp = gs.get(p["display"])
    env: dict[str, str] = {}
    why: dict[str, str] = {}
    va_driver, va_package = "", ""
    warnings: list[str] = []

    if o.get("sessionEnv", True) and disp:
        if disp["vendor"] == "nvidia" and disp.get("proprietary"):
            va_driver, va_package = "nvidia", "libva-nvidia-driver"
            if va_present("nvidia"):
                env["LIBVA_DRIVER_NAME"] = "nvidia"
                why["LIBVA_DRIVER_NAME"] = "Video decoding through NVIDIA's VA-API driver"
            env["__GLX_VENDOR_LIBRARY_NAME"] = "nvidia"
            why["__GLX_VENDOR_LIBRARY_NAME"] = "OpenGL apps use NVIDIA's driver"
        elif disp["vendor"] == "amd":
            va_driver, va_package = "radeonsi", "mesa"
            env["LIBVA_DRIVER_NAME"] = "radeonsi"
            env["VDPAU_DRIVER"] = "radeonsi"
            why["LIBVA_DRIVER_NAME"] = why["VDPAU_DRIVER"] = "Video decoding through Mesa (AMD)"
        elif disp["vendor"] == "intel":
            if Path("/usr/lib/dri/iHD_drv_video.so").exists() or not Path("/usr/lib/dri/i965_drv_video.so").exists():
                va_driver, va_package = "iHD", "intel-media-driver"
            else:
                va_driver, va_package = "i965", "libva-intel-driver"
            env["LIBVA_DRIVER_NAME"] = va_driver
            why["LIBVA_DRIVER_NAME"] = "Video decoding through Intel's media driver"
        # NVIDIA's VA-API driver: the direct backend works from Kepler to Lovelace; its EGL
        # backend is broken on driver 525 and later (nvidia-vaapi-driver README).
        nv = next((g for g in p["gpus"] if g["vendor"] == "nvidia" and g.get("proprietary")), None)
        if nv and va_present("nvidia"):
            env["NVD_BACKEND"] = "direct"
            why["NVD_BACKEND"] = "How NVIDIA's video decoder reaches the GPU"
    if o.get("shaderCache", True):
        if any(g["vendor"] == "nvidia" and g.get("proprietary") for g in p["gpus"]):
            env["__GL_SHADER_DISK_CACHE_SIZE"] = "12000000000"
            why["__GL_SHADER_DISK_CACHE_SIZE"] = "12 GB shader cache: fewer recompiles and stutters in games"
        if any(g["vendor"] in ("amd", "intel") for g in p["gpus"]):
            env["MESA_SHADER_CACHE_MAX_SIZE"] = "12G"
            why["MESA_SHADER_CACHE_MAX_SIZE"] = "12 GB shader cache: fewer recompiles and stutters in games"

    va_installed = not va_driver or va_present(va_driver)
    if va_driver and not va_installed:
        warnings.append(f"Video decoding needs the {va_package} package (not installed).")
    for g in p["gpus"]:
        if g["vendor"] == "nvidia" and g.get("proprietary") and not g.get("modeset", True):
            warnings.append("The NVIDIA driver runs without kernel modesetting (nvidia_drm.modeset=1), "
                            "which Hyprland needs: add it to your kernel command line.")

    # Chromium: NVIDIA's VA-API decoder is off unless asked for (measured on Chromium 154:
    # 1080p60 H.264/VP9/AV1 went from ~40% of a core to ~8%, picture intact).
    features = []
    if o.get("browserVideo", True) and disp and disp["vendor"] == "nvidia" and disp.get("proprietary") and va_installed:
        features.append("VaapiOnNvidiaGPUs")

    offload = gs.get(p["offloadGpu"])

    # Steam launch options for this machine: performance mode while playing, the newest
    # DLSS on RTX cards (CachyOS's dlss-swapper), the dedicated GPU on hybrid laptops.
    rtx = any(g["vendor"] == "nvidia" and g.get("proprietary") and "RTX" in g["name"] for g in p["gpus"])
    launch = ["game-performance"] if shutil.which("game-performance") else []
    if rtx and shutil.which("dlss-swapper"):
        launch.append("dlss-swapper")
    if offload and p["hybrid"]:
        launch.append("prime-run" if offload["vendor"] == "nvidia" else "env DRI_PRIME=1")

    # Browsers already running keep their old flags until restarted.
    running = []
    for b in p["browsers"]:
        args = [read(Path(f"/proc/{pid}/cmdline")).replace("\0", " ") for pid in os.listdir("/proc") if pid.isdigit()]
        mine = [a for a in args if b["command"] in a.split(" ")[0] or f"/{b['command']}" in a.split(" ")[0]]
        if mine:
            has = all(any(f in a for a in mine) for f in features)
            stale = [f for f in ("VaapiOnNvidiaGPUs",) if f not in features and any(f in a for a in mine)]
            running.append({"command": b["command"], "needsRestart": not has or bool(stale)})

    return {
        "profile": p, "env": env, "envWhy": why, "warnings": warnings,
        "vaapi": {"driver": va_driver, "package": va_package, "installed": va_installed},
        "browserFeatures": features,
        "runningBrowsers": running,
        "gaming": {"rtx": rtx, "dlssSwapper": bool(shutil.which("dlss-swapper")), "launch": " ".join(launch + ["%command%"])},
        "offload": ({"gpu": offload["name"], "vendor": offload["vendor"],
                     "command": "prime-run" if offload["vendor"] == "nvidia" else "env DRI_PRIME=1",
                     "installed": offload["vendor"] != "nvidia" or bool(shutil.which("prime-run"))}
                    if offload and p["hybrid"] else None),
    }


# --------------------------------------------------------------------- apply --

def write_if_changed(path: Path, text: str) -> bool:
    if path.exists() and path.read_text() == text:
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text)
    tmp.replace(path)
    return True


def flags_block(path: Path, features: list[str]) -> tuple[bool, str]:
    """Put (or remove) HyprAzur's block in a browser flags file. Chromium honors only the last
    --enable-features line, so ours (written last) also carries yours from the same file."""
    text = path.read_text() if path.exists() else ""
    own = re.sub(re.escape(BLOCK_START) + r".*?" + re.escape(BLOCK_END) + r"\n?", "", text, flags=re.S)
    theirs = []
    for line in own.splitlines():
        m = re.match(r"^\s*--enable-features=(\S+)", line)
        if m:
            theirs += m.group(1).split(",")
    merged = list(dict.fromkeys(theirs + features))
    new = own.rstrip("\n")
    if features:
        new = (new + "\n" if new else "") + f"{BLOCK_START}\n--enable-features={','.join(merged)}\n{BLOCK_END}"
    new = new + "\n" if new else ""
    if new == text:
        return False, "unchanged"
    if not new.strip():
        path.unlink(missing_ok=True)
        return True, "removed"
    write_if_changed(path, new)
    return True, "written"


def offload_apps() -> list[str]:
    """Desktop entries that ask for the powerful GPU (PrefersNonDefaultGPU / KDE's RunOnDiscreteGpu)."""
    ids = []
    for d in (HOME / ".local/share/applications", Path("/usr/share/applications"),
              Path("/var/lib/flatpak/exports/share/applications"), HOME / ".local/share/flatpak/exports/share/applications"):
        for f in d.glob("*.desktop") if d.is_dir() else []:
            try:
                text = f.read_text(errors="replace")
            except OSError:
                continue
            if re.search(r"^(PrefersNonDefaultGPU|X-KDE-RunOnDiscreteGpu)=true\s*$", text, re.M):
                ids.append(f.name[:-len(".desktop")])
    return sorted(set(ids))


def apply() -> dict:
    pl = plan()
    lines = ["# Generated by System Settings > Graphics & Hardware (hyprazur hardware) — edits are overwritten.",
             "# Sourced by ~/.local/share/hyprazur/default/uwsm/env at login; takes effect at the next login."]
    for k, v in pl["env"].items():
        lines.append(f"# {pl['envWhy'].get(k, '')}")
        lines.append(f"export {k}={v}")
    env_changed = write_if_changed(OUT / "hardware.env", "\n".join(lines) + "\n")
    browsers_out = []
    for b in pl["profile"]["browsers"]:
        changed, what = flags_block(Path(b["flagsFile"]), pl["browserFeatures"])
        browsers_out.append({**b, "changed": changed, "result": what})
    # Remember what was applied, for the Settings page.
    # Remember what was applied, for the Settings page and the launcher (dGPU offload on hybrid laptops).
    offload = pl["offload"] if pl["offload"] and settings().get("offloadApps", True) and pl["offload"]["installed"] else None
    write_if_changed(OUT / "hardware.json", json.dumps({
        "env": pl["env"], "browserFeatures": pl["browserFeatures"],
        "offloadCommand": offload["command"].split() if offload else [],
        "offloadApps": offload_apps() if offload else [],
    }, indent=2) + "\n")
    return {"ok": True, "relogin": env_changed, "browsers": browsers_out, "env": pl["env"],
            "restartBrowser": [b["command"] for b in browsers_out if b["changed"]]}


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "detect"
    if cmd == "detect":
        print(json.dumps(detect()))
    elif cmd == "plan":
        print(json.dumps(plan()))
    elif cmd == "apply":
        print(json.dumps(apply()))
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
