use crate::json::Json;
use crate::sys;
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::ffi::{c_char, c_int, c_uint, c_void, CString};
use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, Read, Seek, SeekFrom, Write};
use std::net::{Ipv4Addr, Ipv6Addr};
use std::path::{Path, PathBuf};
use std::process::Child;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const BLOCK_START: &str = "# >>> ii performance overlay >>>";
const BLOCK_END: &str = "# <<< ii performance overlay <<<";
const STEAM_FLATPAK: &str = "com.valvesoftware.Steam";
const FLATPAK_LAYER: &str = "org.freedesktop.Platform.VulkanLayer.MangoHud";

extern "C" {
    fn getppid() -> i32;
    fn dlopen(filename: *const c_char, flag: c_int) -> *mut c_void;
    fn dlsym(handle: *mut c_void, symbol: *const c_char) -> *mut c_void;
    fn dlclose(handle: *mut c_void) -> c_int;
    fn mktime(tm: *mut LibcTm) -> i64;
}

const RTLD_LAZY: c_int = 1;

#[repr(C)]
struct LibcTm {
    tm_sec: c_int,
    tm_min: c_int,
    tm_hour: c_int,
    tm_mday: c_int,
    tm_mon: c_int,
    tm_year: c_int,
    tm_wday: c_int,
    tm_yday: c_int,
    tm_isdst: c_int,
    tm_gmtoff: isize,
    tm_zone: *const c_char,
}

fn read_trimmed(path: impl AsRef<Path>) -> Option<String> {
    fs::read_to_string(path).ok().map(|s| s.trim().to_string())
}

fn read_num(path: impl AsRef<Path>) -> Option<f64> {
    read_trimmed(path)?.parse::<f64>().ok()
}

fn emit(val: &Json) -> bool {
    let mut out = io::stdout();
    let line = format!("{}\n", val.to_string_compact());
    out.write_all(line.as_bytes()).is_ok() && out.flush().is_ok()
}

fn round1(v: f64) -> f64 {
    (v * 10.0).round() / 10.0
}

fn round2(v: f64) -> f64 {
    (v * 100.0).round() / 100.0
}

fn now_unix() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

fn sorted_dir_entries(dir: &Path) -> Vec<PathBuf> {
    let Ok(rd) = fs::read_dir(dir) else {
        return Vec::new();
    };
    let mut out: Vec<PathBuf> = rd.flatten().map(|e| e.path()).collect();
    out.sort();
    out
}

fn mangohud_conf_path() -> PathBuf {
    sys::home_dir().join(".config/MangoHud/MangoHud.conf")
}

fn sampler_dir() -> PathBuf {
    sys::xdg_cache_home()
        .join("quickshell")
        .join("perf-overlay")
        .join("samplers")
}

// ───────────────────────────────────────────────────────────── naming

fn strip_word_ci(s: &str, words: &[&str]) -> String {
    let mut out = Vec::new();
    for tok in s.split_whitespace() {
        let low = tok.to_lowercase();
        let drop = words.iter().any(|w| low == *w);
        if !drop {
            out.push(tok);
        }
    }
    out.join(" ")
}

fn shorten_cpu_name(raw: &str) -> String {
    let mut s = raw
        .replace("(R)", "")
        .replace("(r)", "")
        .replace("(TM)", "")
        .replace("(tm)", "");
    if let Some(at) = s.find('@') {
        s.truncate(at);
    }
    let low = s.to_lowercase();
    for marker in ["with radeon", "w/ radeon"] {
        if let Some(idx) = low.find(marker) {
            s.truncate(idx);
            break;
        }
    }
    let has_ultra = s.contains("Ultra");
    let mut kept = Vec::new();
    for tok in s.split_whitespace() {
        let tlow = tok.to_lowercase();
        if tlow == "cpu"
            || tlow == "processor"
            || tlow == "intel"
            || tlow == "amd"
            || (has_ultra && tok == "Core")
        {
            continue;
        }
        if let Some(prefix) = tlow.strip_suffix("-core") {
            if !prefix.is_empty() && prefix.chars().all(|c| c.is_ascii_digit()) {
                continue;
            }
        }
        kept.push(tok);
    }
    let res = kept.join(" ");
    if res.is_empty() {
        "CPU".to_string()
    } else {
        res
    }
}

fn shorten_gpu_name(raw: &str) -> String {
    if raw.is_empty() {
        return "GPU".to_string();
    }
    let mut s = if let (Some(a), Some(b)) = (raw.find('['), raw.find(']')) {
        if b > a + 1 {
            raw[a + 1..b].to_string()
        } else {
            raw.to_string()
        }
    } else {
        raw.to_string()
    };
    for phrase in [
        "Advanced Micro Devices, Inc.",
        "Intel Corporation",
        "Graphics Controller",
        "Laptop GPU",
    ] {
        s = s.replace(phrase, " ");
    }
    s = strip_word_ci(&s, &["nvidia", "geforce", "amd", "ati", "corporation", "mobile"]);
    if let Some(slash) = s.find('/') {
        s.truncate(slash);
    }
    let res: Vec<&str> = s.split_whitespace().collect();
    if res.is_empty() {
        "GPU".to_string()
    } else {
        res.join(" ")
    }
}

fn pci_ids_lookup(vendor_hex: &str, device_hex: &str) -> String {
    let vendor = vendor_hex.to_lowercase().replace("0x", "");
    let device = device_hex.to_lowercase().replace("0x", "");
    if vendor.is_empty() || device.is_empty() {
        return String::new();
    }
    let vendor_prefix = format!("{} ", vendor);
    let device_prefix = format!("\t{} ", device);
    for path in [
        "/usr/share/hwdata/pci.ids",
        "/usr/share/misc/pci.ids",
        "/usr/share/pci.ids",
    ] {
        let Ok(file) = File::open(path) else { continue };
        let reader = BufReader::new(file);
        let mut in_vendor = false;
        for line in reader.lines().map_while(Result::ok) {
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            if !line.starts_with('\t') {
                if in_vendor {
                    break;
                }
                in_vendor = line.starts_with(&vendor_prefix);
                continue;
            }
            if in_vendor && line.starts_with(&device_prefix) {
                return line[device_prefix.len()..].trim().to_string();
            }
        }
    }
    String::new()
}

// ───────────────────────────────────────────────────────────── CPU

enum CpuEnergy {
    Energy { path: PathBuf, wrap: f64 },
    Power { paths: Vec<PathBuf> },
}

struct Cpu {
    prev: Option<(u64, u64)>,
    model: String,
    threads: usize,
    freq_paths: Vec<PathBuf>,
    temp_path: Option<PathBuf>,
    energy: Option<CpuEnergy>,
    prev_energy: Option<(f64, f64)>,
}

impl Cpu {
    fn new() -> Self {
        let info = fs::read_to_string("/proc/cpuinfo").unwrap_or_default();
        let mut model = "CPU".to_string();
        let mut threads = 0usize;
        for line in info.lines() {
            if model == "CPU" && line.starts_with("model name") {
                if let Some((_, val)) = line.split_once(':') {
                    model = shorten_cpu_name(val.trim());
                }
            }
            if line.starts_with("processor") && line.contains(':') {
                threads += 1;
            }
        }
        if threads == 0 {
            threads = thread::available_parallelism()
                .map(|n| n.get())
                .unwrap_or(1);
        }

        let mut freq_paths = Vec::new();
        for p in sorted_dir_entries(Path::new("/sys/devices/system/cpu")) {
            let Some(name) = p.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if let Some(rest) = name.strip_prefix("cpu") {
                if !rest.is_empty() && rest.chars().all(|c| c.is_ascii_digit()) {
                    let f = p.join("cpufreq/scaling_cur_freq");
                    if f.exists() {
                        freq_paths.push(f);
                    }
                }
            }
        }

        Self {
            prev: None,
            model,
            threads,
            freq_paths,
            temp_path: Self::find_temp(),
            energy: Self::find_energy(),
            prev_energy: None,
        }
    }

    fn find_temp() -> Option<PathBuf> {
        for hw in sorted_dir_entries(Path::new("/sys/class/hwmon")) {
            let name = read_trimmed(hw.join("name")).unwrap_or_default();
            let pref = match name.as_str() {
                "k10temp" => "Tctl",
                "zenpower" => "Tdie",
                "coretemp" => "Package",
                _ => continue,
            };
            let mut inputs: Vec<PathBuf> = sorted_dir_entries(&hw)
                .into_iter()
                .filter(|p| {
                    p.file_name()
                        .and_then(|n| n.to_str())
                        .map(|n| n.starts_with("temp") && n.ends_with("_input"))
                        .unwrap_or(false)
                })
                .collect();
            inputs.sort();
            for inp in &inputs {
                let lbl_path = inp.to_string_lossy().replace("_input", "_label");
                if read_trimmed(lbl_path)
                    .map(|l| l.starts_with(pref))
                    .unwrap_or(false)
                {
                    return Some(inp.clone());
                }
            }
            if let Some(first) = inputs.into_iter().next() {
                return Some(first);
            }
        }
        for tz in sorted_dir_entries(Path::new("/sys/class/thermal")) {
            let Some(name) = tz.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if !name.starts_with("thermal_zone") {
                continue;
            }
            let ty = read_trimmed(tz.join("type")).unwrap_or_default();
            if matches!(
                ty.as_str(),
                "x86_pkg_temp" | "cpu-thermal" | "cpu_thermal" | "TCPU" | "cpu" | "acpitz"
            ) {
                return Some(tz.join("temp"));
            }
        }
        None
    }

    fn find_energy() -> Option<CpuEnergy> {
        for zone in sorted_dir_entries(Path::new("/sys/class/powercap")) {
            let Some(zname) = zone.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if !zname.contains("rapl") {
                continue;
            }
            // Match *rapl*:[0-9]
            let is_pkg_suffix = zname
                .rsplit_once(':')
                .map(|(_, s)| s.len() == 1 && s.chars().all(|c| c.is_ascii_digit()))
                .unwrap_or(false);
            if !is_pkg_suffix {
                continue;
            }
            let path = zone.join("energy_uj");
            let name = read_trimmed(zone.join("name")).unwrap_or_default();
            if name.starts_with("package") && read_trimmed(&path).is_some() {
                let wrap = read_num(zone.join("max_energy_range_uj")).unwrap_or(0.0);
                return Some(CpuEnergy::Energy { path, wrap });
            }
        }
        for hw in sorted_dir_entries(Path::new("/sys/class/hwmon")) {
            let name = read_trimmed(hw.join("name")).unwrap_or_default();
            if name == "zenpower" {
                let paths: Vec<PathBuf> = sorted_dir_entries(&hw)
                    .into_iter()
                    .filter(|p| {
                        p.file_name()
                            .and_then(|n| n.to_str())
                            .map(|n| n.starts_with("power") && n.ends_with("_input"))
                            .unwrap_or(false)
                    })
                    .collect();
                if !paths.is_empty() {
                    return Some(CpuEnergy::Power { paths });
                }
            } else if name == "amd_energy" {
                for inp in sorted_dir_entries(&hw) {
                    let is_e = inp
                        .file_name()
                        .and_then(|n| n.to_str())
                        .map(|n| n.starts_with("energy") && n.ends_with("_input"))
                        .unwrap_or(false);
                    if !is_e {
                        continue;
                    }
                    let lbl_path = inp.to_string_lossy().replace("_input", "_label");
                    if read_trimmed(lbl_path)
                        .map(|l| l.starts_with("Esocket"))
                        .unwrap_or(false)
                        && read_trimmed(&inp).is_some()
                    {
                        return Some(CpuEnergy::Energy {
                            path: inp,
                            wrap: 0.0,
                        });
                    }
                }
            }
        }
        None
    }

    fn power(&mut self, now: f64) -> Option<f64> {
        match self.energy.as_ref()? {
            CpuEnergy::Power { paths } => {
                let mut sum = 0.0;
                let mut count = 0usize;
                for p in paths {
                    if let Some(v) = read_num(p) {
                        sum += v;
                        count += 1;
                    }
                }
                if count > 0 {
                    Some(sum / 1e6)
                } else {
                    None
                }
            }
            CpuEnergy::Energy { path, wrap } => {
                let wrap = *wrap;
                let Some(energy) = read_num(path) else {
                    self.energy = None;
                    return None;
                };
                let prev = self.prev_energy;
                self.prev_energy = Some((now, energy));
                let (pt, pe) = prev?;
                if now <= pt {
                    return None;
                }
                let mut delta = energy - pe;
                if delta < 0.0 {
                    if wrap <= 0.0 {
                        return None;
                    }
                    delta += wrap;
                }
                Some(delta / 1e6 / (now - pt))
            }
        }
    }

    fn sample(&mut self, now: f64) -> Json {
        let mut out = BTreeMap::new();
        out.insert("model".into(), Json::Str(self.model.clone()));
        out.insert("threads".into(), Json::Int(self.threads as i64));

        if let Ok(stat) = fs::read_to_string("/proc/stat") {
            if let Some(first) = stat.lines().next() {
                let parts: Vec<&str> = first.split_whitespace().collect();
                if parts.first() == Some(&"cpu") && parts.len() >= 8 {
                    let vals: Vec<u64> = parts[1..8]
                        .iter()
                        .filter_map(|s| s.parse::<u64>().ok())
                        .collect();
                    if vals.len() == 7 {
                        let total: u64 = vals.iter().sum();
                        let idle = vals[3] + vals[4];
                        if let Some((pt, pi)) = self.prev {
                            let dt = total.saturating_sub(pt);
                            let di = idle.saturating_sub(pi);
                            let usage = if dt > 0 {
                                (1.0 - (di as f64 / dt as f64)).clamp(0.0, 1.0)
                            } else {
                                0.0
                            };
                            out.insert("usage".into(), Json::Float(usage));
                        }
                        self.prev = Some((total, idle));
                    }
                }
            }
        }

        let mut freq_sum = 0.0;
        let mut freq_max = 0.0f64;
        let mut freq_n = 0usize;
        for p in &self.freq_paths {
            if let Some(f) = read_num(p) {
                if f > 0.0 {
                    freq_sum += f;
                    if f > freq_max {
                        freq_max = f;
                    }
                    freq_n += 1;
                }
            }
        }
        if freq_n > 0 {
            out.insert(
                "clock".into(),
                Json::Int((freq_sum / freq_n as f64 / 1000.0).round() as i64),
            );
            out.insert("clockMax".into(), Json::Int((freq_max / 1000.0).round() as i64));
        }

        if let Some(ref tp) = self.temp_path {
            if let Some(t) = read_num(tp) {
                let c = if t > 1000.0 { t / 1000.0 } else { t };
                out.insert("temp".into(), Json::Float(round1(c)));
            }
        }

        if let Some(p) = self.power(now) {
            out.insert("power".into(), Json::Float(round1(p)));
        }

        Json::Object(out)
    }
}

// ───────────────────────────────────────────────────────────── memory

fn read_ram_speed_mts() -> Option<u32> {
    // Try SMBIOS Type 17 (Memory Device) table if readable by current user.
    if let Ok(buf) = fs::read("/sys/firmware/dmi/tables/DMI") {
        let mut i = 0usize;
        let mut best: Option<u32> = None;
        while i + 4 <= buf.len() {
            let htype = buf[i];
            let hlen = buf[i + 1] as usize;
            if hlen < 4 || i + hlen > buf.len() {
                break;
            }
            if htype == 17 && hlen >= 0x17 {
                // Size field at 0x0C (u16); 0 means empty DIMM slot.
                let size_field = u16::from_le_bytes([buf[i + 0x0c], buf[i + 0x0d]]);
                if size_field != 0 && size_field != 0xFFFF {
                    // Configured Memory Speed (offset 0x20, SMBIOS >= 2.7), fallback Speed (0x15).
                    let cfg_spd = if hlen >= 0x22 {
                        u16::from_le_bytes([buf[i + 0x20], buf[i + 0x21]])
                    } else {
                        0
                    };
                    let max_spd = u16::from_le_bytes([buf[i + 0x15], buf[i + 0x16]]);
                    let candidate = if (400..=20000).contains(&cfg_spd) {
                        Some(cfg_spd as u32)
                    } else if (400..=20000).contains(&max_spd) {
                        Some(max_spd as u32)
                    } else {
                        None
                    };
                    if let Some(spd) = candidate {
                        best = Some(best.map_or(spd, |b| b.max(spd)));
                    }
                }
            }
            // Skip string section terminated by double NUL.
            let mut j = i + hlen;
            while j + 1 < buf.len() {
                if buf[j] == 0 && buf[j + 1] == 0 {
                    j += 2;
                    break;
                }
                j += 1;
            }
            if j <= i + hlen {
                break;
            }
            i = j;
        }
        if best.is_some() {
            return best;
        }
    }
    None
}

fn memory_sample() -> Json {
    let info = fs::read_to_string("/proc/meminfo").unwrap_or_default();
    let mut vals: HashMap<&str, u64> = HashMap::new();
    for line in info.lines() {
        if let Some((k, rest)) = line.split_once(':') {
            if let Some(first) = rest.split_whitespace().next() {
                if let Ok(kb) = first.parse::<u64>() {
                    vals.insert(k, kb * 1024);
                }
            }
        }
    }
    let total = *vals.get("MemTotal").unwrap_or(&0);
    let avail = *vals
        .get("MemAvailable")
        .or_else(|| vals.get("MemFree"))
        .unwrap_or(&0);
    let meminfo_swap_total = *vals.get("SwapTotal").unwrap_or(&0);
    let meminfo_swap_free = *vals.get("SwapFree").unwrap_or(&0);
    let meminfo_swap_used = meminfo_swap_total.saturating_sub(meminfo_swap_free);

    // Separate ZRAM from disk swap via /proc/swaps.
    let mut zram_total: u64 = 0;
    let mut zram_used: u64 = 0;
    let mut disk_swap_total: u64 = 0;
    let mut disk_swap_used: u64 = 0;
    let mut parsed_swaps = false;
    let mut zram_devs: Vec<String> = Vec::new();
    if let Ok(swaps) = fs::read_to_string("/proc/swaps") {
        for line in swaps.lines().skip(1) {
            let parts: Vec<&str> = line.split_whitespace().collect();
            if parts.len() >= 4 {
                if let (Ok(size_kb), Ok(used_kb)) =
                    (parts[2].parse::<u64>(), parts[3].parse::<u64>())
                {
                    parsed_swaps = true;
                    let sz = size_kb * 1024;
                    let us = used_kb * 1024;
                    if parts[0].starts_with("/dev/zram") {
                        zram_total = zram_total.saturating_add(sz);
                        zram_used = zram_used.saturating_add(us);
                        if let Some(name) = parts[0].strip_prefix("/dev/") {
                            zram_devs.push(name.to_string());
                        }
                    } else {
                        disk_swap_total = disk_swap_total.saturating_add(sz);
                        disk_swap_used = disk_swap_used.saturating_add(us);
                    }
                }
            }
        }
    }
    let (swap_total, swap_used) = if parsed_swaps {
        (disk_swap_total, disk_swap_used)
    } else {
        (meminfo_swap_total, meminfo_swap_used)
    };

    // Optional ZRAM compression metrics from /sys/block/zram*/mm_stat.
    let mut zram_orig: u64 = 0;
    let mut zram_compr: u64 = 0;
    let mut zram_mem_used: u64 = 0;
    for dev in &zram_devs {
        if let Ok(stat) = fs::read_to_string(format!("/sys/block/{dev}/mm_stat")) {
            let nums: Vec<u64> = stat
                .split_whitespace()
                .filter_map(|t| t.parse::<u64>().ok())
                .collect();
            if nums.len() >= 3 {
                zram_orig = zram_orig.saturating_add(nums[0]);
                zram_compr = zram_compr.saturating_add(nums[1]);
                zram_mem_used = zram_mem_used.saturating_add(nums[2]);
            }
        }
    }

    let mut out = BTreeMap::new();
    out.insert("used".into(), Json::Int(total.saturating_sub(avail) as i64));
    out.insert("total".into(), Json::Int(total as i64));
    out.insert("swapUsed".into(), Json::Int(swap_used as i64));
    out.insert("swapTotal".into(), Json::Int(swap_total as i64));
    out.insert("zramUsed".into(), Json::Int(zram_used as i64));
    out.insert("zramTotal".into(), Json::Int(zram_total as i64));
    if zram_orig > 0 {
        out.insert("zramOrig".into(), Json::Int(zram_orig as i64));
        out.insert("zramCompressed".into(), Json::Int(zram_compr as i64));
        out.insert("zramMemUsed".into(), Json::Int(zram_mem_used as i64));
    }
    Json::Object(out)
}

// ───────────────────────────────────────────────────────────── GPUs & NVML

#[repr(C)]
#[derive(Default)]
struct NvmlMemory {
    total: u64,
    free: u64,
    used: u64,
}

#[repr(C)]
#[derive(Default)]
struct NvmlUtilization {
    gpu: c_uint,
    memory: c_uint,
}

type FnNvmlInit = unsafe extern "C" fn() -> c_int;
type FnNvmlHandleByPci = unsafe extern "C" fn(*const c_char, *mut *mut c_void) -> c_int;
type FnNvmlUtil = unsafe extern "C" fn(*mut c_void, *mut NvmlUtilization) -> c_int;
type FnNvmlTemp = unsafe extern "C" fn(*mut c_void, c_uint, *mut c_uint) -> c_int;
type FnNvmlClock = unsafe extern "C" fn(*mut c_void, c_uint, *mut c_uint) -> c_int;
type FnNvmlUint = unsafe extern "C" fn(*mut c_void, *mut c_uint) -> c_int;
type FnNvmlMem = unsafe extern "C" fn(*mut c_void, *mut NvmlMemory) -> c_int;

struct Nvml {
    lib: *mut c_void,
    get_handle: Option<FnNvmlHandleByPci>,
    get_util: Option<FnNvmlUtil>,
    get_temp: Option<FnNvmlTemp>,
    get_clock: Option<FnNvmlClock>,
    get_power: Option<FnNvmlUint>,
    get_fan: Option<FnNvmlUint>,
    get_mem: Option<FnNvmlMem>,
    handles: HashMap<String, *mut c_void>,
}

impl Drop for Nvml {
    fn drop(&mut self) {
        if !self.lib.is_null() {
            unsafe {
                dlclose(self.lib);
            }
        }
    }
}

impl Nvml {
    fn open() -> Option<Self> {
        let cname = CString::new("libnvidia-ml.so.1").ok()?;
        let lib = unsafe { dlopen(cname.as_ptr(), RTLD_LAZY) };
        if lib.is_null() {
            return None;
        }
        unsafe {
            let sym = |name: &str| -> *mut c_void {
                let Ok(cs) = CString::new(name) else {
                    return std::ptr::null_mut();
                };
                dlsym(lib, cs.as_ptr())
            };
            let init_ptr = sym("nvmlInit_v2");
            if init_ptr.is_null() {
                dlclose(lib);
                return None;
            }
            let init_fn: FnNvmlInit = std::mem::transmute(init_ptr);
            if init_fn() != 0 {
                dlclose(lib);
                return None;
            }
            let to_opt = |p: *mut c_void| if p.is_null() { None } else { Some(p) };
            Some(Self {
                lib,
                get_handle: to_opt(sym("nvmlDeviceGetHandleByPciBusId_v2"))
                    .map(|p| std::mem::transmute(p)),
                get_util: to_opt(sym("nvmlDeviceGetUtilizationRates"))
                    .map(|p| std::mem::transmute(p)),
                get_temp: to_opt(sym("nvmlDeviceGetTemperature")).map(|p| std::mem::transmute(p)),
                get_clock: to_opt(sym("nvmlDeviceGetClockInfo")).map(|p| std::mem::transmute(p)),
                get_power: to_opt(sym("nvmlDeviceGetPowerUsage")).map(|p| std::mem::transmute(p)),
                get_fan: to_opt(sym("nvmlDeviceGetFanSpeed")).map(|p| std::mem::transmute(p)),
                get_mem: to_opt(sym("nvmlDeviceGetMemoryInfo")).map(|p| std::mem::transmute(p)),
                handles: HashMap::new(),
            })
        }
    }

    fn handle(&mut self, bus_id: &str) -> Option<*mut c_void> {
        if let Some(&h) = self.handles.get(bus_id) {
            return Some(h);
        }
        let f = self.get_handle?;
        let cb = CString::new(bus_id).ok()?;
        let mut h: *mut c_void = std::ptr::null_mut();
        if unsafe { f(cb.as_ptr(), &mut h) } == 0 && !h.is_null() {
            self.handles.insert(bus_id.to_string(), h);
            Some(h)
        } else {
            None
        }
    }

    fn sample(&mut self, bus_id: &str) -> Option<BTreeMap<String, Json>> {
        let h = self.handle(bus_id)?;
        let mut out = BTreeMap::new();
        unsafe {
            if let Some(f) = self.get_util {
                let mut u = NvmlUtilization::default();
                if f(h, &mut u) == 0 {
                    out.insert("usage".into(), Json::Float(u.gpu as f64 / 100.0));
                }
            }
            if let Some(f) = self.get_temp {
                let mut v: c_uint = 0;
                if f(h, 0, &mut v) == 0 {
                    out.insert("temp".into(), Json::Int(v as i64));
                }
            }
            if let Some(f) = self.get_clock {
                let mut v: c_uint = 0;
                if f(h, 0, &mut v) == 0 {
                    out.insert("clock".into(), Json::Int(v as i64));
                }
                if f(h, 2, &mut v) == 0 {
                    out.insert("memClock".into(), Json::Int(v as i64));
                }
            }
            if let Some(f) = self.get_power {
                let mut v: c_uint = 0;
                if f(h, &mut v) == 0 {
                    out.insert("power".into(), Json::Float(round1(v as f64 / 1000.0)));
                }
            }
            if let Some(f) = self.get_fan {
                let mut v: c_uint = 0;
                if f(h, &mut v) == 0 {
                    out.insert("fan".into(), Json::Int(v as i64));
                }
            }
            if let Some(f) = self.get_mem {
                let mut m = NvmlMemory::default();
                if f(h, &mut m) == 0 {
                    out.insert("vramUsed".into(), Json::Int(m.used as i64));
                    out.insert("vramTotal".into(), Json::Int(m.total as i64));
                }
            }
        }
        Some(out)
    }
}

fn nvidia_smi_sample(bus_id: &str) -> Option<BTreeMap<String, Json>> {
    sys::which("nvidia-smi")?;
    let fields = "utilization.gpu,temperature.gpu,clocks.gr,clocks.mem,power.draw,fan.speed,memory.used,memory.total";
    let q = format!("--query-gpu={}", fields);
    let text = sys::run_cmd_timeout(
        "nvidia-smi",
        &["-i", bus_id, &q, "--format=csv,noheader,nounits"],
        Duration::from_secs(3),
    )?;
    let parts: Vec<&str> = text.trim().split(',').map(|p| p.trim()).collect();
    if parts.len() < 8 {
        return None;
    }
    let num = |idx: usize| parts[idx].parse::<f64>().ok();
    let mut out = BTreeMap::new();
    if let Some(u) = num(0) {
        out.insert("usage".into(), Json::Float(u / 100.0));
    }
    if let Some(t) = num(1) {
        out.insert("temp".into(), Json::Float(t));
    }
    if let Some(c) = num(2) {
        out.insert("clock".into(), Json::Float(c));
    }
    if let Some(mc) = num(3) {
        out.insert("memClock".into(), Json::Float(mc));
    }
    if let Some(p) = num(4) {
        out.insert("power".into(), Json::Float(p));
    }
    if let Some(f) = num(5) {
        out.insert("fan".into(), Json::Float(f));
    }
    if let Some(used) = num(6) {
        out.insert("vramUsed".into(), Json::Float(used * 1024.0 * 1024.0));
    }
    if let Some(total) = num(7) {
        out.insert("vramTotal".into(), Json::Float(total * 1024.0 * 1024.0));
    }
    Some(out)
}

type FdInfoMap = HashMap<String, (HashMap<String, u64>, HashMap<String, u64>)>;

struct Gpu {
    card: PathBuf,
    dev: PathBuf,
    slot: String,
    vendor: &'static str,
    driver: String,
    hwmon: Option<PathBuf>,
    name: String,
    short_name: String,
    vram_total: f64,
    discrete: bool,
    prev_energy: Option<(f64, f64)>,
    prev_fdinfo: Option<(Instant, FdInfoMap)>,
    nvml_tried: bool,
    nvml: Option<Nvml>,
}

impl Gpu {
    fn from_card(card: PathBuf) -> Option<Self> {
        let dev = fs::canonicalize(card.join("device")).ok()?;
        let slot = dev.file_name()?.to_str()?.to_string();
        let vendor_id = read_trimmed(dev.join("vendor")).unwrap_or_default();
        let device_id = read_trimmed(dev.join("device")).unwrap_or_default();
        let vendor = match vendor_id.as_str() {
            "0x10de" => "nvidia",
            "0x1002" => "amd",
            "0x8086" => "intel",
            _ => "other",
        };
        let uevent = fs::read_to_string(dev.join("uevent")).unwrap_or_default();
        let driver = uevent
            .lines()
            .find_map(|l| l.strip_prefix("DRIVER="))
            .unwrap_or("")
            .trim()
            .to_string();
        let boot_vga = read_trimmed(dev.join("boot_vga")).as_deref() == Some("1");
        let hwmon = sorted_dir_entries(&dev.join("hwmon"))
            .into_iter()
            .find(|p| {
                p.file_name()
                    .and_then(|n| n.to_str())
                    .map(|n| n.starts_with("hwmon"))
                    .unwrap_or(false)
            });

        let mut name = String::new();
        if vendor == "nvidia" {
            let info_path = format!("/proc/driver/nvidia/gpus/{}/information", slot);
            if let Ok(info) = fs::read_to_string(info_path) {
                for line in info.lines() {
                    if let Some(rest) = line.strip_prefix("Model:") {
                        name = rest.trim().to_string();
                        break;
                    }
                }
            }
        }
        if name.is_empty() {
            let looked = pci_ids_lookup(&vendor_id, &device_id);
            name = if looked.is_empty() {
                format!("{} GPU", vendor.to_uppercase())
            } else {
                looked
            };
        }
        let short_name = shorten_gpu_name(&name);
        let is_susp = read_trimmed(dev.join("power/runtime_status")).as_deref() == Some("suspended");
        let vram_total = if is_susp {
            0.0
        } else {
            read_num(dev.join("mem_info_vram_total")).unwrap_or(0.0)
        };
        let discrete = match vendor {
            "nvidia" => true,
            "amd" => !boot_vga || vram_total > 4.0 * 1024.0 * 1024.0 * 1024.0,
            "intel" => {
                driver == "xe"
                    && sorted_dir_entries(&dev.join("tile0"))
                        .iter()
                        .any(|p| {
                            p.file_name()
                                .and_then(|n| n.to_str())
                                .map(|n| n.starts_with("vram"))
                                .unwrap_or(false)
                        })
            }
            _ => false,
        };

        Some(Self {
            card,
            dev,
            slot,
            vendor,
            driver,
            hwmon,
            name,
            short_name,
            vram_total,
            discrete,
            prev_energy: None,
            prev_fdinfo: None,
            nvml_tried: false,
            nvml: None,
        })
    }

    fn suspended(&self) -> bool {
        read_trimmed(self.dev.join("power/runtime_status")).as_deref() == Some("suspended")
    }

    fn describe(&self) -> Json {
        let driver_version = if self.vendor == "nvidia" {
            fs::read_to_string("/proc/driver/nvidia/version")
                .ok()
                .and_then(|txt| {
                    let idx = txt.find("Kernel Module")?;
                    for tok in txt[idx..].split_whitespace().skip(2) {
                        if tok.chars().all(|c| c.is_ascii_digit() || c == '.') && tok.contains('.') {
                            return Some(tok.to_string());
                        }
                    }
                    None
                })
                .unwrap_or_default()
        } else if !self.driver.is_empty() {
            read_trimmed(format!("/sys/module/{}/version", self.driver)).unwrap_or_default()
        } else {
            String::new()
        };

        let mut obj = BTreeMap::new();
        obj.insert("id".into(), Json::Str(self.slot.clone()));
        obj.insert("vendor".into(), Json::Str(self.vendor.to_string()));
        obj.insert("name".into(), Json::Str(self.short_name.clone()));
        obj.insert("fullName".into(), Json::Str(self.name.clone()));
        obj.insert("driver".into(), Json::Str(self.driver.clone()));
        obj.insert("driverVersion".into(), Json::Str(driver_version));
        obj.insert("discrete".into(), Json::Bool(self.discrete));
        obj.insert("vramTotal".into(), Json::Float(self.vram_total));
        Json::Object(obj)
    }

    fn hwmon_num(&self, name: &str) -> Option<f64> {
        read_num(self.hwmon.as_ref()?.join(name))
    }

    fn sample(&mut self, now: f64) -> Json {
        let mut out = BTreeMap::new();
        out.insert("id".into(), Json::Str(self.slot.clone()));
        if self.discrete && self.suspended() {
            out.insert("state".into(), Json::Str("suspended".into()));
            return Json::Object(out);
        }
        out.insert("state".into(), Json::Str("active".into()));

        match self.vendor {
            "nvidia" => {
                if !self.nvml_tried {
                    self.nvml_tried = true;
                    self.nvml = Nvml::open();
                }
                let data = self
                    .nvml
                    .as_mut()
                    .and_then(|n| n.sample(&self.slot))
                    .or_else(|| nvidia_smi_sample(&self.slot));
                if let Some(d) = data {
                    out.extend(d);
                }
            }
            "amd" => {
                if let Some(busy) = read_num(self.dev.join("gpu_busy_percent")) {
                    out.insert("usage".into(), Json::Float(busy / 100.0));
                }
                if let Some(used) = read_num(self.dev.join("mem_info_vram_used")) {
                    if self.vram_total == 0.0 {
                        self.vram_total =
                            read_num(self.dev.join("mem_info_vram_total")).unwrap_or(0.0);
                    }
                    out.insert("vramUsed".into(), Json::Float(used));
                    out.insert("vramTotal".into(), Json::Float(self.vram_total));
                }
                let temp = if self.discrete {
                    self.hwmon_num("temp2_input")
                        .or_else(|| self.hwmon_num("temp1_input"))
                } else {
                    self.hwmon_num("temp1_input")
                };
                if let Some(t) = temp {
                    out.insert("temp".into(), Json::Float(t / 1000.0));
                }
                if let Some(p) = self
                    .hwmon_num("power1_average")
                    .or_else(|| self.hwmon_num("power1_input"))
                {
                    out.insert("power".into(), Json::Float(round1(p / 1e6)));
                }
                if let Some(sclk) = self.hwmon_num("freq1_input") {
                    out.insert("clock".into(), Json::Int((sclk / 1e6).round() as i64));
                }
                if let Some(mclk) = self.hwmon_num("freq2_input") {
                    out.insert("memClock".into(), Json::Int((mclk / 1e6).round() as i64));
                }
                if let Some(pwm) = self.hwmon_num("pwm1") {
                    out.insert("fan".into(), Json::Int((pwm / 255.0 * 100.0).round() as i64));
                }
            }
            "intel" => {
                let freq = read_num(self.card.join("gt_act_freq_mhz"))
                    .or_else(|| read_num(self.card.join("gt/gt0/rps_act_freq_mhz")))
                    .or_else(|| read_num(self.dev.join("tile0/gt0/freq0/act_freq")));
                if let Some(f) = freq {
                    out.insert("clock".into(), Json::Int(f.round() as i64));
                }
                let mut temp = self
                    .hwmon_num("temp2_input")
                    .or_else(|| self.hwmon_num("temp1_input"));
                if temp.is_none() {
                    for hw in sorted_dir_entries(Path::new("/sys/class/hwmon")) {
                        if read_trimmed(hw.join("name")).as_deref() == Some("coretemp") {
                            temp = read_num(hw.join("temp1_input"));
                            break;
                        }
                    }
                }
                if let Some(t) = temp {
                    out.insert("temp".into(), Json::Float(t / 1000.0));
                }
                if let Some(energy) = self.hwmon_num("energy1_input") {
                    let prev = self.prev_energy;
                    self.prev_energy = Some((now, energy));
                    if let Some((pt, pe)) = prev {
                        if now > pt && energy >= pe {
                            out.insert(
                                "power".into(),
                                Json::Float(round1((energy - pe) / 1e6 / (now - pt))),
                            );
                        }
                    }
                }
                if let Some(u) = self.intel_usage() {
                    out.insert("usage".into(), Json::Float(u));
                }
            }
            _ => {}
        }

        Json::Object(out)
    }

    fn intel_usage(&mut self) -> Option<f64> {
        let now_inst = Instant::now();
        let mut clients: FdInfoMap = HashMap::new();
        if let Ok(proc_rd) = fs::read_dir("/proc") {
            for pe in proc_rd.flatten() {
                let pname = pe.file_name();
                let Some(pstr) = pname.to_str() else { continue };
                if !pstr.chars().all(|c| c.is_ascii_digit()) {
                    continue;
                }
                let fd_dir = pe.path().join("fd");
                let Ok(fds) = fs::read_dir(&fd_dir) else {
                    continue;
                };
                for fde in fds.flatten() {
                    let Ok(target) = fs::read_link(fde.path()) else {
                        continue;
                    };
                    if !target.to_string_lossy().starts_with("/dev/dri/") {
                        continue;
                    }
                    let fdinfo_path = pe.path().join("fdinfo").join(fde.file_name());
                    let Ok(text) = fs::read_to_string(fdinfo_path) else {
                        continue;
                    };
                    let mut pdev: Option<&str> = None;
                    let mut cid: Option<&str> = None;
                    let mut busy: HashMap<String, u64> = HashMap::new();
                    let mut total: HashMap<String, u64> = HashMap::new();
                    for line in text.lines() {
                        if let Some(v) = line.strip_prefix("drm-pdev:") {
                            pdev = v.split_whitespace().next();
                        } else if let Some(v) = line.strip_prefix("drm-client-id:") {
                            cid = v.split_whitespace().next();
                        } else if let Some(rest) = line
                            .strip_prefix("drm-cycles-")
                            .or_else(|| line.strip_prefix("drm-engine-"))
                        {
                            if let Some((k, v)) = rest.split_once(':') {
                                if k != "capacity" {
                                    if let Some(num) =
                                        v.split_whitespace().next().and_then(|n| n.parse::<u64>().ok())
                                    {
                                        *busy.entry(k.to_string()).or_insert(0) += num;
                                    }
                                }
                            }
                        } else if let Some(rest) = line.strip_prefix("drm-total-cycles-") {
                            if let Some((k, v)) = rest.split_once(':') {
                                if let Some(num) =
                                    v.split_whitespace().next().and_then(|n| n.parse::<u64>().ok())
                                {
                                    let entry = total.entry(k.to_string()).or_insert(0);
                                    if num > *entry {
                                        *entry = num;
                                    }
                                }
                            }
                        }
                    }
                    if let Some(pd) = pdev {
                        if pd != self.slot {
                            continue;
                        }
                    }
                    let Some(cid_str) = cid else { continue };
                    if !clients.contains_key(cid_str) {
                        clients.insert(cid_str.to_string(), (busy, total));
                    }
                }
            }
        }

        let prev = self.prev_fdinfo.replace((now_inst, clients.clone()));
        let (prev_inst, prev_clients) = prev?;
        let dt_ns = now_inst.saturating_duration_since(prev_inst).as_nanos() as f64;
        let mut class_busy: HashMap<String, f64> = HashMap::new();

        for (cid, (busy, total)) in &clients {
            let Some((pbusy, ptotal)) = prev_clients.get(cid) else {
                continue;
            };
            for (cls, &val) in busy {
                let pv = *pbusy.get(cls).unwrap_or(&0);
                if val <= pv {
                    continue;
                }
                let db = (val - pv) as f64;
                let dt = if self.driver == "xe" {
                    let t = *total.get(cls).unwrap_or(&0);
                    let pt = *ptotal.get(cls).unwrap_or(&0);
                    if t <= pt {
                        continue;
                    }
                    (t - pt) as f64
                } else {
                    dt_ns
                };
                if dt > 0.0 {
                    *class_busy.entry(cls.clone()).or_insert(0.0) += db / dt;
                }
            }
        }
        let max_v = class_busy.values().copied().fold(0.0f64, f64::max);
        Some(max_v.min(1.0))
    }
}

fn find_gpus() -> Vec<Gpu> {
    let mut gpus = Vec::new();
    let mut seen = HashSet::new();
    for card in sorted_dir_entries(Path::new("/sys/class/drm")) {
        let Some(name) = card.file_name().and_then(|n| n.to_str()) else {
            continue;
        };
        if !name.starts_with("card") || name.contains('-') {
            continue;
        }
        let dev_class = read_trimmed(card.join("device/class")).unwrap_or_default();
        if !dev_class.starts_with("0x03") {
            continue;
        }
        if let Some(gpu) = Gpu::from_card(card) {
            if seen.insert(gpu.slot.clone()) {
                gpus.push(gpu);
            }
        }
    }
    gpus
}

fn pick_gpu_idx(gpus: &[Gpu], wanted: &str) -> Option<usize> {
    if gpus.is_empty() {
        return None;
    }
    if let Some(idx) = gpus.iter().position(|g| g.slot == wanted) {
        return Some(idx);
    }
    let rank = |v: &str| match v {
        "nvidia" => 3,
        "amd" => 2,
        "intel" => 1,
        _ => 0,
    };
    gpus.iter()
        .enumerate()
        .max_by_key(|(_, g)| (g.discrete, rank(g.vendor)))
        .map(|(i, _)| i)
}

// ───────────────────────────────────────────────────────────── fps cap & GameMode

fn fps_cap(log_path: Option<&str>) -> Option<i64> {
    let var_app = format!("{}/.var/app/", sys::home_dir().to_string_lossy());
    let conf = if let Some(lp) = log_path {
        if let Some(rest) = lp.strip_prefix(&var_app) {
            if let Some(app_id) = rest.split('/').next() {
                sys::home_dir()
                    .join(".var/app")
                    .join(app_id)
                    .join("config/MangoHud/MangoHud.conf")
            } else {
                mangohud_conf_path()
            }
        } else {
            mangohud_conf_path()
        }
    } else {
        mangohud_conf_path()
    };

    let text = fs::read_to_string(conf).unwrap_or_default();
    let mut cap: Option<i64> = None;
    for line in text.lines() {
        let trimmed = line.trim();
        if let Some(rest) = trimmed.strip_prefix("fps_limit") {
            let rest = rest.trim_start();
            if let Some(val) = rest.strip_prefix('=') {
                let digits: String = val
                    .trim_start()
                    .chars()
                    .take_while(|c| c.is_ascii_digit())
                    .collect();
                if let Ok(n) = digits.parse::<i64>() {
                    cap = if n > 0 { Some(n) } else { None };
                }
            }
        }
    }
    cap
}

fn gamemode_clients() -> Option<i64> {
    let out = sys::run_cmd_timeout(
        "busctl",
        &[
            "--user",
            "--auto-start=no",
            "get-property",
            "com.feralinteractive.GameMode",
            "/com/feralinteractive/GameMode",
            "com.feralinteractive.GameMode",
            "ClientCount",
        ],
        Duration::from_secs(1),
    )?;
    for tok in out.split_whitespace() {
        if let Ok(n) = tok.parse::<i64>() {
            return Some(n);
        }
    }
    None
}

// ───────────────────────────────────────────────────────────── network

struct PingState {
    rtts: VecDeque<f64>,
    window: VecDeque<bool>,
    last_at: Option<Instant>,
    gen_id: u64,
}

struct Net {
    target: String,
    iface: Option<String>,
    previous: Option<(f64, u64, u64)>,
    proc: Option<Child>,
    host: Option<String>,
    state: Arc<Mutex<PingState>>,
    gen_id: u64,
}

impl Drop for Net {
    fn drop(&mut self) {
        self.stop();
    }
}

impl Net {
    fn new(target: String) -> Self {
        Self {
            target: target.trim().to_string(),
            iface: None,
            previous: None,
            proc: None,
            host: None,
            state: Arc::new(Mutex::new(PingState {
                rtts: VecDeque::with_capacity(20),
                window: VecDeque::with_capacity(30),
                last_at: None,
                gen_id: 0,
            })),
            gen_id: 0,
        }
    }

    fn route() -> (Option<String>, Option<String>) {
        if let Ok(text) = fs::read_to_string("/proc/net/route") {
            let mut best: Option<(i64, String, u32)> = None;
            for line in text.lines().skip(1) {
                let fields: Vec<&str> = line.split_whitespace().collect();
                if fields.len() < 8 || fields[1] != "00000000" {
                    continue;
                }
                let Ok(metric) = fields[6].parse::<i64>() else {
                    continue;
                };
                let Ok(gw_u32) = u32::from_str_radix(fields[2], 16) else {
                    continue;
                };
                if best.as_ref().map_or(true, |b| metric < b.0) {
                    best = Some((metric, fields[0].to_string(), gw_u32));
                }
            }
            if let Some((_, iface, gw_u32)) = best {
                let bytes = gw_u32.to_le_bytes();
                let ip = Ipv4Addr::new(bytes[0], bytes[1], bytes[2], bytes[3]).to_string();
                return (Some(iface), Some(ip));
            }
        }

        if let Ok(text) = fs::read_to_string("/proc/net/ipv6_route") {
            let mut best6: Option<(u64, String, String)> = None;
            for line in text.lines() {
                let fields: Vec<&str> = line.split_whitespace().collect();
                if fields.len() < 10 {
                    continue;
                }
                let (dest, prefix, next_hop, metric_hex, flags_hex, iface) = (
                    fields[0], fields[1], fields[4], fields[5], fields[8], fields[9],
                );
                if dest != "00000000000000000000000000000000" || prefix != "00" || iface == "lo" {
                    continue;
                }
                let Ok(flags) = u64::from_str_radix(flags_hex, 16) else {
                    continue;
                };
                let Ok(metric) = u64::from_str_radix(metric_hex, 16) else {
                    continue;
                };
                if (flags & 1) == 0 {
                    continue;
                }
                if best6.as_ref().map_or(true, |b| metric < b.0) {
                    best6 = Some((metric, iface.to_string(), next_hop.to_string()));
                }
            }
            if let Some((_, iface, next_hop)) = best6 {
                if next_hop.len() == 32 && next_hop != "00000000000000000000000000000000" {
                    let mut octets = [0u8; 16];
                    let mut ok = true;
                    for i in 0..16 {
                        if let Ok(b) = u8::from_str_radix(&next_hop[i * 2..i * 2 + 2], 16) {
                            octets[i] = b;
                        } else {
                            ok = false;
                            break;
                        }
                    }
                    if ok {
                        let ip = Ipv6Addr::from(octets).to_string();
                        let gw = if ip.to_lowercase().starts_with("fe80:") {
                            format!("{}%{}", ip, iface)
                        } else {
                            ip
                        };
                        return (Some(iface), Some(gw));
                    }
                }
                return (Some(iface), None);
            }
        }
        (None, None)
    }

    fn counters(iface: &str) -> Option<(u64, u64)> {
        let text = fs::read_to_string("/proc/net/dev").ok()?;
        for line in text.lines() {
            let Some((name, rest)) = line.split_once(':') else {
                continue;
            };
            if name.trim() == iface {
                let fields: Vec<&str> = rest.split_whitespace().collect();
                if fields.len() >= 9 {
                    let rx = fields[0].parse::<u64>().ok()?;
                    let tx = fields[8].parse::<u64>().ok()?;
                    return Some((rx, tx));
                }
            }
        }
        None
    }

    fn stop(&mut self) {
        if let Some(mut c) = self.proc.take() {
            let _ = c.kill();
            let _ = c.wait();
        }
    }

    fn start(&mut self, host: Option<String>) {
        self.stop();
        self.host = host.clone();
        self.gen_id += 1;
        let my_gen = self.gen_id;
        if let Ok(mut st) = self.state.lock() {
            st.rtts.clear();
            st.window.clear();
            st.gen_id = my_gen;
        }
        let Some(host_str) = host else { return };
        if host_str.is_empty() || sys::which("ping").is_none() {
            return;
        }
        let Ok(mut child) =
            sys::spawn_with_pdeathsig("ping", &["-n", "-O", "-i", "1", "-W", "2", &host_str])
        else {
            return;
        };
        let Some(stdout) = child.stdout.take() else {
            let _ = child.kill();
            let _ = child.wait();
            return;
        };
        let state = Arc::clone(&self.state);
        thread::spawn(move || {
            let reader = BufReader::new(stdout);
            for line in reader.lines().map_while(Result::ok) {
                let parsed = if let Some(idx) = line.find("time=") {
                    let rest = &line[idx + 5..];
                    let num_str: String = rest
                        .chars()
                        .take_while(|c| c.is_ascii_digit() || *c == '.')
                        .collect();
                    num_str.parse::<f64>().ok().map(Some)
                } else if line.contains("no answer yet") || line.contains("Unreachable") {
                    Some(None)
                } else {
                    None
                };
                let Some(val) = parsed else { continue };
                if let Ok(mut st) = state.lock() {
                    if st.gen_id != my_gen {
                        return;
                    }
                    if st.window.len() == 30 {
                        st.window.pop_front();
                    }
                    st.window.push_back(val.is_some());
                    if let Some(rtt) = val {
                        if st.rtts.len() == 20 {
                            st.rtts.pop_front();
                        }
                        st.rtts.push_back(rtt);
                    }
                    st.last_at = Some(Instant::now());
                }
            }
        });
        self.proc = Some(child);
    }

    fn sample(&mut self, now: f64) -> Json {
        let (iface, gateway) = Self::route();
        let Some(iface) = iface else {
            self.iface = None;
            self.previous = None;
            self.stop();
            self.host = None;
            let mut obj = BTreeMap::new();
            obj.insert("online".into(), Json::Bool(false));
            return Json::Object(obj);
        };

        let counters = Self::counters(&iface);
        let mut down: Option<f64> = None;
        let mut up: Option<f64> = None;
        if let (Some((rx, tx)), Some((pt, prx, ptx))) = (counters, self.previous) {
            if self.iface.as_deref() == Some(iface.as_str()) {
                let dt = (now - pt).max(0.001);
                down = Some(rx.saturating_sub(prx) as f64 / dt);
                up = Some(tx.saturating_sub(ptx) as f64 / dt);
            }
        }
        self.iface = Some(iface.clone());
        self.previous = counters.map(|(rx, tx)| (now, rx, tx));

        let host = if !self.target.is_empty() {
            Some(self.target.clone())
        } else {
            gateway
        };
        let exited = self
            .proc
            .as_mut()
            .and_then(|c| c.try_wait().ok().flatten())
            .is_some();
        if host != self.host || exited {
            self.start(host.clone());
        }

        let (rtts, window, fresh) = if let Ok(st) = self.state.lock() {
            let fresh = st
                .last_at
                .map(|t| t.elapsed() < Duration::from_secs(4))
                .unwrap_or(false);
            (
                st.rtts.iter().copied().collect::<Vec<_>>(),
                st.window.iter().copied().collect::<Vec<_>>(),
                fresh,
            )
        } else {
            (Vec::new(), Vec::new(), false)
        };

        let jitter = if rtts.len() >= 2 {
            let sum: f64 = rtts.windows(2).map(|w| (w[0] - w[1]).abs()).sum();
            Some(sum / (rtts.len() - 1) as f64)
        } else {
            None
        };
        let ping_val = if fresh && *window.last().unwrap_or(&false) {
            rtts.last().copied()
        } else {
            None
        };
        let loss = if !window.is_empty() {
            let misses = window.iter().filter(|&&ok| !ok).count();
            Some(misses as f64 / window.len() as f64)
        } else {
            None
        };

        let mut obj = BTreeMap::new();
        obj.insert("online".into(), Json::Bool(true));
        obj.insert("iface".into(), Json::Str(iface));
        obj.insert(
            "target".into(),
            host.map(Json::Str).unwrap_or(Json::Null),
        );
        obj.insert("toGateway".into(), Json::Bool(self.target.is_empty()));
        obj.insert("down".into(), down.map(Json::Float).unwrap_or(Json::Null));
        obj.insert("up".into(), up.map(Json::Float).unwrap_or(Json::Null));
        obj.insert(
            "ping".into(),
            ping_val.map(Json::Float).unwrap_or(Json::Null),
        );
        obj.insert(
            "jitter".into(),
            jitter.map(Json::Float).unwrap_or(Json::Null),
        );
        obj.insert("loss".into(), loss.map(Json::Float).unwrap_or(Json::Null));
        Json::Object(obj)
    }
}

// ───────────────────────────────────────────────────────────── MangoHud FPS

fn percentile_sorted(sorted: &[f64], pct: f64) -> Option<f64> {
    if sorted.is_empty() {
        return None;
    }
    let k = (sorted.len() - 1) as f64 * pct;
    let lo = k.floor() as usize;
    let hi = k.ceil() as usize;
    if lo == hi {
        Some(sorted[lo])
    } else {
        Some(sorted[lo] + (sorted[hi] - sorted[lo]) * (k - lo as f64))
    }
}

fn parse_log_name(name: &str) -> (String, Option<f64>) {
    // Match ^(.*)_(\d{4}-\d{2}-\d{2})_(\d{2}-\d{2}-\d{2})\.csv$
    let stem = name.strip_suffix(".csv").unwrap_or(name);
    if stem.len() > 20 {
        let split_at = stem.len() - 20;
        let bytes = stem.as_bytes();
        if bytes[split_at] == b'_' && bytes[split_at + 11] == b'_' {
            let date_part = &stem[split_at + 1..split_at + 11];
            let time_part = &stem[split_at + 12..];
            let dp: Vec<i32> = date_part
                .split('-')
                .filter_map(|p| p.parse::<i32>().ok())
                .collect();
            let tp: Vec<i32> = time_part
                .split('-')
                .filter_map(|p| p.parse::<i32>().ok())
                .collect();
            if dp.len() == 3 && tp.len() == 3 {
                let mut tm = LibcTm {
                    tm_sec: tp[2],
                    tm_min: tp[1],
                    tm_hour: tp[0],
                    tm_mday: dp[2],
                    tm_mon: dp[1] - 1,
                    tm_year: dp[0] - 1900,
                    tm_wday: 0,
                    tm_yday: 0,
                    tm_isdst: -1,
                    tm_gmtoff: 0,
                    tm_zone: std::ptr::null(),
                };
                let ts = unsafe { mktime(&mut tm) };
                let started = if ts >= 0 { Some(ts as f64) } else { None };
                return (stem[..split_at].to_string(), started);
            }
        }
    }
    (stem.to_string(), None)
}

struct MangoLog {
    folders: Vec<PathBuf>,
    window: f64,
    stale_after: f64,
    path: Option<PathBuf>,
    handle: Option<File>,
    buffer: String,
    columns: Option<Vec<String>>,
    sysinfo_keys: Option<Vec<String>>,
    sysinfo: HashMap<String, String>,
    samples: VecDeque<(f64, f64)>,
    last_row: HashMap<String, f64>,
    last_fps: Option<f64>,
    last_frametime: Option<f64>,
    started_at: Option<f64>,
    process: String,
    frametimes: VecDeque<f64>,
}

impl MangoLog {
    fn new(folders: Vec<PathBuf>, window: f64, stale_after: f64) -> Self {
        for f in &folders {
            let _ = fs::create_dir_all(f);
        }
        let m = Self {
            folders,
            window,
            stale_after,
            path: None,
            handle: None,
            buffer: String::new(),
            columns: None,
            sysinfo_keys: None,
            sysinfo: HashMap::new(),
            samples: VecDeque::new(),
            last_row: HashMap::new(),
            last_fps: None,
            last_frametime: None,
            started_at: None,
            process: String::new(),
            frametimes: VecDeque::with_capacity(150),
        };
        m.prune(2.0 * 86400.0);
        m
    }

    fn prune(&self, max_age: f64) {
        let cutoff = now_unix() - max_age;
        for folder in &self.folders {
            let Ok(rd) = fs::read_dir(folder) else { continue };
            for e in rd.flatten() {
                let p = e.path();
                if p.extension().and_then(|s| s.to_str()) != Some("csv") {
                    continue;
                }
                if let Ok(meta) = e.metadata() {
                    if let Ok(mt) = meta.modified() {
                        if let Ok(d) = mt.duration_since(UNIX_EPOCH) {
                            if d.as_secs_f64() < cutoff {
                                let _ = fs::remove_file(&p);
                            }
                        }
                    }
                }
            }
        }
    }

    fn newest(&self) -> Option<(f64, PathBuf, String)> {
        let mut best: Option<(f64, PathBuf, String)> = None;
        for folder in &self.folders {
            let Ok(rd) = fs::read_dir(folder) else { continue };
            for e in rd.flatten() {
                let fname = e.file_name();
                let Some(name_str) = fname.to_str() else {
                    continue;
                };
                if !name_str.ends_with(".csv") || name_str.contains("summary") {
                    continue;
                }
                let Ok(meta) = e.metadata() else { continue };
                let Ok(mt) = meta.modified() else { continue };
                let Ok(d) = mt.duration_since(UNIX_EPOCH) else {
                    continue;
                };
                let secs = d.as_secs_f64();
                if best.as_ref().map_or(true, |b| secs > b.0) {
                    best = Some((secs, e.path(), name_str.to_string()));
                }
            }
        }
        best
    }

    fn open_log(&mut self, path: PathBuf, name: &str, now_mono: f64) -> io::Result<()> {
        let mut file = File::open(&path)?;
        self.path = Some(path);
        self.buffer.clear();
        self.columns = None;
        self.sysinfo_keys = None;
        self.sysinfo.clear();
        self.samples.clear();
        self.frametimes.clear();
        self.last_row.clear();
        self.last_fps = None;
        self.last_frametime = None;
        let (proc_name, started) = parse_log_name(name);
        self.process = proc_name;
        self.started_at = started;

        // skip_to_tail
        let mut header = vec![0u8; 4096];
        let n = file.read(&mut header)?;
        header.truncate(n);
        let cut = header
            .windows(5)
            .position(|w| w == b"\nfps,");
        let end = cut.and_then(|c| {
            header[c + 1..]
                .iter()
                .position(|&b| b == b'\n')
                .map(|rel| c + 1 + rel)
        });
        if let Some(end_pos) = end {
            let head_str = String::from_utf8_lossy(&header[..end_pos]).into_owned();
            for line in head_str.split('\n') {
                self.parse_line(line.trim(), now_mono);
            }
            let size = file.metadata().map(|m| m.len()).unwrap_or(0);
            let tail = 32 * 1024u64;
            let start_after = (end_pos + 1) as u64;
            let offset = start_after.max(size.saturating_sub(tail));
            file.seek(SeekFrom::Start(offset))?;
            if offset > start_after {
                // drop partial row
                let mut byte = [0u8; 1];
                while file.read(&mut byte)? == 1 {
                    if byte[0] == b'\n' {
                        break;
                    }
                }
            }
        } else {
            file.seek(SeekFrom::Start(0))?;
        }
        self.handle = Some(file);
        Ok(())
    }

    fn parse_line(&mut self, line: &str, now_mono: f64) {
        if line.is_empty() || line.starts_with('-') {
            return;
        }
        let fields: Vec<&str> = line.split(',').collect();
        if fields[0] == "os" {
            self.sysinfo_keys = Some(fields.iter().map(|s| s.to_string()).collect());
            return;
        }
        if self.sysinfo_keys.is_some() && self.columns.is_none() && fields[0] != "fps" {
            if let Some(keys) = self.sysinfo_keys.take() {
                for (k, v) in keys.into_iter().zip(fields.into_iter()) {
                    self.sysinfo.insert(k, v.to_string());
                }
            }
            return;
        }
        if fields[0] == "fps" {
            self.columns = Some(fields.iter().map(|s| s.to_string()).collect());
            return;
        }
        let Some(ref cols) = self.columns else {
            return;
        };
        let mut row: HashMap<String, f64> = HashMap::new();
        for (k, v) in cols.iter().zip(fields.iter()) {
            if let Ok(num) = v.parse::<f64>() {
                row.insert(k.clone(), num);
            }
        }
        let Some(&fps) = row.get("fps") else { return };
        let mut frametime = row.get("frametime").copied();
        if frametime.map_or(true, |ft| ft == 0.0) && fps > 0.0 {
            frametime = Some(1000.0 / fps);
        }
        self.last_row = row;
        self.last_fps = Some(fps);
        self.last_frametime = frametime;
        if let Some(ft) = frametime {
            if ft > 0.0 {
                self.samples.push_back((now_mono, ft));
                if self.frametimes.len() == 150 {
                    self.frametimes.pop_front();
                }
                self.frametimes.push_back(ft);
            }
        }
    }

    fn poll(&mut self, now_mono: f64) -> Json {
        if self.folders.is_empty() {
            let mut o = BTreeMap::new();
            o.insert("active".into(), Json::Bool(false));
            return Json::Object(o);
        }
        let newest = self.newest();
        let now_wall = now_unix();
        let Some((mtime, path, name)) = newest else {
            self.handle = None;
            self.path = None;
            let mut o = BTreeMap::new();
            o.insert("active".into(), Json::Bool(false));
            return Json::Object(o);
        };
        if now_wall - mtime > self.stale_after {
            self.handle = None;
            self.path = None;
            let mut o = BTreeMap::new();
            o.insert("active".into(), Json::Bool(false));
            return Json::Object(o);
        }
        if self.path.as_ref() != Some(&path) {
            if self.open_log(path, &name, now_mono).is_err() {
                let mut o = BTreeMap::new();
                o.insert("active".into(), Json::Bool(false));
                return Json::Object(o);
            }
        }
        if let Some(ref mut h) = self.handle {
            let mut buf = Vec::new();
            if h.read_to_end(&mut buf).is_ok() && !buf.is_empty() {
                self.buffer.push_str(&String::from_utf8_lossy(&buf));
                if let Some(last_nl) = self.buffer.rfind('\n') {
                    let complete = self.buffer[..last_nl].to_string();
                    self.buffer = self.buffer[last_nl + 1..].to_string();
                    for line in complete.split('\n') {
                        self.parse_line(line.trim(), now_mono);
                    }
                }
            }
        }

        while let Some(&(t, _)) = self.samples.front() {
            if now_mono - t > self.window {
                self.samples.pop_front();
            } else {
                break;
            }
        }

        let Some(last_fps) = self.last_fps else {
            let mut o = BTreeMap::new();
            o.insert("active".into(), Json::Bool(false));
            o.insert("process".into(), Json::Str(self.process.clone()));
            return Json::Object(o);
        };

        let mut fts: Vec<f64> = self
            .samples
            .iter()
            .filter_map(|&(_, ft)| if ft > 0.0 { Some(ft) } else { None })
            .collect();
        fts.sort_by(|a, b| a.total_cmp(b));

        let mut out = BTreeMap::new();
        out.insert("active".into(), Json::Bool(true));
        out.insert("process".into(), Json::Str(self.process.clone()));
        out.insert("fps".into(), Json::Float(last_fps));
        out.insert(
            "frametime".into(),
            self.last_frametime.map(Json::Float).unwrap_or(Json::Null),
        );
        out.insert(
            "frametimes".into(),
            Json::Array(
                self.frametimes
                    .iter()
                    .map(|&ft| Json::Float(round2(ft)))
                    .collect(),
            ),
        );
        out.insert(
            "elapsed".into(),
            self.started_at
                .map(|s| Json::Int((now_wall - s).round() as i64))
                .unwrap_or(Json::Null),
        );
        out.insert(
            "driver".into(),
            Json::Str(self.sysinfo.get("driver").cloned().unwrap_or_default()),
        );
        out.insert(
            "gpu".into(),
            Json::Str(self.sysinfo.get("gpu").cloned().unwrap_or_default()),
        );

        if !fts.is_empty() {
            let sum: f64 = fts.iter().sum();
            out.insert("avg".into(), Json::Float(1000.0 * fts.len() as f64 / sum));
            if let Some(p99) = percentile_sorted(&fts, 0.99) {
                out.insert("low1".into(), Json::Float(1000.0 / p99));
            }
            if let Some(p999) = percentile_sorted(&fts, 0.999) {
                out.insert("low01".into(), Json::Float(1000.0 / p999));
            }
            out.insert("min".into(), Json::Float(1000.0 / *fts.last().unwrap()));
            out.insert("max".into(), Json::Float(1000.0 / fts[0]));
            let median = percentile_sorted(&fts, 0.5).unwrap_or(0.0);
            let limit = (median * 2.0).max(median + 8.0);
            let stutters = fts.iter().filter(|&&ft| ft > limit).count();
            out.insert("stutters".into(), Json::Int(stutters as i64));
            let recent_t = self
                .samples
                .iter()
                .rev()
                .find(|&&(_, ft)| ft > limit)
                .map(|&(t, _)| t);
            out.insert(
                "stutterAgo".into(),
                recent_t
                    .map(|t| Json::Int((now_mono - t).round() as i64))
                    .unwrap_or(Json::Null),
            );
            out.insert(
                "stutterWorst".into(),
                if stutters > 0 {
                    Json::Float(*fts.last().unwrap())
                } else {
                    Json::Null
                },
            );
        }

        let cap = fps_cap(self.path.as_ref().and_then(|p| p.to_str()));
        out.insert("cap".into(), cap.map(Json::Int).unwrap_or(Json::Null));

        let mut extras = BTreeMap::new();
        for key in [
            "cpu_power",
            "gpu_power",
            "cpu_temp",
            "gpu_temp",
            "gpu_core_clock",
            "gpu_mem_clock",
            "gpu_vram_used",
            "gpu_load",
            "cpu_load",
        ] {
            if let Some(&v) = self.last_row.get(key) {
                extras.insert(key.to_string(), Json::Float(v));
            }
        }
        out.insert("extras".into(), Json::Object(extras));
        Json::Object(out)
    }
}

// ───────────────────────────────────────────────────────────── MangoHud config & arming

fn flatpak_installed(kind: &str, ref_name: &str) -> bool {
    let user_fp = sys::home_dir().join(".local/share/flatpak");
    [PathBuf::from("/var/lib/flatpak"), user_fp]
        .iter()
        .any(|root| root.join(kind).join(ref_name).is_dir())
}

fn log_dirs(folder: &str) -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    if !folder.is_empty() {
        dirs.push(PathBuf::from(folder));
        if flatpak_installed("app", STEAM_FLATPAK) {
            dirs.push(
                sys::home_dir()
                    .join(".var/app")
                    .join(STEAM_FLATPAK)
                    .join("cache/ii-perf-overlay"),
            );
        }
    }
    let var_app = sys::home_dir().join(".var/app");
    if let Ok(rd) = fs::read_dir(var_app) {
        for e in rd.flatten() {
            let p = e.path().join("cache/ii-perf-overlay");
            if p.is_dir() && !dirs.contains(&p) {
                dirs.push(p);
            }
        }
    }
    dirs
}

fn os_release() -> (String, Vec<String>) {
    let info = fs::read_to_string("/etc/os-release").unwrap_or_default();
    let mut id = String::new();
    let mut id_like = Vec::new();
    for line in info.lines() {
        if let Some(rest) = line.strip_prefix("ID=") {
            id = rest.trim().trim_matches('"').to_lowercase();
        } else if let Some(rest) = line.strip_prefix("ID_LIKE=") {
            id_like = rest
                .trim()
                .trim_matches('"')
                .to_lowercase()
                .split_whitespace()
                .map(|s| s.to_string())
                .collect();
        }
    }
    (id, id_like)
}

fn distro_install_command(pkg: &str) -> String {
    let (def, gentoo, debian) = match pkg {
        "ping" => ("iputils", "net-misc/iputils", "iputils-ping"),
        _ => ("mangohud", "games-util/mangohud", "mangohud"),
    };
    let (distro, like) = os_release();
    if Path::new("/run/ostree-booted").exists() {
        return format!("rpm-ostree install {}", def);
    }
    if matches!(distro.as_str(), "arch" | "endeavouros" | "cachyos")
        || like.iter().any(|s| s == "arch")
    {
        return format!("sudo pacman -S {}", def);
    }
    if distro == "gentoo" || like.iter().any(|s| s == "gentoo") {
        return format!("sudo emerge --ask {}", gentoo);
    }
    if distro == "fedora" || like.iter().any(|s| s == "fedora") {
        return format!("sudo dnf install {}", def);
    }
    if distro.starts_with("opensuse") || like.iter().any(|s| s == "opensuse" || s == "suse") {
        return format!("sudo zypper install {}", def);
    }
    if matches!(distro.as_str(), "debian" | "ubuntu")
        || like.iter().any(|s| s == "debian" || s == "ubuntu")
    {
        return format!("sudo apt install {}", debian);
    }
    format!("nix profile install nixpkgs#{}", def)
}

fn block_of(text: &str) -> &str {
    match text.split_once(BLOCK_START) {
        Some((_, after)) => after,
        None => "",
    }
}

fn mangohud_installed() -> bool {
    if sys::which("mangohud").is_some() {
        return true;
    }
    if let Ok(rd) = fs::read_dir("/usr/share/vulkan/implicit_layer.d") {
        for e in rd.flatten() {
            if let Some(n) = e.file_name().to_str() {
                if n.to_lowercase().contains("mangohud") && n.ends_with(".json") {
                    return true;
                }
            }
        }
    }
    for dir in ["/usr/lib/mangohud", "/usr/lib64/mangohud"] {
        if Path::new(dir).exists() {
            return true;
        }
    }
    false
}

fn mangohud_status(folder: &str) -> Json {
    let native_conf = mangohud_conf_path();
    let text = fs::read_to_string(&native_conf).unwrap_or_default();
    let needle = format!("output_folder={}", folder);
    let configured = text.contains(BLOCK_START) && text.contains(&needle);
    let blk = block_of(&text);
    let hidden = configured
        && blk.lines().any(|l| {
            let t = l.trim();
            t == "alpha=0" || t == "alpha=0.0" || t == "alpha=0.00"
        });
    let interval = blk.lines().find_map(|l| {
        let rest = l.trim().strip_prefix("log_interval=")?;
        rest.parse::<i64>().ok()
    });
    let home_str = sys::home_dir().to_string_lossy().into_owned();
    let conf_display = native_conf
        .to_string_lossy()
        .replacen(&home_str, "~", 1);

    let steam_flatpak = !folder.is_empty() && flatpak_installed("app", STEAM_FLATPAK);
    let flatpak_configured = if steam_flatpak {
        let app_dir = sys::home_dir().join(".var/app").join(STEAM_FLATPAK);
        let fconf = app_dir.join("config/MangoHud/MangoHud.conf");
        let fdir = app_dir.join("cache/ii-perf-overlay");
        let ftext = fs::read_to_string(fconf).unwrap_or_default();
        ftext.contains(BLOCK_START)
            && ftext.contains(&format!("output_folder={}", fdir.to_string_lossy()))
    } else {
        false
    };

    let mut out = BTreeMap::new();
    out.insert("installed".into(), Json::Bool(mangohud_installed()));
    out.insert("configured".into(), Json::Bool(configured));
    out.insert("hidden".into(), Json::Bool(hidden));
    out.insert(
        "interval".into(),
        interval.map(Json::Int).unwrap_or(Json::Null),
    );
    out.insert("confPath".into(), Json::Str(conf_display));
    out.insert(
        "installCommand".into(),
        Json::Str(distro_install_command("mangohud")),
    );
    out.insert("ping".into(), Json::Bool(sys::which("ping").is_some()));
    out.insert(
        "pingInstallCommand".into(),
        Json::Str(distro_install_command("ping")),
    );
    out.insert("steamFlatpak".into(), Json::Bool(steam_flatpak));
    out.insert(
        "flatpakLayer".into(),
        Json::Bool(flatpak_installed("runtime", FLATPAK_LAYER)),
    );
    out.insert(
        "flatpakInstallCommand".into(),
        Json::Str(format!("flatpak install flathub {}", FLATPAK_LAYER)),
    );
    out.insert("flatpakConfigured".into(), Json::Bool(flatpak_configured));
    Json::Object(out)
}

fn all_mangohud_confs() -> Vec<PathBuf> {
    let mut confs = vec![mangohud_conf_path()];
    let var_app = sys::home_dir().join(".var/app");
    if let Ok(rd) = fs::read_dir(var_app) {
        for e in rd.flatten() {
            let p = e.path().join("config/MangoHud/MangoHud.conf");
            if p.is_file() {
                confs.push(p);
            }
        }
    }
    confs
}

fn migrate_legacy_hide() {
    for conf in all_mangohud_confs() {
        let Ok(text) = fs::read_to_string(&conf) else {
            continue;
        };
        let Some(start) = text.find(BLOCK_START) else {
            continue;
        };
        let blk = &text[start..];
        let mut changed = false;
        let new_blk: Vec<String> = blk
            .lines()
            .map(|l| {
                let t = l.trim();
                if t == "no_display" || t.starts_with("no_display=") || t.starts_with("no_display ") {
                    changed = true;
                    "alpha=0\nbackground_alpha=0".to_string()
                } else {
                    l.to_string()
                }
            })
            .collect();
        if changed {
            let fixed = format!("{}{}\n", &text[..start], new_blk.join("\n"));
            let _ = fs::write(&conf, fixed);
        }
    }
}

fn samplers_alive() -> Vec<u32> {
    let dir = sampler_dir();
    let mut alive = Vec::new();
    let Ok(rd) = fs::read_dir(&dir) else {
        return alive;
    };
    for e in rd.flatten() {
        let fname = e.file_name();
        let Some(name) = fname.to_str() else { continue };
        let is_alive = if let Ok(pid) = name.parse::<u32>() {
            let cmd = fs::read(format!("/proc/{}/cmdline", pid))
                .ok()
                .map(|b| String::from_utf8_lossy(&b).into_owned())
                .unwrap_or_default();
            if cmd.contains("perf_monitor") || cmd.contains("perf-monitor") {
                alive.push(pid);
                true
            } else {
                false
            }
        } else {
            false
        };
        if !is_alive {
            let _ = fs::remove_file(e.path());
        }
    }
    alive
}

fn set_armed(armed: bool) {
    let value = if armed { "1" } else { "0" };
    for conf in all_mangohud_confs() {
        let Ok(text) = fs::read_to_string(&conf) else {
            continue;
        };
        let Some(start) = text.find(BLOCK_START) else {
            continue;
        };
        let Some(rel_end) = text[start..].find(BLOCK_END) else {
            continue;
        };
        let end = start + rel_end + BLOCK_END.len();
        let blk = &text[start..end];
        let mut changed = false;
        let new_blk: Vec<String> = blk
            .lines()
            .map(|l| {
                if let Some(rest) = l.strip_prefix("autostart_log=") {
                    if !rest.is_empty() && rest.chars().all(|c| c.is_ascii_digit()) {
                        let target = format!("autostart_log={}", value);
                        if l != target {
                            changed = true;
                        }
                        return target;
                    }
                }
                l.to_string()
            })
            .collect();
        if !changed {
            continue;
        }
        let fixed = format!("{}{}{}", &text[..start], new_blk.join("\n"), &text[end..]);
        let _ = fs::write(&conf, format!("{}\n", fixed.trim_end_matches('\n')));
    }
}

struct SamplerGuard {
    pid_file: PathBuf,
}

impl SamplerGuard {
    fn register() -> Self {
        let dir = sampler_dir();
        let _ = fs::create_dir_all(&dir);
        let pid_file = dir.join(std::process::id().to_string());
        let _ = File::create(&pid_file);
        set_armed(true);
        Self { pid_file }
    }
}

impl Drop for SamplerGuard {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.pid_file);
        if samplers_alive().is_empty() {
            set_armed(false);
        }
    }
}

// ───────────────────────────────────────────────────────────── entrypoints

fn run_sampler(args: &[String]) -> i32 {
    let mut interval_ms: u64 = 1000;
    let mut gpu_wanted = "auto".to_string();
    let mut mangohud_dir = String::new();
    let mut window_sec: f64 = 30.0;
    let mut enable_net = false;
    let mut ping_target = String::new();

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--interval" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    interval_ms = v;
                }
                i += 2;
            }
            "--gpu" if i + 1 < args.len() => {
                gpu_wanted = args[i + 1].clone();
                i += 2;
            }
            "--mangohud-dir" if i + 1 < args.len() => {
                mangohud_dir = args[i + 1].clone();
                i += 2;
            }
            "--window" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    window_sec = v;
                }
                i += 2;
            }
            "--net" => {
                enable_net = true;
                i += 1;
            }
            "--ping-target" if i + 1 < args.len() => {
                ping_target = args[i + 1].clone();
                i += 2;
            }
            _ => i += 1,
        }
    }

    migrate_legacy_hide();
    let _guard = SamplerGuard::register();
    let parent = unsafe { getppid() };
    let origin = Instant::now();

    let mut cpu = Cpu::new();
    let mut gpus = find_gpus();
    let gpu_idx = pick_gpu_idx(&gpus, &gpu_wanted);
    let mut mango = MangoLog::new(log_dirs(&mangohud_dir), window_sec, 3.0);
    let mut net = if enable_net {
        Some(Net::new(ping_target))
    } else {
        None
    };

    // Initial devices message
    let mut cpu_desc = BTreeMap::new();
    cpu_desc.insert("model".into(), Json::Str(cpu.model.clone()));
    cpu_desc.insert("threads".into(), Json::Int(cpu.threads as i64));
    cpu_desc.insert("hasPower".into(), Json::Bool(cpu.energy.is_some()));

    let mut dev_msg = BTreeMap::new();
    dev_msg.insert("t".into(), Json::Str("devices".into()));
    dev_msg.insert("cpu".into(), Json::Object(cpu_desc));
    if let Some(speed_mt) = read_ram_speed_mts() {
        let mut ram_desc = BTreeMap::new();
        ram_desc.insert("speedMt".into(), Json::Int(speed_mt as i64));
        dev_msg.insert("ram".into(), Json::Object(ram_desc));
    }
    dev_msg.insert(
        "gpus".into(),
        Json::Array(gpus.iter().map(|g| g.describe()).collect()),
    );
    dev_msg.insert(
        "selectedGpu".into(),
        Json::Str(
            gpu_idx
                .map(|idx| gpus[idx].slot.clone())
                .unwrap_or_default(),
        ),
    );
    dev_msg.insert("mangohud".into(), mangohud_status(&mangohud_dir));
    if !emit(&Json::Object(dev_msg)) {
        return 0;
    }

    let interval = Duration::from_millis(interval_ms.max(250));
    let mut tick: u64 = 0;
    let mut gamemode: Option<i64> = None;
    let mut gamemode_at: f64 = 0.0;

    while !sys::stop_requested() {
        if unsafe { getppid() } != parent {
            break;
        }
        let loop_start = Instant::now();
        let now = origin.elapsed().as_secs_f64();

        let mut sample = BTreeMap::new();
        sample.insert("t".into(), Json::Str("sample".into()));
        sample.insert("cpu".into(), cpu.sample(now));
        sample.insert("ram".into(), memory_sample());
        let all_gpu_samples: Vec<Json> = gpus.iter_mut().map(|g| g.sample(now)).collect();
        sample.insert(
            "gpu".into(),
            match gpu_idx {
                Some(idx) if idx < all_gpu_samples.len() => all_gpu_samples[idx].clone(),
                _ => Json::Null,
            },
        );
        sample.insert("gpuSamples".into(), Json::Array(all_gpu_samples));
        sample.insert("fps".into(), mango.poll(now));
        sample.insert(
            "net".into(),
            match net.as_mut() {
                Some(n) => n.sample(now),
                None => Json::Null,
            },
        );
        if now >= gamemode_at {
            gamemode = gamemode_clients();
            gamemode_at = now + 2.0;
        }
        sample.insert(
            "gamemode".into(),
            gamemode.map(Json::Int).unwrap_or(Json::Null),
        );
        if tick % 10 == 0 {
            sample.insert("mangohud".into(), mangohud_status(&mangohud_dir));
        }

        if !emit(&Json::Object(sample)) {
            break;
        }
        tick += 1;

        let elapsed = loop_start.elapsed();
        let sleep_dur = interval
            .checked_sub(elapsed)
            .unwrap_or(Duration::from_millis(50))
            .max(Duration::from_millis(50));
        // Sleep in small slices so SIGTERM responds immediately
        let wake_at = Instant::now() + sleep_dur;
        while Instant::now() < wake_at && !sys::stop_requested() {
            let rem = wake_at.saturating_duration_since(Instant::now());
            thread::sleep(rem.min(Duration::from_millis(50)));
        }
    }
    0
}

fn run_watch(args: &[String]) -> i32 {
    let mut mangohud_dir = String::new();
    let mut interval_ms: u64 = 500;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--mangohud-dir" if i + 1 < args.len() => {
                mangohud_dir = args[i + 1].clone();
                i += 2;
            }
            "--interval" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    interval_ms = v;
                }
                i += 2;
            }
            _ => i += 1,
        }
    }

    let _guard = SamplerGuard::register();
    let parent = unsafe { getppid() };
    let origin = Instant::now();
    let mut mango = MangoLog::new(log_dirs(&mangohud_dir), 30.0, 2.0);
    let mut last: Option<String> = None;
    let interval = Duration::from_millis(interval_ms.max(250));

    while !sys::stop_requested() && unsafe { getppid() } == parent {
        let now = origin.elapsed().as_secs_f64();
        let state = mango.poll(now);
        let active = state
            .get("active")
            .and_then(|v| match v {
                Json::Bool(b) => Some(*b),
                _ => None,
            })
            .unwrap_or(false);
        let process = if active {
            state
                .get("process")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string()
        } else {
            String::new()
        };
        if last.as_deref() != Some(process.as_str()) {
            let mut msg = BTreeMap::new();
            msg.insert("t".into(), Json::Str("game".into()));
            msg.insert("process".into(), Json::Str(process.clone()));
            if !emit(&Json::Object(msg)) {
                break;
            }
            last = Some(process);
        }
        let wake_at = Instant::now() + interval;
        while Instant::now() < wake_at && !sys::stop_requested() {
            let rem = wake_at.saturating_duration_since(Instant::now());
            thread::sleep(rem.min(Duration::from_millis(50)));
        }
    }
    0
}

pub fn run_gpu_usage() -> i32 {
    let mut gpus = find_gpus();
    if gpus.is_empty() {
        return 0;
    }
    let has_intel = gpus.iter().any(|g| g.vendor == "intel" && !g.suspended());
    let now = now_unix();
    if has_intel {
        for g in &mut gpus {
            if g.vendor == "intel" {
                let _ = g.sample(now);
            }
        }
        thread::sleep(Duration::from_millis(120));
    }
    let now2 = now_unix();
    let json_f64 = |map: &BTreeMap<String, Json>, key: &str| -> f64 {
        match map.get(key) {
            Some(Json::Float(v)) => *v,
            Some(Json::Int(v)) => *v as f64,
            _ => 0.0,
        }
    };
    for g in &mut gpus {
        let sample = g.sample(now2);
        let Json::Object(map) = sample else { continue };
        let suspended = matches!(map.get("state"), Some(Json::Str(s)) if s == "suspended");
        let usage_pct = if suspended {
            0
        } else {
            (json_f64(&map, "usage") * 100.0).round().clamp(0.0, 100.0) as i64
        };
        let vram_used_kb = if suspended {
            0
        } else {
            (json_f64(&map, "vramUsed") / 1024.0).round().max(0.0) as i64
        };
        let vram_total_kb = if suspended {
            (g.vram_total / 1024.0).round().max(0.0) as i64
        } else {
            let t = json_f64(&map, "vramTotal");
            let bytes = if t > 0.0 { t } else { g.vram_total };
            (bytes / 1024.0).round().max(0.0) as i64
        };
        let temp_c = if suspended {
            0
        } else {
            json_f64(&map, "temp").round().max(0.0) as i64
        };
        let clean_name = g.short_name.replace('|', " ");
        println!(
            "{}|{}|{}|{}|{}|{}",
            g.vendor, clean_name, usage_pct, vram_used_kb, vram_total_kb, temp_c
        );
    }
    0
}

pub fn run(args: &[String]) -> i32 {
    sys::set_pdeathsig(sys::SIGKILL);
    sys::install_stop_handlers();

    let Some(sub) = args.first().map(|s| s.as_str()) else {
        eprintln!("Usage: qscrow-core perf-monitor <run|watch> [args...]");
        return 2;
    };
    match sub {
        "run" => run_sampler(&args[1..]),
        "watch" => run_watch(&args[1..]),
        other => {
            eprintln!("Unknown perf-monitor subcommand: {}", other);
            2
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shorten_names_and_log_filename() {
        assert_eq!(
            shorten_cpu_name("AMD Ryzen 7 7800X3D 8-Core Processor"),
            "Ryzen 7 7800X3D"
        );
        assert_eq!(
            shorten_cpu_name("Intel(R) Core(TM) i7-13700H CPU @ 2.40GHz"),
            "Core i7-13700H"
        );
        assert_eq!(
            shorten_gpu_name("NVIDIA Corporation AD106M [GeForce RTX 4060 Max-Q / Mobile]"),
            "RTX 4060 Max-Q"
        );
        let (proc_name, started) = parse_log_name("Cyberpunk2077_2026-12-27_03-15-00.csv");
        assert_eq!(proc_name, "Cyberpunk2077");
        assert!(started.is_some());
    }
}
