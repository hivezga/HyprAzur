//! Hardware profile: what CPU and GPUs this machine has, and the settings that suit them.
//!
//! Detection reads sysfs only (never lspci: reading PCI config space wakes a
//! runtime-suspended laptop GPU). From the profile it generates:
//!   ~/.local/state/hyprazur/settings/hardware.env   session variables for the GPU that drives
//!                                                   the displays (video decode, GL vendor,
//!                                                   shader cache), sourced by uwsm at login
//!   ~/.config/<browser>-flags.conf                  a managed block for Chromium-based browsers
//!                                                   (GPU video decoding on NVIDIA)

use crate::{paths, py, settings, sys, Res};
use regex::Regex;
use serde_json::{json, Map, Value};
use std::collections::{BTreeSet, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::LazyLock;

const USAGE: &str = "\
Usage: hardware detect            the profile as JSON
       hardware plan              profile + what would be applied (JSON)
       hardware apply             write the files above; JSON result";

const BLOCK_START: &str = "# >>> HyprAzur (System Settings > Graphics & Hardware) >>>";
const BLOCK_END: &str = "# <<< HyprAzur <<<";
const PCI: &str = "/sys/bus/pci/devices";
const CPUS: &str = "/sys/devices/system/cpu";

fn re(pattern: &str) -> Regex {
    Regex::new(pattern).expect("built-in pattern")
}

static PCI_VENDOR: LazyLock<Regex> = LazyLock::new(|| re(r"^([0-9a-f]{4})\s+(.*)$"));
static PCI_DEVICE: LazyLock<Regex> = LazyLock::new(|| re(r"^\t([0-9a-f]{4})\s+(.*)$"));
static BRACKETED: LazyLock<Regex> = LazyLock::new(|| re(r"\[([^\]]+)\]\s*$"));
static INTEL_ARC: LazyLock<Regex> = LazyLock::new(|| re(r"^0x(56|e2|e3)"));
static CPU_DIR: LazyLock<Regex> = LazyLock::new(|| re(r"^cpu[0-9]"));
static SPACES: LazyLock<Regex> = LazyLock::new(|| re(r"\s+"));
static FLAGS_FILE: LazyLock<Regex> = LazyLock::new(|| re(r"([\w.-]+-flags\.conf|[\w.-]+\.conf)"));
static OUR_BLOCK: LazyLock<Regex> = LazyLock::new(|| {
    re(&format!("(?s){}.*?{}\n?", regex::escape(BLOCK_START), regex::escape(BLOCK_END)))
});
static ENABLE_FEATURES: LazyLock<Regex> = LazyLock::new(|| re(r"^\s*--enable-features=(\S+)"));
static WANTS_DGPU: LazyLock<Regex> = LazyLock::new(|| re(r"(?m)^(PrefersNonDefaultGPU|X-KDE-RunOnDiscreteGpu)=true\s*$"));

/// A file's text without the whitespace around it ("" when it can't be read).
fn read(path: impl AsRef<Path>) -> String {
    fs::read(path).map(|b| String::from_utf8_lossy(&b).trim().to_string()).unwrap_or_default()
}

/// The first `(.*)` of a "name : value" line in /proc text.
fn field(text: &str, name: &str) -> String {
    let pattern = re(&format!(r"(?m)^{name}\s*:\s*(.*)$"));
    pattern.captures(text).map(|m| m[1].to_string()).unwrap_or_default()
}

fn entries(dir: impl AsRef<Path>) -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> = fs::read_dir(dir).into_iter().flatten().flatten().map(|e| e.path()).collect();
    found.sort();
    found
}

fn name_of(path: &Path) -> String {
    path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

/// What the plan needs to know about the machine beyond the profile. Tests answer these
/// themselves, so a plan doesn't depend on the PC the tests run on.
pub struct Machine {
    /// Is this VA-API driver installed?
    pub va: Box<dyn Fn(&str) -> bool>,
    /// Is this program installed?
    pub has: Box<dyn Fn(&str) -> bool>,
}

impl Machine {
    pub fn this() -> Self {
        Machine { va: Box::new(va_present), has: Box::new(|program| sys::which(program).is_some()) }
    }
}

// ----------------------------------------------------------------- names --

/// (vendor, device) -> name from the hwdata PCI database; a vendor's own name is under "".
fn pci_names() -> HashMap<(String, String), String> {
    let mut names = HashMap::new();
    for path in ["/usr/share/hwdata/pci.ids", "/usr/share/misc/pci.ids"] {
        let Ok(bytes) = fs::read(path) else { continue };
        let mut vendor: Option<String> = None;
        for line in String::from_utf8_lossy(&bytes).lines() {
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            if !line.starts_with('\t') {
                vendor = None;
                if let Some(m) = PCI_VENDOR.captures(line) {
                    if matches!(&m[1], "10de" | "1002" | "8086") {
                        names.insert((m[1].to_string(), String::new()), m[2].to_string());
                        vendor = Some(m[1].to_string());
                    }
                }
            } else if let (Some(v), false) = (&vendor, line.starts_with("\t\t")) {
                if let Some(m) = PCI_DEVICE.captures(line) {
                    names.insert((v.clone(), m[1].to_string()), m[2].to_string());
                }
            }
        }
        break;
    }
    names
}

fn gpu_name(names: &HashMap<(String, String), String>, vendor_id: &str, device_id: &str) -> String {
    let (v, d) = (vendor_id.get(2..).unwrap_or(""), device_id.get(2..).unwrap_or(""));
    let name = names.get(&(v.to_string(), d.to_string())).map(String::as_str).unwrap_or("");
    // "AD104 [GeForce RTX 4070 Ti]" -> "GeForce RTX 4070 Ti"
    match BRACKETED.captures(name) {
        Some(m) => m[1].to_string(),
        None if name.is_empty() => format!("GPU {v}:{d}"),
        None => name.to_string(),
    }
}

// ------------------------------------------------------------------ gpus --

fn gpus() -> Res<Vec<Value>> {
    let names = pci_names();
    let mut out = Vec::new();
    for dev in entries(PCI) {
        if !read(dev.join("class")).starts_with("0x03") {
            continue;
        }
        let slot = name_of(&dev);
        let vendor_id = read(dev.join("vendor"));
        let device_id = read(dev.join("device"));
        let vendor = match vendor_id.as_str() {
            "0x10de" => "nvidia",
            "0x1002" => "amd",
            "0x8086" => "intel",
            _ => "other",
        };
        let driver = fs::read_link(dev.join("driver")).map(|p| name_of(&p)).unwrap_or_default();
        let name = gpu_name(&names, &vendor_id, &device_id);
        let (mut card, mut render_node) = (String::new(), String::new());
        for node in fs::read_dir(dev.join("drm")).into_iter().flatten().flatten() {
            let node = node.file_name().to_string_lossy().into_owned();
            if node.starts_with("card") {
                card = format!("/dev/dri/{node}");
            } else if node.starts_with("renderD") {
                render_node = format!("/dev/dri/{node}");
            }
        }
        // Whole gigabytes are written "12", fractions "0.5", as before.
        let mut vram = Value::from(0);
        if let Ok(bytes) = read(dev.join("mem_info_vram_total")).parse::<u64>() {
            let gib = format!("{:.1}", bytes as f64 / 1073741824.0).parse::<f64>().unwrap_or(0.0);
            vram = Value::from(gib);
        }
        let vram_gib = vram.as_f64().unwrap_or(0.0);
        let integrated = match vendor {
            // Arc discrete cards (Alchemist/Battlemage) vs. integrated graphics.
            "intel" => !INTEL_ARC.is_match(&device_id),
            // APUs carve out a little memory; discrete cards have gigabytes.
            "amd" if vram_gib != 0.0 => vram_gib < 4.0,
            "amd" => name.contains("Radeon Graphics") || (name.contains("Vega") && name.contains("Mobile")),
            _ => false,
        };
        let mut g = Map::new();
        g.insert("slot".into(), slot.clone().into());
        g.insert("vendor".into(), vendor.into());
        g.insert("vendorId".into(), vendor_id.clone().into());
        g.insert("deviceId".into(), device_id.clone().into());
        g.insert("name".into(), name.into());
        g.insert("driver".into(), driver.clone().into());
        g.insert("bootVga".into(), (read(dev.join("boot_vga")) == "1").into());
        g.insert("card".into(), card.into());
        g.insert("renderNode".into(), render_node.into());
        g.insert("vramGiB".into(), vram);
        g.insert("integrated".into(), integrated.into());
        if vendor == "nvidia" {
            let proprietary = driver == "nvidia";
            let id = u32::from_str_radix(device_id.trim_start_matches("0x"), 16)
                .map_err(|_| format!("{slot}: can't read the device id"))?;
            g.insert("proprietary".into(), proprietary.into());
            g.insert("gsp".into(), (id >= 0x1E00).into()); // Turing and newer run the GSP firmware
            g.insert("driverVersion".into(), read("/sys/module/nvidia/version").into());
            // "NVIDIA UNIX Open Kernel Module ..." for the open modules.
            let open = read("/proc/driver/nvidia/version").to_lowercase().contains("open kernel module");
            g.insert("openModules".into(), open.into());
            g.insert("modeset".into(), (read("/sys/module/nvidia_drm/parameters/modeset") == "Y").into());
            // nvidia-smi would wake a runtime-suspended (laptop) GPU just to read its memory size.
            let asleep = read(dev.join("power/runtime_status")) == "suspended";
            if proprietary && !asleep && sys::which("nvidia-smi").is_some() {
                let args = [format!("--id={}", slot.to_lowercase()), "--query-gpu=memory.total".into(), "--format=csv,noheader,nounits".into()];
                let printed = sys::run("nvidia-smi", &args, 5).unwrap_or_default();
                let mib = printed.trim().lines().next().unwrap_or("").trim();
                if let Ok(mib) = mib.parse::<u64>() {
                    g.insert("vramGiB".into(), (py::round(mib as f64 / 1024.0) as u64).into());
                }
            }
        }
        out.push(Value::Object(g));
    }
    Ok(out)
}

// ------------------------------------------------------------------- cpu --

/// How many CPU threads are online ("0-15" or "0-3,8-11" in sysfs).
fn threads() -> u64 {
    let count: u64 = read(format!("{CPUS}/online"))
        .split(',')
        .filter_map(|range| {
            let (first, last) = range.split_once('-').unwrap_or((range, range));
            Some(last.trim().parse::<u64>().ok()? - first.trim().parse::<u64>().ok()? + 1)
        })
        .sum();
    count.max(1)
}

fn cpu() -> Value {
    let info = read("/proc/cpuinfo");
    let model = field(&info, "model name");
    let vendor = field(&info, "vendor_id");
    // Newer kernels list cpb under "power management", older ones under "flags".
    let flags = format!("{} {}", field(&info, "flags"), field(&info, "power management"));
    let flags: HashSet<&str> = flags.split_whitespace().collect();
    let threads = threads();
    let cpu_dirs: Vec<PathBuf> = entries(CPUS).into_iter().filter(|p| CPU_DIR.is_match(&name_of(p))).collect();
    let cores: HashSet<(String, String)> = cpu_dirs
        .iter()
        .filter(|p| p.join("topology").is_dir())
        .map(|p| (read(p.join("topology/physical_package_id")), read(p.join("topology/core_id"))))
        .collect();
    let l3: HashSet<String> = cpu_dirs
        .iter()
        .map(|p| p.join("cache/index3/shared_cpu_list"))
        .filter(|p| p.exists())
        .map(read)
        .collect();
    let x3d = model.contains("X3D");
    let x3d_dev = entries("/sys/bus/platform/drivers/amd_x3d_vcache").into_iter().find(|p| name_of(p).starts_with("AMDI"));
    json!({
        "vendor": match vendor.as_str() { "AuthenticAMD" => "amd", "GenuineIntel" => "intel", other => other },
        "model": SPACES.replace_all(&model, " ").trim(),
        "cores": if cores.is_empty() { threads } else { cores.len() as u64 },
        "threads": threads,
        "ccds": l3.len().max(1), // L3 groups ≈ CCDs on Ryzen
        "x3d": x3d,
        "x3dDualCcd": x3d && l3.len() > 1,
        "x3dMode": x3d_dev.map(|d| read(d.join("amd_x3d_mode"))).unwrap_or_default(),
        // Intel hybrid (P- and E-cores) shows up as two PMUs.
        "hybrid": Path::new("/sys/devices/cpu_core").is_dir() && Path::new("/sys/devices/cpu_atom").is_dir(),
        "pstate": read(format!("{CPUS}/cpu0/cpufreq/scaling_driver")),
        "boost": flags.contains("cpb") || flags.contains("ida"),
    })
}

/// Installed Chromium-based browsers and the flags file their launcher reads.
fn browsers() -> Vec<Value> {
    const KNOWN: [(&str, &str); 8] = [
        ("brave-origin", "brave-origin-flags.conf"), ("brave", "brave-flags.conf"),
        ("chromium", "chromium-flags.conf"), ("google-chrome-stable", "chrome-flags.conf"),
        ("microsoft-edge-stable", "microsoft-edge-stable-flags.conf"), ("vivaldi-stable", "vivaldi-stable.conf"),
        ("helium-browser", "helium-browser-flags.conf"), ("thorium-browser", "thorium-flags.conf"),
    ];
    let mut out = Vec::new();
    for (cmd, default_file) in KNOWN {
        let Some(path) = sys::which(cmd) else { continue };
        // The launcher is a small script that names its flags file.
        let script: String = sys::read_start(&path, 80_000).chars().take(20_000).collect();
        let flags_file = FLAGS_FILE.find(&script).map_or(default_file, |m| m.as_str());
        out.push(json!({"command": cmd, "flagsFile": paths::home().join(".config").join(flags_file).to_string_lossy()}));
    }
    out
}

fn va_present(driver: &str) -> bool {
    // Tests name the installed VA-API drivers instead of looking at this machine.
    if let Ok(installed) = std::env::var("HYPRAZUR_HW_VA") {
        return installed.split(',').any(|d| d == driver);
    }
    Path::new(&format!("/usr/lib/dri/{driver}_drv_video.so")).exists()
}

fn detect() -> Res<Value> {
    // Tests describe a machine in a JSON file instead of reading this one's sysfs.
    if let Some(file) = std::env::var_os("HYPRAZUR_HW_PROFILE").filter(|f| !f.is_empty()) {
        let text = fs::read_to_string(&file).map_err(|e| format!("{}: {e}", file.to_string_lossy()))?;
        return serde_json::from_str(&text).map_err(|e| format!("{}: {e}", file.to_string_lossy()));
    }
    let gs = gpus()?;
    // The GPU that drives the displays: the boot VGA device, else the first one.
    let disp = gs.iter().position(|g| g["bootVga"] == true).or(if gs.is_empty() { None } else { Some(0) });
    let dgpu = gs.iter().enumerate().find(|(i, g)| g["integrated"] == false && Some(*i) != disp).map(|(_, g)| g);
    let kb = read("/proc/meminfo")
        .lines()
        .find_map(|l| l.strip_prefix("MemTotal:")?.split_whitespace().next()?.parse::<f64>().ok())
        .unwrap_or(0.0);
    let slot = |g: Option<&Value>| g.and_then(|g| g["slot"].as_str()).unwrap_or("").to_string();
    Ok(json!({
        "cpu": cpu(),
        "display": slot(disp.map(|i| &gs[i])),
        // Hybrid = the screens run on integrated graphics and a stronger GPU is there for
        // offloading (laptops). A desktop with monitors on its NVIDIA card is not hybrid,
        // even when the CPU has graphics too (Ryzen 7000+).
        "hybrid": gs.len() > 1 && disp.is_some_and(|i| gs[i]["integrated"] == true),
        "offloadGpu": slot(dgpu),
        "laptop": entries("/sys/class/power_supply").iter().any(|p| name_of(p).starts_with("BAT")),
        "memoryGiB": py::round(kb / 1048576.0) as u64,
        "browsers": browsers(),
        "gpus": gs,
    }))
}

// ------------------------------------------------------------------ plan --

/// The hardware.* settings (System Settings > Graphics & Hardware).
fn options() -> Map<String, Value> {
    let read = || -> Res<Map<String, Value>> {
        let schema = settings::load_schema()?;
        let eff = settings::effective_flat(&settings::flatten(&settings::load_user()?, &schema, ""), &schema);
        Ok(eff.into_iter().filter_map(|(k, v)| Some((k.strip_prefix("hardware.")?.to_string(), v))).collect())
    };
    read().unwrap_or_else(|_| {
        ["sessionEnv", "shaderCache", "browserVideo"].into_iter().map(|k| (k.to_string(), Value::Bool(true))).collect()
    })
}

/// An option that is on unless it was switched off.
fn on(options: &Map<String, Value>, key: &str) -> bool {
    options.get(key).is_none_or(py::truthy)
}

fn is(v: &Value, key: &str) -> bool {
    v.get(key).is_some_and(py::truthy)
}

fn text<'a>(v: &'a Value, key: &str) -> &'a str {
    v.get(key).and_then(Value::as_str).unwrap_or("")
}

/// The command lines of every running process.
fn running_commands() -> Vec<String> {
    entries("/proc")
        .iter()
        .filter(|p| name_of(p).chars().all(|c| c.is_ascii_digit()))
        .map(|p| read(p.join("cmdline")).replace('\0', " "))
        .collect()
}

pub fn plan(p: &Value, o: &Map<String, Value>, machine: &Machine) -> Value {
    let no_gpus = Vec::new();
    let all = p["gpus"].as_array().unwrap_or(&no_gpus);
    let by_slot = |slot: &Value| all.iter().rev().find(|g| !slot.is_null() && g["slot"] == *slot);
    let nvidia = |g: &Value| g["vendor"] == "nvidia" && is(g, "proprietary");
    let disp = by_slot(&p["display"]);
    let mut env = Map::new();
    let mut why = Map::new();
    let mut set = |key: &str, value: &str, reason: &str| {
        env.insert(key.to_string(), value.into());
        why.insert(key.to_string(), reason.into());
    };
    let (mut va_driver, mut va_package) = ("", "");
    let mut warnings: Vec<String> = Vec::new();

    if let (true, Some(disp)) = (on(o, "sessionEnv"), disp) {
        if nvidia(disp) {
            (va_driver, va_package) = ("nvidia", "libva-nvidia-driver");
            if (machine.va)("nvidia") {
                set("LIBVA_DRIVER_NAME", "nvidia", "Video decoding through NVIDIA's VA-API driver");
            }
            set("__GLX_VENDOR_LIBRARY_NAME", "nvidia", "OpenGL apps use NVIDIA's driver");
        } else if disp["vendor"] == "amd" {
            (va_driver, va_package) = ("radeonsi", "mesa");
            set("LIBVA_DRIVER_NAME", "radeonsi", "Video decoding through Mesa (AMD)");
            set("VDPAU_DRIVER", "radeonsi", "Video decoding through Mesa (AMD)");
        } else if disp["vendor"] == "intel" {
            let dri = |name: &str| Path::new(&format!("/usr/lib/dri/{name}_drv_video.so")).exists();
            (va_driver, va_package) = if dri("iHD") || !dri("i965") { ("iHD", "intel-media-driver") } else { ("i965", "libva-intel-driver") };
            set("LIBVA_DRIVER_NAME", va_driver, "Video decoding through Intel's media driver");
        }
        // NVIDIA's VA-API driver: the direct backend works from Kepler to Lovelace; its EGL
        // backend is broken on driver 525 and later (nvidia-vaapi-driver README).
        if all.iter().any(nvidia) && (machine.va)("nvidia") {
            set("NVD_BACKEND", "direct", "How NVIDIA's video decoder reaches the GPU");
        }
    }
    if on(o, "shaderCache") {
        const WHY: &str = "12 GB shader cache: fewer recompiles and stutters in games";
        if all.iter().any(nvidia) {
            set("__GL_SHADER_DISK_CACHE_SIZE", "12000000000", WHY);
        }
        if all.iter().any(|g| g["vendor"] == "amd" || g["vendor"] == "intel") {
            set("MESA_SHADER_CACHE_MAX_SIZE", "12G", WHY);
        }
    }

    let va_installed = va_driver.is_empty() || (machine.va)(va_driver);
    if !va_installed {
        warnings.push(format!("Video decoding needs the {va_package} package (not installed)."));
    }
    for g in all {
        if nvidia(g) && g.get("modeset").is_some_and(|m| !py::truthy(m)) {
            warnings.push(
                "The NVIDIA driver runs without kernel modesetting (nvidia_drm.modeset=1), \
                 which Hyprland needs: add it to your kernel command line."
                    .into(),
            );
        }
    }

    // Chromium: NVIDIA's VA-API decoder is off unless asked for (measured on Chromium 154:
    // 1080p60 H.264/VP9/AV1 went from ~40% of a core to ~8%, picture intact).
    let mut features: Vec<&str> = Vec::new();
    if on(o, "browserVideo") && disp.is_some_and(nvidia) && va_installed {
        features.push("VaapiOnNvidiaGPUs");
    }

    let hybrid = is(p, "hybrid");
    let offload = by_slot(&p["offloadGpu"]).filter(|_| hybrid);
    let offload_command = |g: &Value| if g["vendor"] == "nvidia" { "prime-run" } else { "env DRI_PRIME=1" };

    // Steam launch options for this machine: performance mode while playing, the newest
    // DLSS on RTX cards (CachyOS's dlss-swapper), the dedicated GPU on hybrid laptops.
    let rtx = all.iter().any(|g| nvidia(g) && text(g, "name").contains("RTX"));
    let dlss_swapper = (machine.has)("dlss-swapper");
    let mut launch: Vec<&str> = Vec::new();
    if (machine.has)("game-performance") {
        launch.push("game-performance");
    }
    if rtx && dlss_swapper {
        launch.push("dlss-swapper");
    }
    if let Some(g) = offload {
        launch.push(offload_command(g));
    }
    launch.push("%command%");

    // Browsers already running keep their old flags until restarted.
    let mut running = Vec::new();
    let no_browsers = Vec::new();
    let browsers = p["browsers"].as_array().unwrap_or(&no_browsers);
    let commands = if browsers.is_empty() { Vec::new() } else { running_commands() };
    for b in browsers {
        let cmd = text(b, "command");
        let mine: Vec<&String> = commands
            .iter()
            .filter(|a| {
                let program = a.split(' ').next().unwrap_or("");
                program.contains(cmd) || program.contains(&format!("/{cmd}"))
            })
            .collect();
        if !mine.is_empty() {
            let has = features.iter().all(|f| mine.iter().any(|a| a.contains(f)));
            let stale = !features.contains(&"VaapiOnNvidiaGPUs") && mine.iter().any(|a| a.contains("VaapiOnNvidiaGPUs"));
            running.push(json!({"command": cmd, "needsRestart": !has || stale}));
        }
    }

    json!({
        "profile": p,
        "env": env,
        "envWhy": why,
        "warnings": warnings,
        "vaapi": {"driver": va_driver, "package": va_package, "installed": va_installed},
        "browserFeatures": features,
        "runningBrowsers": running,
        "gaming": {"rtx": rtx, "dlssSwapper": dlss_swapper, "launch": launch.join(" ")},
        "offload": offload.map(|g| json!({
            "gpu": g["name"],
            "vendor": g["vendor"],
            "command": offload_command(g),
            "installed": g["vendor"] != "nvidia" || (machine.has)("prime-run"),
        })),
    })
}

// ----------------------------------------------------------------- apply --

/// Put (or remove) HyprAzur's block in a browser flags file. Chromium honors only the last
/// --enable-features line, so ours (written last) also carries yours from the same file.
fn flags_block(path: &Path, features: &[String]) -> Res<(bool, &'static str)> {
    let text = if path.exists() { fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))? } else { String::new() };
    let own = OUR_BLOCK.replace_all(&text, "");
    let mut merged: Vec<&str> = Vec::new();
    let theirs = own.lines().filter_map(|l| ENABLE_FEATURES.captures(l)).flat_map(|m| m.get(1).unwrap().as_str().split(','));
    for feature in theirs.chain(features.iter().map(String::as_str)) {
        if !merged.contains(&feature) {
            merged.push(feature);
        }
    }
    let mut new = own.trim_end_matches('\n').to_string();
    if !features.is_empty() {
        if !new.is_empty() {
            new.push('\n');
        }
        new += &format!("{BLOCK_START}\n--enable-features={}\n{BLOCK_END}", merged.join(","));
    }
    if !new.is_empty() {
        new.push('\n');
    }
    if new == text {
        return Ok((false, "unchanged"));
    }
    if new.trim().is_empty() {
        let _ = fs::remove_file(path);
        return Ok((true, "removed"));
    }
    sys::write_if_changed(path, &new)?;
    Ok((true, "written"))
}

/// Desktop entries that ask for the powerful GPU (PrefersNonDefaultGPU / KDE's RunOnDiscreteGpu).
fn offload_apps() -> Vec<String> {
    let home = paths::home();
    let dirs = [
        home.join(".local/share/applications"),
        PathBuf::from("/usr/share/applications"),
        PathBuf::from("/var/lib/flatpak/exports/share/applications"),
        home.join(".local/share/flatpak/exports/share/applications"),
    ];
    let mut ids = BTreeSet::new();
    for file in dirs.iter().flat_map(entries) {
        let Some(id) = name_of(&file).strip_suffix(".desktop").map(str::to_string) else { continue };
        let Ok(bytes) = fs::read(&file) else { continue };
        if WANTS_DGPU.is_match(&String::from_utf8_lossy(&bytes)) {
            ids.insert(id);
        }
    }
    ids.into_iter().collect()
}

pub fn apply() -> Res<Value> {
    let o = options();
    let pl = plan(&detect()?, &o, &Machine::this());
    let out = paths::settings_out();
    let mut lines = vec![
        "# Generated by System Settings > Graphics & Hardware (hyprazur hardware) — edits are overwritten.".to_string(),
        "# Sourced by ~/.local/share/hyprazur/default/uwsm/env at login; takes effect at the next login.".to_string(),
    ];
    for (key, value) in pl["env"].as_object().into_iter().flatten() {
        lines.push(format!("# {}", text(&pl["envWhy"], key)));
        lines.push(format!("export {key}={}", py::str(value)));
    }
    let env_changed = sys::write_if_changed(&out.join("hardware.env"), &(lines.join("\n") + "\n"))?;
    let features: Vec<String> = pl["browserFeatures"].as_array().into_iter().flatten().map(py::str).collect();
    let mut browsers = Vec::new();
    let mut restart = Vec::new();
    for b in pl["profile"]["browsers"].as_array().into_iter().flatten() {
        let (changed, result) = flags_block(Path::new(text(b, "flagsFile")), &features)?;
        let mut entry = b.as_object().cloned().unwrap_or_default();
        entry.insert("changed".into(), changed.into());
        entry.insert("result".into(), result.into());
        if changed {
            restart.push(b["command"].clone());
        }
        browsers.push(Value::Object(entry));
    }
    // Remember what was applied, for the Settings page and the launcher (dGPU offload on hybrid laptops).
    let offload = Some(&pl["offload"]).filter(|g| !g.is_null() && on(&o, "offloadApps") && is(g, "installed"));
    let applied = json!({
        "env": pl["env"],
        "browserFeatures": pl["browserFeatures"],
        "offloadCommand": offload.map(|g| text(g, "command").split_whitespace().collect::<Vec<_>>()).unwrap_or_default(),
        "offloadApps": if offload.is_some() { offload_apps() } else { Vec::new() },
    });
    sys::write_if_changed(&out.join("hardware.json"), &(py::dumps(&applied, Some(2)) + "\n"))?;
    Ok(json!({"ok": true, "relogin": env_changed, "browsers": browsers, "env": pl["env"], "restartBrowser": restart}))
}

pub fn main(args: &[String]) -> ExitCode {
    let result = match args.first().map(String::as_str).unwrap_or("detect") {
        "detect" => detect(),
        "plan" => detect().map(|p| plan(&p, &options(), &Machine::this())),
        "apply" => apply(),
        _ => {
            eprintln!("{USAGE}");
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(value) => {
            println!("{}", py::dumps(&value, None));
            ExitCode::SUCCESS
        }
        Err(message) => {
            eprintln!("hyprazur hardware: {message}");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    //! The settings each kind of machine gets (simulated hardware).
    use super::*;

    fn machine(va: bool) -> Machine {
        Machine { va: Box::new(move |_| va), has: Box::new(|_| false) }
    }

    fn all_on() -> Map<String, Value> {
        json!({"sessionEnv": true, "shaderCache": true, "browserVideo": true}).as_object().unwrap().clone()
    }

    fn gpu(slot: &str, vendor: &str, boot: bool, integrated: bool, driver: Option<&str>) -> Value {
        let driver = driver.unwrap_or(match vendor {
            "nvidia" => "nvidia",
            "amd" => "amdgpu",
            _ => "i915",
        });
        let mut g = json!({"slot": slot, "vendor": vendor, "name": format!("{vendor} gpu"), "bootVga": boot, "integrated": integrated, "driver": driver});
        if vendor == "nvidia" {
            g["proprietary"] = (driver == "nvidia").into();
            g["gsp"] = true.into();
        }
        g
    }

    fn profile(gpus: Vec<Value>, display: &str, offload: &str, hybrid: bool) -> Value {
        json!({"gpus": gpus, "display": display, "offloadGpu": offload, "hybrid": hybrid,
               "cpu": {}, "laptop": hybrid, "memoryGiB": 16, "browsers": []})
    }

    fn has(p: &Value, key: &str) -> bool {
        p["env"].get(key).is_some()
    }

    #[test]
    fn nvidia_desktop() {
        let p = plan(&profile(vec![gpu("a", "nvidia", true, false, None)], "a", "", false), &all_on(), &machine(true));
        assert_eq!(p["env"]["LIBVA_DRIVER_NAME"], "nvidia");
        assert_eq!(p["env"]["__GLX_VENDOR_LIBRARY_NAME"], "nvidia");
        assert_eq!(p["env"]["NVD_BACKEND"], "direct");
        assert!(has(&p, "__GL_SHADER_DISK_CACHE_SIZE"));
        assert!(!has(&p, "MESA_SHADER_CACHE_MAX_SIZE"));
        assert!(p["offload"].is_null());
        assert_eq!(p["browserFeatures"], json!(["VaapiOnNvidiaGPUs"]));
    }

    #[test]
    fn old_nvidia_uses_direct_backend_too() {
        // nvidia-vaapi-driver's EGL backend is broken on driver 525+.
        let mut g = gpu("a", "nvidia", true, false, None);
        g["gsp"] = false.into();
        let p = plan(&profile(vec![g], "a", "", false), &all_on(), &machine(true));
        assert_eq!(p["env"]["NVD_BACKEND"], "direct");
    }

    #[test]
    fn missing_vaapi_driver_sets_no_vaapi_env() {
        let p = plan(&profile(vec![gpu("a", "nvidia", true, false, None)], "a", "", false), &all_on(), &machine(false));
        assert!(!has(&p, "LIBVA_DRIVER_NAME"));
        assert!(!has(&p, "NVD_BACKEND"));
        assert_eq!(p["browserFeatures"], json!([]));
        assert!(p["warnings"].as_array().unwrap().iter().any(|w| w.as_str().unwrap().contains("libva-nvidia-driver")));
    }

    #[test]
    fn nouveau_gets_nothing_nvidia_specific() {
        let p = plan(&profile(vec![gpu("a", "nvidia", true, false, Some("nouveau"))], "a", "", false), &all_on(), &machine(true));
        assert!(!has(&p, "LIBVA_DRIVER_NAME"));
        assert!(!has(&p, "__GL_SHADER_DISK_CACHE_SIZE"));
        assert_eq!(p["browserFeatures"], json!([]));
    }

    #[test]
    fn amd_desktop() {
        let p = plan(&profile(vec![gpu("a", "amd", true, false, None)], "a", "", false), &all_on(), &machine(true));
        assert_eq!(p["env"]["LIBVA_DRIVER_NAME"], "radeonsi");
        assert_eq!(p["env"]["MESA_SHADER_CACHE_MAX_SIZE"], "12G");
        assert!(!has(&p, "__GLX_VENDOR_LIBRARY_NAME"));
        assert_eq!(p["browserFeatures"], json!([]));
    }

    #[test]
    fn hybrid_laptop_keeps_nvidia_off_the_display_path() {
        // Intel drives the panel; forcing NVIDIA's VA-API/GLX there breaks video in browsers.
        let gs = vec![gpu("i", "intel", true, true, None), gpu("n", "nvidia", false, false, None)];
        let p = plan(&profile(gs, "i", "n", true), &all_on(), &machine(true));
        assert_ne!(p["env"]["LIBVA_DRIVER_NAME"], "nvidia");
        assert!(!has(&p, "__GLX_VENDOR_LIBRARY_NAME"));
        assert_eq!(p["env"]["NVD_BACKEND"], "direct");
        assert!(has(&p, "__GL_SHADER_DISK_CACHE_SIZE"));
        assert!(has(&p, "MESA_SHADER_CACHE_MAX_SIZE"));
        assert_eq!(p["browserFeatures"], json!([]));
        assert_eq!(p["offload"]["command"], "prime-run");
        assert_eq!(p["gaming"]["launch"], "prime-run %command%");
    }

    #[test]
    fn amd_hybrid_offloads_with_dri_prime() {
        let gs = vec![gpu("i", "amd", true, true, None), gpu("d", "amd", false, false, None)];
        let p = plan(&profile(gs, "i", "d", true), &all_on(), &machine(true));
        assert_eq!(p["offload"]["command"], "env DRI_PRIME=1");
        assert_eq!(p["offload"]["installed"], true);
    }

    #[test]
    fn switches_turn_things_off() {
        let off = json!({"sessionEnv": false, "shaderCache": false, "browserVideo": false}).as_object().unwrap().clone();
        let p = plan(&profile(vec![gpu("a", "nvidia", true, false, None)], "a", "", false), &off, &machine(true));
        assert_eq!(p["env"], json!({}));
        assert_eq!(p["browserFeatures"], json!([]));
    }

    fn flags_file(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("hyprazur-core-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir.join("brave-flags.conf")
    }

    #[test]
    fn block_added_and_removed() {
        let file = flags_file("flags-add");
        let vaapi = ["VaapiOnNvidiaGPUs".to_string()];
        assert!(flags_block(&file, &vaapi).unwrap().0);
        assert!(fs::read_to_string(&file).unwrap().contains("--enable-features=VaapiOnNvidiaGPUs"));
        assert!(!flags_block(&file, &vaapi).unwrap().0); // idempotent
        flags_block(&file, &[]).unwrap();
        assert!(!file.exists()); // nothing left: file gone
        let _ = fs::remove_dir_all(file.parent().unwrap());
    }

    #[test]
    fn your_flags_are_kept_and_merged() {
        let file = flags_file("flags-merge");
        let yours = "--ozone-platform=wayland\n--enable-features=TouchpadOverscrollHistoryNavigation\n";
        fs::write(&file, yours).unwrap();
        flags_block(&file, &["VaapiOnNvidiaGPUs".to_string()]).unwrap();
        let text = fs::read_to_string(&file).unwrap();
        assert!(text.starts_with(yours));
        // Chromium uses the last --enable-features line: ours carries both.
        let lines: Vec<&str> = text.trim_end().lines().collect();
        assert!(lines[lines.len() - 2].ends_with("TouchpadOverscrollHistoryNavigation,VaapiOnNvidiaGPUs"));
        flags_block(&file, &[]).unwrap();
        assert_eq!(fs::read_to_string(&file).unwrap(), yours);
        let _ = fs::remove_dir_all(file.parent().unwrap());
    }
}
