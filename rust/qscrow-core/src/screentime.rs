use crate::json::{self, Json};
use crate::sys;
use std::collections::BTreeMap;
use std::env;
use std::fs::{self, OpenOptions};
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

const TICK_SECS: u64 = 2;
const MAX_TICK_DELTA_SECS: f64 = 6.0;

fn get_btime() -> i64 {
    if let Ok(content) = fs::read_to_string("/proc/stat") {
        for line in content.lines() {
            if let Some(rest) = line.strip_prefix("btime ") {
                if let Ok(val) = rest.trim().parse::<i64>() {
                    return val;
                }
            }
        }
    }
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn get_uptime() -> Option<i64> {
    let content = fs::read_to_string("/proc/uptime").ok()?;
    let first = content.split_whitespace().next()?;
    let val: f64 = first.parse().ok()?;
    Some(val as i64)
}

fn is_locked() -> bool {
    let Ok(entries) = fs::read_dir("/proc") else {
        return false;
    };
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(s) = name.to_str() else { continue };
        if !s.bytes().all(|b| b.is_ascii_digit()) {
            continue;
        }
        if let Ok(comm) = fs::read_to_string(entry.path().join("comm")) {
            let trimmed = comm.trim();
            if matches!(trimmed, "hyprlock" | "gtklock" | "swaylock") {
                return true;
            }
        }
    }
    false
}

fn hypr_socket_path() -> Option<PathBuf> {
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if sig.is_empty() {
        return None;
    }
    let runtime = env::var("XDG_RUNTIME_DIR").unwrap_or_else(|_| "/tmp".to_string());
    let primary = PathBuf::from(&runtime)
        .join("hypr")
        .join(&sig)
        .join(".socket.sock");
    if primary.exists() {
        return Some(primary);
    }
    let fallback = PathBuf::from("/tmp/hypr").join(&sig).join(".socket.sock");
    if fallback.exists() {
        return Some(fallback);
    }
    None
}

fn query_active_window_json() -> Option<String> {
    if let Some(sock) = hypr_socket_path() {
        if let Ok(mut stream) = UnixStream::connect(&sock) {
            let _ = stream.set_read_timeout(Some(Duration::from_millis(500)));
            let _ = stream.set_write_timeout(Some(Duration::from_millis(500)));
            if stream.write_all(b"j/activewindow").is_ok() {
                let mut buf = Vec::with_capacity(1024);
                if stream.read_to_end(&mut buf).is_ok() {
                    if let Ok(s) = String::from_utf8(buf) {
                        if !s.trim().is_empty() {
                            return Some(s);
                        }
                    }
                }
            }
        }
    }
    sys::run_cmd_timeout(
        "hyprctl",
        &["activewindow", "-j"],
        Duration::from_millis(1500),
    )
}

fn get_active_window_class() -> String {
    let Some(out) = query_active_window_json() else {
        return String::new();
    };
    let Ok(parsed) = json::parse(&out) else {
        return String::new();
    };
    parsed
        .get("class")
        .and_then(|v| v.as_str())
        .map(|s| s.trim().to_string())
        .unwrap_or_default()
}

struct State {
    btime: i64,
    date: String,
    total_screentime: i64,
    total_uptime: i64,
    apps: BTreeMap<String, i64>,
    hourly_usage: [i64; 24],
}

impl State {
    fn fresh(btime: i64, date: String) -> Self {
        Self {
            btime,
            date,
            total_screentime: 0,
            total_uptime: 0,
            apps: BTreeMap::new(),
            hourly_usage: [0; 24],
        }
    }

    /// Reload persisted screen time for the current calendar day.
    /// Intentionally keyed strictly on `date` (NOT `/proc/stat` `btime`),
    /// because Linux `btime` drifts by ±1s on suspend/resume and NTP sync —
    /// keying on `btime` wiped the user's entire day after sleep or lock!
    fn from_json(val: &Json, current_btime: i64, today: &str) -> Option<Self> {
        let saved_date = val.get("date").and_then(|v| v.as_str())?;
        if saved_date != today {
            return None;
        }
        let mut state = Self::fresh(current_btime, today.to_string());
        state.total_screentime = val
            .get("total_screentime")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
            .max(0);
        state.total_uptime = val
            .get("total_uptime")
            .and_then(|v| v.as_i64())
            .unwrap_or(0)
            .max(0);
        if let Some(apps) = val.get("apps").and_then(|v| v.as_object()) {
            for (k, v) in apps {
                if let Some(n) = v.as_i64() {
                    if n > 0 {
                        state.apps.insert(k.clone(), n);
                    }
                }
            }
        }
        if let Some(hourly) = val.get("hourly_usage").and_then(|v| v.as_object()) {
            for h in 0..24usize {
                if let Some(n) = hourly.get(&h.to_string()).and_then(|v| v.as_i64()) {
                    state.hourly_usage[h] = n.clamp(0, 3600);
                }
            }
        }
        Some(state)
    }

    fn to_json(&self) -> Json {
        let mut root = BTreeMap::new();
        root.insert("btime".to_string(), Json::Int(self.btime));
        root.insert("date".to_string(), Json::Str(self.date.clone()));
        root.insert(
            "total_screentime".to_string(),
            Json::Int(self.total_screentime),
        );
        root.insert("total_uptime".to_string(), Json::Int(self.total_uptime));

        let mut apps = BTreeMap::new();
        for (k, v) in &self.apps {
            apps.insert(k.clone(), Json::Int(*v));
        }
        root.insert("apps".to_string(), Json::Object(apps));

        let mut hourly = BTreeMap::new();
        for h in 0..24usize {
            hourly.insert(h.to_string(), Json::Int(self.hourly_usage[h]));
        }
        root.insert("hourly_usage".to_string(), Json::Object(hourly));

        Json::Object(root)
    }
}

pub fn run() -> i32 {
    sys::set_pdeathsig(sys::SIGTERM);
    sys::install_stop_handlers();

    let cache_dir = sys::xdg_cache_home();
    let _ = fs::create_dir_all(&cache_dir);
    let cache_path = cache_dir.join("screentime.json");
    let lock_path = cache_dir.join("screentime.lock");

    let Ok(lock_file) = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(false)
        .open(&lock_path)
    else {
        return 1;
    };

    // Wait briefly for a stopping predecessor (e.g. rapid lock -> unlock)
    // instead of immediately giving up and leaving tracking dead.
    let mut locked = false;
    for _ in 0..15 {
        if sys::try_flock_exclusive(&lock_file) {
            locked = true;
            break;
        }
        if sys::stop_requested() {
            return 0;
        }
        thread::sleep(Duration::from_millis(100));
    }
    if !locked {
        return 0;
    }

    let btime = get_btime();
    let (today, _) = sys::local_date_and_hour();
    let mut state = fs::read_to_string(&cache_path)
        .ok()
        .and_then(|raw| json::parse(&raw).ok())
        .and_then(|v| State::from_json(&v, btime, &today))
        .unwrap_or_else(|| State::fresh(btime, today));

    // Persist immediately on startup so UI always reflects reloaded day state.
    let _ = sys::write_atomic(&cache_path, &state.to_json().to_string_pretty());

    // Measure exact CLOCK_MONOTONIC elapsed time (pauses automatically during
    // Linux suspend/sleep, and eliminates systematic 5-12% sleep-loop drift).
    let mut last_tick = Instant::now();
    let mut frac_secs: f64 = 0.0;

    while !sys::stop_requested() {
        for _ in 0..(TICK_SECS * 10) {
            if sys::stop_requested() {
                break;
            }
            thread::sleep(Duration::from_millis(100));
        }

        let now_mono = Instant::now();
        let raw_dt = now_mono.duration_since(last_tick).as_secs_f64();
        last_tick = now_mono;
        let dt = raw_dt.clamp(0.0, MAX_TICK_DELTA_SECS);

        let (now_date, curr_hour) = sys::local_date_and_hour();
        if state.date != now_date {
            state = State::fresh(get_btime(), now_date);
            frac_secs = 0.0;
        }

        if let Some(up) = get_uptime() {
            state.total_uptime = up;
        }

        if !is_locked() && dt > 0.0 {
            frac_secs += dt;
            let whole = frac_secs.floor() as i64;
            if whole > 0 {
                frac_secs -= whole as f64;
                let active_class = get_active_window_class();
                state.total_screentime += whole;

                let idx = (curr_hour as usize).min(23);
                state.hourly_usage[idx] = (state.hourly_usage[idx] + whole).min(3600);

                if !active_class.is_empty() {
                    *state.apps.entry(active_class).or_insert(0) += whole;
                }
            }
        }

        let payload = state.to_json().to_string_pretty();
        let _ = sys::write_atomic(&cache_path, &payload);
    }

    sys::funlock(&lock_file);
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn persists_across_btime_drift_and_resets_on_new_date() {
        let mut s = State::fresh(1000, "2026-12-29".to_string());
        s.total_screentime = 4200;
        s.hourly_usage[14] = 1800;
        s.apps.insert("kitty".to_string(), 3000);
        let json = s.to_json();

        // Simulate sleep/suspend causing /proc/stat btime drift (+2s) on same day
        let reloaded = State::from_json(&json, 1002, "2026-12-29").expect("must persist on same day");
        assert_eq!(reloaded.total_screentime, 4200);
        assert_eq!(reloaded.hourly_usage[14], 1800);
        assert_eq!(reloaded.apps.get("kitty"), Some(&3000));

        // Next calendar day must reset cleanly
        assert!(State::from_json(&json, 1002, "2026-12-30").is_none());
    }
}
