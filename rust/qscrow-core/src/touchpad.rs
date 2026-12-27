use crate::sys;
use std::collections::{HashMap, HashSet};
use std::fs::{self, File, OpenOptions};
use std::io::Read;
use std::os::unix::fs::OpenOptionsExt;
use std::os::unix::io::AsRawFd;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::thread;
use std::time::Duration;

const DEFAULT_MAX_MS: f64 = 300.0;
const DEFAULT_MAX_MM: f64 = 6.0;
const FALLBACK_RESOLUTION: f64 = 12.0;

const EV_SYN: u16 = 0x00;
const SYN_REPORT: u16 = 0x00;
const EV_ABS: u16 = 0x03;

const ABS_MT_SLOT: u16 = 0x2f;
const ABS_MT_POSITION_X: u16 = 0x35;
const ABS_MT_POSITION_Y: u16 = 0x36;
const ABS_MT_TOOL_TYPE: u16 = 0x37;
const ABS_MT_TRACKING_ID: u16 = 0x39;
const MT_TOOL_FINGER: i32 = 0;

const O_NONBLOCK: i32 = 0o4000;

#[repr(C)]
#[derive(Default, Clone, Copy)]
struct InputAbsInfo {
    value: i32,
    minimum: i32,
    maximum: i32,
    fuzz: i32,
    flat: i32,
    resolution: i32,
}

#[repr(C)]
#[derive(Default, Clone, Copy)]
struct InputEvent {
    tv_sec: isize,
    tv_usec: isize,
    ev_type: u16,
    code: u16,
    value: i32,
}

extern "C" {
    fn ioctl(fd: i32, request: usize, ...) -> i32;
}

const fn ioc_read(ty: usize, nr: usize, size: usize) -> usize {
    (2usize << 30) | (size << 16) | (ty << 8) | nr
}

const EVIOCGNAME_256: usize = ioc_read(b'E' as usize, 0x06, 256);
const EVIOCGBIT_ABS_64: usize = ioc_read(b'E' as usize, 0x20 + EV_ABS as usize, 64);
const EVIOCGABS_MT_X: usize = ioc_read(
    b'E' as usize,
    0x40 + ABS_MT_POSITION_X as usize,
    std::mem::size_of::<InputAbsInfo>(),
);

fn move_units_for_mm(mm: f64, resolution: f64) -> f64 {
    if resolution > 0.0 {
        mm * resolution
    } else {
        mm * FALLBACK_RESOLUTION
    }
}

struct TapTracker {
    max_ms: f64,
    max_move_units: f64,
    slots: HashMap<i32, [f64; 3]>, // slot -> [start_x, start_y, max_disp]
    displacements: Vec<f64>,
    first_down_t: Option<f64>,
    peak: usize,
}

impl TapTracker {
    fn new(max_ms: f64, max_move_units: f64) -> Self {
        Self {
            max_ms,
            max_move_units,
            slots: HashMap::new(),
            displacements: Vec::new(),
            first_down_t: None,
            peak: 0,
        }
    }

    fn reset(&mut self) {
        self.slots.clear();
        self.displacements.clear();
        self.first_down_t = None;
        self.peak = 0;
    }

    fn feed(&mut self, slot: i32, active: bool, x: i32, y: i32, t_ms: f64) -> Option<usize> {
        let xf = x as f64;
        let yf = y as f64;
        if active {
            if let Some(entry) = self.slots.get_mut(&slot) {
                let d = (xf - entry[0]).hypot(yf - entry[1]);
                if d > entry[2] {
                    entry[2] = d;
                }
            } else {
                self.slots.insert(slot, [xf, yf, 0.0]);
                if self.first_down_t.is_none() {
                    self.first_down_t = Some(t_ms);
                }
                if self.slots.len() > self.peak {
                    self.peak = self.slots.len();
                }
            }
            return None;
        }

        let mut entry = self.slots.remove(&slot)?;
        let d = (xf - entry[0]).hypot(yf - entry[1]);
        if d > entry[2] {
            entry[2] = d;
        }
        self.displacements.push(entry[2]);
        if !self.slots.is_empty() {
            return None;
        }

        let duration = match self.first_down_t {
            Some(start) => t_ms - start,
            None => f64::INFINITY,
        };
        let result = if (3..=5).contains(&self.peak)
            && duration <= self.max_ms
            && self.displacements.iter().all(|&d| d <= self.max_move_units)
        {
            Some(self.peak)
        } else {
            None
        };
        self.reset();
        result
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum PendingKind {
    Down,
    Move,
    Up,
}

struct DeviceSession {
    path: String,
    name: String,
    file: File,
    tracker: TapTracker,
    slot: i32,
    positions: HashMap<i32, [i32; 2]>,
    palm_slots: HashSet<i32>,
    pending: HashMap<i32, PendingKind>,
}

impl DeviceSession {
    fn new(path: String, name: String, file: File, tracker: TapTracker) -> Self {
        Self {
            path,
            name,
            file,
            tracker,
            slot: 0,
            positions: HashMap::new(),
            palm_slots: HashSet::new(),
            pending: HashMap::new(),
        }
    }

    fn handle(&mut self, ev: &InputEvent) {
        if ev.ev_type != EV_ABS {
            return;
        }
        match ev.code {
            ABS_MT_SLOT => self.slot = ev.value,
            ABS_MT_POSITION_X => {
                self.positions.entry(self.slot).or_insert([0, 0])[0] = ev.value;
                self.pending.entry(self.slot).or_insert(PendingKind::Move);
            }
            ABS_MT_POSITION_Y => {
                self.positions.entry(self.slot).or_insert([0, 0])[1] = ev.value;
                self.pending.entry(self.slot).or_insert(PendingKind::Move);
            }
            ABS_MT_TOOL_TYPE => {
                if ev.value != MT_TOOL_FINGER {
                    self.palm_slots.insert(self.slot);
                } else {
                    self.palm_slots.remove(&self.slot);
                }
            }
            ABS_MT_TRACKING_ID => {
                self.pending.insert(
                    self.slot,
                    if ev.value >= 0 {
                        PendingKind::Down
                    } else {
                        PendingKind::Up
                    },
                );
            }
            _ => {}
        }
    }

    fn flush<F: FnMut(usize)>(&mut self, t_ms: f64, mut on_tap: F) {
        let pending = std::mem::take(&mut self.pending);
        for (slot, kind) in pending {
            let [x, y] = *self.positions.get(&slot).unwrap_or(&[0, 0]);
            if self.palm_slots.contains(&slot) && kind != PendingKind::Up {
                continue;
            }
            if let Some(fingers) = self.tracker.feed(slot, kind != PendingKind::Up, x, y, t_ms) {
                on_tap(fingers);
            }
            if kind == PendingKind::Up {
                self.positions.remove(&slot);
                self.palm_slots.remove(&slot);
            }
        }
    }
}

fn device_name(fd: i32) -> String {
    let mut buf = [0u8; 256];
    let rc = unsafe { ioctl(fd, EVIOCGNAME_256, buf.as_mut_ptr()) };
    if rc < 0 {
        return String::new();
    }
    let end = buf.iter().position(|&b| b == 0).unwrap_or(buf.len());
    String::from_utf8_lossy(&buf[..end]).into_owned()
}

fn has_abs_mt_tracking_id(fd: i32) -> bool {
    let mut bits = [0u8; 64];
    let rc = unsafe { ioctl(fd, EVIOCGBIT_ABS_64, bits.as_mut_ptr()) };
    if rc < 0 {
        return false;
    }
    let idx = (ABS_MT_TRACKING_ID as usize) / 8;
    let bit = (ABS_MT_TRACKING_ID as usize) % 8;
    idx < bits.len() && (bits[idx] & (1u8 << bit)) != 0
}

fn abs_mt_x_resolution(fd: i32) -> f64 {
    let mut info = InputAbsInfo::default();
    let rc = unsafe { ioctl(fd, EVIOCGABS_MT_X, &mut info as *mut InputAbsInfo) };
    if rc >= 0 && info.resolution > 0 {
        info.resolution as f64
    } else {
        FALLBACK_RESOLUTION
    }
}

fn list_event_paths() -> Vec<PathBuf> {
    let mut out = Vec::new();
    let Ok(rd) = fs::read_dir("/dev/input") else {
        return out;
    };
    for e in rd.flatten() {
        if let Some(name) = e.file_name().to_str() {
            if name.starts_with("event") && name[5..].chars().all(|c| c.is_ascii_digit()) {
                out.push(e.path());
            }
        }
    }
    out.sort();
    out
}

fn open_evdev(path: &PathBuf) -> Option<File> {
    OpenOptions::new()
        .read(true)
        .custom_flags(O_NONBLOCK)
        .open(path)
        .ok()
}

fn discover_devices(override_sel: Option<&str>) -> Vec<(String, String, File)> {
    let mut found = Vec::new();
    if let Some(sel) = override_sel {
        if sel.starts_with('/') {
            let pb = PathBuf::from(sel);
            if let Some(file) = open_evdev(&pb) {
                let name = device_name(file.as_raw_fd());
                found.push((sel.to_string(), name, file));
            }
            return found;
        }
        let sel_low = sel.to_lowercase();
        for pb in list_event_paths() {
            let Some(file) = open_evdev(&pb) else {
                continue;
            };
            let name = device_name(file.as_raw_fd());
            if name.to_lowercase().contains(&sel_low) {
                found.push((pb.to_string_lossy().into_owned(), name, file));
            }
        }
        return found;
    }

    for pb in list_event_paths() {
        let Some(file) = open_evdev(&pb) else {
            continue;
        };
        let fd = file.as_raw_fd();
        if !has_abs_mt_tracking_id(fd) {
            continue;
        }
        let name = device_name(fd);
        if !name.to_lowercase().contains("touchpad") {
            continue;
        }
        found.push((pb.to_string_lossy().into_owned(), name, file));
    }
    found
}

fn dispatch_ripple(fingers: usize) -> bool {
    let expr = format!("hl.dsp.global(\"quickshell:mouseClickRipple:finger{}\")", fingers);
    Command::new("hyprctl")
        .args(["dispatch", &expr])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

pub fn run(args: &[String]) -> i32 {
    sys::set_pdeathsig(sys::SIGKILL);
    sys::install_stop_handlers();

    let mut device_sel: Option<String> = None;
    let mut max_ms = DEFAULT_MAX_MS;
    let mut max_mm = DEFAULT_MAX_MM;
    let mut dry_run = false;
    let mut verbose = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--device" if i + 1 < args.len() => {
                device_sel = Some(args[i + 1].clone());
                i += 2;
            }
            "--max-ms" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse::<f64>() {
                    max_ms = v;
                }
                i += 2;
            }
            "--max-mm" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse::<f64>() {
                    max_mm = v;
                }
                i += 2;
            }
            "--dry-run" => {
                dry_run = true;
                i += 1;
            }
            "--verbose" => {
                verbose = true;
                i += 1;
            }
            _ => i += 1,
        }
    }

    let ev_size = std::mem::size_of::<InputEvent>();
    let mut raw_buf = vec![0u8; ev_size * 64];

    while !sys::stop_requested() {
        let devices = discover_devices(device_sel.as_deref());
        if devices.is_empty() {
            if verbose || dry_run {
                eprintln!("touchpad-tap-ripple: no touchpad found; retrying in 2s");
            }
            for _ in 0..20 {
                if sys::stop_requested() {
                    return 0;
                }
                thread::sleep(Duration::from_millis(100));
            }
            continue;
        }

        let mut sessions: Vec<DeviceSession> = devices
            .into_iter()
            .map(|(path, name, file)| {
                let res = abs_mt_x_resolution(file.as_raw_fd());
                let tracker = TapTracker::new(max_ms, move_units_for_mm(max_mm, res));
                if verbose || dry_run {
                    eprintln!("touchpad-tap-ripple: watching touchpad {} ({})", path, name);
                }
                DeviceSession::new(path, name, file, tracker)
            })
            .collect();

        while !sessions.is_empty() && !sys::stop_requested() {
            let mut pfds: Vec<sys::PollFd> = sessions
                .iter()
                .map(|s| sys::PollFd {
                    fd: s.file.as_raw_fd(),
                    events: sys::POLLIN,
                    revents: 0,
                })
                .collect();

            let rc = sys::poll_fds(&mut pfds, 1000);
            if rc <= 0 {
                continue;
            }

            let mut to_remove: Vec<usize> = Vec::new();
            for (idx, pfd) in pfds.iter().enumerate() {
                if (pfd.revents & (sys::POLLERR | sys::POLLHUP | sys::POLLNVAL)) != 0 {
                    to_remove.push(idx);
                    continue;
                }
                if (pfd.revents & sys::POLLIN) == 0 {
                    continue;
                }
                let sess = &mut sessions[idx];
                loop {
                    match sess.file.read(&mut raw_buf) {
                        Ok(0) => {
                            to_remove.push(idx);
                            break;
                        }
                        Ok(n) => {
                            let count = n / ev_size;
                            for k in 0..count {
                                let ev = unsafe {
                                    std::ptr::read_unaligned(
                                        raw_buf.as_ptr().add(k * ev_size) as *const InputEvent,
                                    )
                                };
                                sess.handle(&ev);
                                if ev.ev_type == EV_SYN && ev.code == SYN_REPORT {
                                    let t_ms = (ev.tv_sec as f64) * 1000.0
                                        + (ev.tv_usec as f64) / 1000.0;
                                    sess.flush(t_ms, |fingers| {
                                        if dry_run {
                                            eprintln!(
                                                "touchpad-tap-ripple: tap classified: finger{} (dry-run)",
                                                fingers
                                            );
                                        } else if !dispatch_ripple(fingers) && verbose {
                                            eprintln!(
                                                "touchpad-tap-ripple: dispatch failed for finger{} tap",
                                                fingers
                                            );
                                        }
                                    });
                                }
                            }
                        }
                        Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => break,
                        Err(e) if e.kind() == std::io::ErrorKind::Interrupted => continue,
                        Err(_) => {
                            if verbose || dry_run {
                                eprintln!(
                                    "touchpad-tap-ripple: {} ({}) read failed; will rescan",
                                    sess.path, sess.name
                                );
                            }
                            to_remove.push(idx);
                            break;
                        }
                    }
                }
            }

            for idx in to_remove.into_iter().rev() {
                sessions.remove(idx);
            }
        }
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tap_tracker_classifies_3_to_5_fingers() {
        let mut tr = TapTracker::new(300.0, 72.0);
        // 3-finger quick tap
        assert_eq!(tr.feed(0, true, 100, 100, 0.0), None);
        assert_eq!(tr.feed(1, true, 200, 100, 10.0), None);
        assert_eq!(tr.feed(2, true, 300, 100, 15.0), None);
        assert_eq!(tr.feed(0, false, 105, 105, 80.0), None);
        assert_eq!(tr.feed(1, false, 202, 101, 85.0), None);
        assert_eq!(tr.feed(2, false, 303, 100, 90.0), Some(3));

        // 2-finger tap is ignored
        assert_eq!(tr.feed(0, true, 100, 100, 1000.0), None);
        assert_eq!(tr.feed(1, true, 200, 100, 1010.0), None);
        assert_eq!(tr.feed(0, false, 100, 100, 1050.0), None);
        assert_eq!(tr.feed(1, false, 200, 100, 1060.0), None);

        // 3-finger swipe (> 72 units) is ignored
        assert_eq!(tr.feed(0, true, 100, 100, 2000.0), None);
        assert_eq!(tr.feed(1, true, 200, 100, 2010.0), None);
        assert_eq!(tr.feed(2, true, 300, 100, 2015.0), None);
        assert_eq!(tr.feed(0, true, 200, 100, 2040.0), None);
        assert_eq!(tr.feed(0, false, 200, 100, 2080.0), None);
        assert_eq!(tr.feed(1, false, 200, 100, 2085.0), None);
        assert_eq!(tr.feed(2, false, 300, 100, 2090.0), None);

        // 3-finger slow hold (> 300ms) is ignored
        assert_eq!(tr.feed(0, true, 100, 100, 3000.0), None);
        assert_eq!(tr.feed(1, true, 200, 100, 3010.0), None);
        assert_eq!(tr.feed(2, true, 300, 100, 3015.0), None);
        assert_eq!(tr.feed(0, false, 100, 100, 3350.0), None);
        assert_eq!(tr.feed(1, false, 200, 100, 3355.0), None);
        assert_eq!(tr.feed(2, false, 300, 100, 3360.0), None);
    }
}
