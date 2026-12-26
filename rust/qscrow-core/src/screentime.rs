use crate::json::{self, Json};
use crate::sys;
use std::collections::BTreeMap;
use std::fs::{self, OpenOptions};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const INTERVAL_SECS: i64 = 2;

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

fn get_active_window_class() -> String {
    let Some(out) = sys::run_cmd_timeout(
        "hyprctl",
        &["activewindow", "-j"],
        Duration::from_millis(1500),
    ) else {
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

    fn from_json(val: &Json, expected_btime: i64, today: &str) -> Option<Self> {
        let btime = val.get("btime")?.as_i64()?;
        if btime != expected_btime {
            return None;
        }
        if let Some(d) = val.get("date").and_then(|v| v.as_str()) {
            if d != today {
                return None;
            }
        }
        let mut state = Self::fresh(btime, today.to_string());
        state.total_screentime = val
            .get("total_screentime")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        state.total_uptime = val
            .get("total_uptime")
            .and_then(|v| v.as_i64())
            .unwrap_or(0);
        if let Some(apps) = val.get("apps").and_then(|v| v.as_object()) {
            for (k, v) in apps {
                if let Some(n) = v.as_i64() {
                    state.apps.insert(k.clone(), n);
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
    if !sys::try_flock_exclusive(&lock_file) {
        return 0;
    }

    let btime = get_btime();
    let (today, _) = sys::local_date_and_hour();
    let mut state = fs::read_to_string(&cache_path)
        .ok()
        .and_then(|raw| json::parse(&raw).ok())
        .and_then(|v| State::from_json(&v, btime, &today))
        .unwrap_or_else(|| State::fresh(btime, today));

    while !sys::stop_requested() {
        let (now_date, curr_hour) = sys::local_date_and_hour();
        if state.date != now_date {
            state = State::fresh(btime, now_date);
        }

        if let Some(up) = get_uptime() {
            state.total_uptime = up;
        }

        if !is_locked() {
            let active_class = get_active_window_class();
            state.total_screentime += INTERVAL_SECS;

            let idx = (curr_hour as usize).min(23);
            state.hourly_usage[idx] = (state.hourly_usage[idx] + INTERVAL_SECS).min(3600);

            if !active_class.is_empty() {
                *state.apps.entry(active_class).or_insert(0) += INTERVAL_SECS;
            }
        }

        let payload = state.to_json().to_string_pretty();
        let _ = sys::write_atomic(&cache_path, &payload);

        for _ in 0..(INTERVAL_SECS * 4) {
            if sys::stop_requested() {
                break;
            }
            thread::sleep(Duration::from_millis(250));
        }
    }

    sys::funlock(&lock_file);
    0
}
