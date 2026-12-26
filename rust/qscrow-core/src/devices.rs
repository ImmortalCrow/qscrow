use crate::json::Json;
use crate::sys::{self, PollFd, POLLERR, POLLHUP, POLLIN};
use std::collections::{BTreeMap, HashSet};
use std::fs;
use std::io::Read;
use std::os::unix::io::AsRawFd;
use std::process::{Child, ChildStdout};
use std::thread;
use std::time::{Duration, Instant};

const CMD_TIMEOUT: Duration = Duration::from_secs(3);

#[derive(Clone, Debug)]
struct Device {
    name: String,
    dev_type: String,
    connected: bool,
    battery: Option<i64>,
    charging: bool,
    connection: &'static str,
}

impl Device {
    fn to_json(&self) -> Json {
        let mut map = BTreeMap::new();
        map.insert("name".to_string(), Json::Str(self.name.clone()));
        map.insert("type".to_string(), Json::Str(self.dev_type.clone()));
        map.insert("connected".to_string(), Json::Bool(self.connected));
        map.insert(
            "battery".to_string(),
            match self.battery {
                Some(b) => Json::Int(b),
                None => Json::Null,
            },
        );
        map.insert("charging".to_string(), Json::Bool(self.charging));
        map.insert(
            "connection".to_string(),
            Json::Str(self.connection.to_string()),
        );
        Json::Object(map)
    }
}

fn field_after<'a>(text: &'a str, key: &str) -> Option<&'a str> {
    for line in text.lines() {
        if let Some(idx) = line.find(key) {
            return Some(line[idx + key.len()..].trim());
        }
    }
    None
}

fn parse_first_int(s: &str) -> Option<i64> {
    let start = s.find(|c: char| c.is_ascii_digit())?;
    let rest = &s[start..];
    let end = rest
        .find(|c: char| !c.is_ascii_digit())
        .unwrap_or(rest.len());
    rest[..end].parse::<i64>().ok()
}

fn get_upower_devices() -> Vec<Device> {
    let mut devices = Vec::new();
    let Some(out) = sys::run_cmd_timeout("upower", &["-e"], CMD_TIMEOUT) else {
        return devices;
    };
    for raw_line in out.lines() {
        let line = raw_line.trim();
        if line.is_empty()
            || line.contains("battery_BAT")
            || line.contains("line_power_ACAD")
            || line.contains("DisplayDevice")
        {
            continue;
        }
        let Some(info) = sys::run_cmd_timeout("upower", &["-i", line], CMD_TIMEOUT) else {
            continue;
        };
        let Some(model) = field_after(&info, "model:").filter(|s| !s.is_empty()) else {
            continue;
        };
        let dev_type = field_after(&info, "device-type:")
            .filter(|s| !s.is_empty())
            .unwrap_or("unknown")
            .to_string();
        let battery = field_after(&info, "percentage:").and_then(parse_first_int);
        let mut connected = field_after(&info, "present:")
            .map(|v| v == "yes")
            .unwrap_or(false);
        let mut charging = false;
        if let Some(state_str) = field_after(&info, "state:") {
            charging = state_str == "charging";
            if !connected {
                connected = state_str != "unknown" && state_str != "empty";
            }
        }
        devices.push(Device {
            name: model.to_string(),
            dev_type,
            connected,
            battery,
            charging,
            connection: "wireless/USB",
        });
    }
    devices
}

fn parse_bt_battery(info: &str) -> Option<i64> {
    let val = field_after(info, "Battery Percentage:")?;
    if let Some(open) = val.find('(') {
        if let Some(close) = val[open + 1..].find(')') {
            if let Ok(n) = val[open + 1..open + 1 + close].trim().parse::<i64>() {
                return Some(n);
            }
        }
    }
    parse_first_int(val)
}

fn get_bluetooth_devices() -> Vec<Device> {
    let mut devices = Vec::new();
    let Some(out) = sys::run_cmd_timeout("bluetoothctl", &["devices"], CMD_TIMEOUT) else {
        return devices;
    };
    for line in out.lines() {
        let Some(rest) = line.trim().strip_prefix("Device ") else {
            continue;
        };
        let mut parts = rest.splitn(2, ' ');
        let Some(mac) = parts.next() else { continue };
        let Some(name) = parts.next() else { continue };
        if !mac.contains(':') {
            continue;
        }
        let Some(info) = sys::run_cmd_timeout("bluetoothctl", &["info", mac], CMD_TIMEOUT) else {
            continue;
        };
        let connected = info.contains("Connected: yes");
        let battery = parse_bt_battery(&info);
        let lower = name.to_lowercase();
        let dev_type = if info.contains("Icon: audio-headset")
            || lower.contains("audio")
            || lower.contains("buds")
            || lower.contains("head")
        {
            "headphone"
        } else if info.contains("Icon: input-mouse") || lower.contains("mouse") {
            "mouse"
        } else if info.contains("Icon: input-keyboard") || lower.contains("keyboard") {
            "keyboard"
        } else {
            "unknown"
        };

        devices.push(Device {
            name: name.to_string(),
            dev_type: dev_type.to_string(),
            connected,
            battery,
            charging: false,
            connection: "bluetooth",
        });
    }
    devices
}

fn get_usb_devices() -> Vec<Device> {
    let mut devices = Vec::new();
    let Ok(entries) = fs::read_dir("/sys/bus/usb/devices") else {
        return devices;
    };
    for entry in entries.flatten() {
        let product_path = entry.path().join("product");
        let Ok(raw) = fs::read_to_string(&product_path) else {
            continue;
        };
        let name = raw.trim();
        if name.is_empty()
            || matches!(
                name,
                "xHCI Host Controller" | "Bluetooth Radio" | "Integrated Camera" | "Root Hub"
            )
        {
            continue;
        }
        let lower = name.to_lowercase();
        if lower.contains("ite device") || lower.contains("ite tech") {
            continue;
        }
        let dev_type = if lower.contains("mouse") {
            "mouse"
        } else if lower.contains("keyboard") {
            "keyboard"
        } else if lower.contains("headset") || lower.contains("headphone") || lower.contains("audio")
        {
            "headphone"
        } else {
            "unknown"
        };
        devices.push(Device {
            name: name.to_string(),
            dev_type: dev_type.to_string(),
            connected: true,
            battery: None,
            charging: false,
            connection: "wired",
        });
    }
    devices
}

fn get_kdeconnect_devices() -> Vec<Device> {
    let mut devices = Vec::new();
    let qdbus = sys::which("qdbus6")
        .or_else(|| sys::which("qdbus"))
        .map(|p| p.to_string_lossy().into_owned());
    let Some(out) = sys::run_cmd_timeout("kdeconnect-cli", &["-l", "--id-name-only"], CMD_TIMEOUT)
    else {
        return devices;
    };
    for raw_line in out.lines() {
        let line = raw_line.trim();
        if line.is_empty() {
            continue;
        }
        let mut parts = line.splitn(2, ' ');
        let Some(dev_id) = parts.next() else { continue };
        let Some(dev_name) = parts.next() else {
            continue;
        };
        let mut connected = false;
        let mut battery = None;
        let mut charging = false;
        let mut raw_type = "phone".to_string();

        if let Some(ref bin) = qdbus {
            let dev_path = format!("/modules/kdeconnect/devices/{}", dev_id);
            if let Some(reach) = sys::run_cmd_timeout(
                bin,
                &[
                    "org.kde.kdeconnect",
                    &dev_path,
                    "org.kde.kdeconnect.device.isReachable",
                ],
                CMD_TIMEOUT,
            ) {
                connected = reach.trim() == "true";
            }
            if connected {
                let bat_path = format!("/modules/kdeconnect/devices/{}/battery", dev_id);
                if let Some(charge_out) = sys::run_cmd_timeout(
                    bin,
                    &[
                        "org.kde.kdeconnect",
                        &bat_path,
                        "org.kde.kdeconnect.device.battery.charge",
                    ],
                    CMD_TIMEOUT,
                ) {
                    battery = charge_out.trim().parse::<i64>().ok();
                }
                if let Some(state_out) = sys::run_cmd_timeout(
                    bin,
                    &[
                        "org.kde.kdeconnect",
                        &bat_path,
                        "org.kde.kdeconnect.device.battery.isCharging",
                    ],
                    CMD_TIMEOUT,
                ) {
                    charging = state_out.trim() == "true";
                }
                if let Some(type_out) = sys::run_cmd_timeout(
                    bin,
                    &[
                        "org.kde.kdeconnect",
                        &dev_path,
                        "org.kde.kdeconnect.device.type",
                    ],
                    CMD_TIMEOUT,
                ) {
                    let t = type_out.trim();
                    if !t.is_empty() {
                        raw_type = t.to_string();
                    }
                }
            }
        }

        let mapped_type = match raw_type.as_str() {
            "phone" => "phone",
            "tablet" => "tablet",
            "laptop" | "pc" | "desktop" => "laptop",
            _ => "phone",
        };
        devices.push(Device {
            name: dev_name.to_string(),
            dev_type: mapped_type.to_string(),
            connected,
            battery,
            charging,
            connection: "kdeconnect",
        });
    }
    devices
}

pub fn run_list() -> i32 {
    // Query all 4 backends concurrently so total latency is max(backends) instead of sum.
    let t_upower = thread::spawn(get_upower_devices);
    let t_bt = thread::spawn(get_bluetooth_devices);
    let t_usb = thread::spawn(get_usb_devices);
    let t_kde = thread::spawn(get_kdeconnect_devices);

    let kde_devs = t_kde.join().unwrap_or_default();
    let bt_devs = t_bt.join().unwrap_or_default();
    let upower_devs = t_upower.join().unwrap_or_default();
    let usb_devs = t_usb.join().unwrap_or_default();

    let mut all_devices: Vec<Device> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();

    for d in kde_devs {
        seen.insert(d.name.to_lowercase());
        all_devices.push(d);
    }
    for d in bt_devs {
        let key = d.name.to_lowercase();
        if seen.insert(key) {
            all_devices.push(d);
        }
    }
    for d in upower_devs {
        let key = d.name.to_lowercase();
        if seen.insert(key) {
            all_devices.push(d);
        }
    }
    for d in usb_devs {
        let key = d.name.to_lowercase();
        if key.contains("hub") || key.contains("controller") {
            continue;
        }
        if seen.insert(key) {
            all_devices.push(d);
        }
    }

    all_devices.sort_by_key(|d| !d.connected);
    let json = Json::Array(all_devices.iter().map(Device::to_json).collect());
    println!("{}", json.to_string_compact());
    0
}

fn cleanup_children(children: &mut [Child]) {
    for child in children.iter_mut() {
        if let Ok(None) = child.try_wait() {
            sys::send_signal(child.id(), sys::SIGTERM);
        }
    }
    let deadline = Instant::now() + Duration::from_millis(400);
    for child in children.iter_mut() {
        loop {
            match child.try_wait() {
                Ok(Some(_)) | Err(_) => break,
                Ok(None) => {
                    if Instant::now() >= deadline {
                        let _ = child.kill();
                        let _ = child.wait();
                        break;
                    }
                    thread::sleep(Duration::from_millis(15));
                }
            }
        }
    }
}

struct StreamSlot {
    stdout: ChildStdout,
    buf: Vec<u8>,
    alive: bool,
}

fn is_trigger_line(line: &str) -> bool {
    let trimmed = line.trim();
    let is_udev = trimmed.starts_with("KERNEL[") || trimmed.starts_with("UDEV[");
    let is_dbus = trimmed.contains("sender=")
        && !trimmed.contains("org.freedesktop.DBus")
        && !trimmed.contains("NameAcquired")
        && !trimmed.contains("NameLost");
    is_udev || is_dbus
}

pub fn run_monitor() -> i32 {
    sys::set_pdeathsig(sys::SIGTERM);
    sys::install_stop_handlers();

    let specs: &[(&str, &[&str])] = &[
        (
            "stdbuf",
            &[
                "-oL",
                "dbus-monitor",
                "--system",
                "type='signal',sender='org.bluez'",
            ],
        ),
        (
            "stdbuf",
            &[
                "-oL",
                "dbus-monitor",
                "--system",
                "type='signal',sender='org.freedesktop.UPower'",
            ],
        ),
        (
            "stdbuf",
            &[
                "-oL",
                "dbus-monitor",
                "--session",
                "type='signal',sender='org.kde.kdeconnect'",
            ],
        ),
        (
            "stdbuf",
            &["-oL", "udevadm", "monitor", "--subsystem-match=usb"],
        ),
    ];

    let mut children: Vec<Child> = Vec::new();
    let mut slots: Vec<StreamSlot> = Vec::new();

    for (prog, args) in specs {
        if let Ok(mut child) = sys::spawn_with_pdeathsig(prog, args) {
            if let Some(stdout) = child.stdout.take() {
                slots.push(StreamSlot {
                    stdout,
                    buf: Vec::new(),
                    alive: true,
                });
            }
            children.push(child);
        }
    }

    if slots.is_empty() {
        cleanup_children(&mut children);
        return 0;
    }

    let mut chunk = [0u8; 4096];
    let mut triggered = false;

    while !sys::stop_requested() && !triggered {
        let mut active_indices: Vec<usize> = Vec::new();
        let mut pollfds: Vec<PollFd> = Vec::new();
        for (idx, slot) in slots.iter().enumerate() {
            if slot.alive {
                active_indices.push(idx);
                pollfds.push(PollFd {
                    fd: slot.stdout.as_raw_fd(),
                    events: POLLIN,
                    revents: 0,
                });
            }
        }
        if pollfds.is_empty() {
            break;
        }

        let ready = sys::poll_fds(&mut pollfds, 1000);
        if ready <= 0 {
            continue;
        }

        for (pidx, pfd) in pollfds.iter().enumerate() {
            if pfd.revents == 0 {
                continue;
            }
            let slot = &mut slots[active_indices[pidx]];
            if (pfd.revents & POLLIN) != 0 {
                match slot.stdout.read(&mut chunk) {
                    Ok(0) | Err(_) => {
                        slot.alive = false;
                    }
                    Ok(n) => {
                        slot.buf.extend_from_slice(&chunk[..n]);
                        while let Some(pos) = slot.buf.iter().position(|&b| b == b'\n') {
                            let line_bytes: Vec<u8> = slot.buf.drain(..=pos).collect();
                            let line = String::from_utf8_lossy(&line_bytes);
                            if is_trigger_line(&line) {
                                triggered = true;
                                break;
                            }
                        }
                    }
                }
            } else if (pfd.revents & (POLLHUP | POLLERR)) != 0 {
                slot.alive = false;
            }
            if triggered {
                break;
            }
        }
    }

    drop(slots);
    cleanup_children(&mut children);
    0
}
