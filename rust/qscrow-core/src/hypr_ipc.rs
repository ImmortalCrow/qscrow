use std::env;
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::thread;
use std::time::{Duration, Instant};

use crate::sys;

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
    Some(primary)
}

fn hypr_request(sock_path: &PathBuf, cmd: &str) -> Option<String> {
    let mut stream = UnixStream::connect(sock_path).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(250)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(250)));
    stream.write_all(cmd.as_bytes()).ok()?;
    let mut buf = Vec::with_capacity(256);
    let _ = stream.read_to_end(&mut buf);
    String::from_utf8(buf).ok()
}

pub fn hsv_to_rgba_hex(h_deg: f64, s: f64, v: f64, alpha_hex: &str) -> String {
    let h = ((h_deg % 360.0) + 360.0) % 360.0;
    let c = v * s;
    let x = c * (1.0 - (((h / 60.0) % 2.0) - 1.0).abs());
    let m = v - c;
    let (r, g, b) = if h < 60.0 {
        (c, x, 0.0)
    } else if h < 120.0 {
        (x, c, 0.0)
    } else if h < 180.0 {
        (0.0, c, x)
    } else if h < 240.0 {
        (0.0, x, c)
    } else if h < 300.0 {
        (x, 0.0, c)
    } else {
        (c, 0.0, x)
    };
    let to_u8 = |val: f64| -> u8 { ((val + m).clamp(0.0, 1.0) * 255.0).round() as u8 };
    format!(
        "rgba({:02x}{:02x}{:02x}{})",
        to_u8(r),
        to_u8(g),
        to_u8(b),
        alpha_hex
    )
}

/// Continuously animates Hyprland active_border directly over the UNIX socket
/// (zero `hyprctl` process forks per frame).
pub fn run_rainbow_borders(args: &[String]) -> i32 {
    sys::set_pdeathsig(sys::SIGKILL);
    sys::install_stop_handlers();

    let speed_ms: u64 = args
        .first()
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(120)
        .clamp(50, 500);
    let Some(sock) = hypr_socket_path() else {
        eprintln!("rainbow-borders: HYPRLAND_INSTANCE_SIGNATURE not set");
        return 1;
    };

    let interval = Duration::from_millis(speed_ms);
    let mut hue: f64 = 0.0;
    while !sys::stop_requested() {
        let tick_start = Instant::now();
        hue = (hue + 9.0) % 360.0;
        let c1 = hsv_to_rgba_hex(hue, 0.92, 1.0, "ff");
        let c2 = hsv_to_rgba_hex(hue + 110.0, 0.92, 1.0, "ff");
        let angle = (hue.round() as i32).rem_euclid(360);
        let cmd = format!(
            "eval hl.config({{ general = {{ col = {{ active_border = {{ colors = {{ \"{}\", \"{}\" }}, angle = {} }} }} }} }})",
            c1, c2, angle
        );
        if hypr_request(&sock, &cmd).is_none() {
            // Brief backoff if Hyprland is mid-reload
            thread::sleep(Duration::from_millis(150));
            continue;
        }
        let elapsed = tick_start.elapsed();
        if elapsed < interval {
            let mut rem = interval - elapsed;
            while rem > Duration::ZERO && !sys::stop_requested() {
                let step = rem.min(Duration::from_millis(40));
                thread::sleep(step);
                rem = rem.saturating_sub(step);
            }
        }
    }
    0
}

/// Streams `X, Y` cursor coordinates directly over Hyprland's UNIX socket
/// (zero `bash`/`hyprctl`/`sleep` forks for Find My Mouse).
pub fn run_cursor_stream(args: &[String]) -> i32 {
    sys::set_pdeathsig(sys::SIGKILL);
    sys::install_stop_handlers();

    let count: u32 = args
        .first()
        .and_then(|s| s.parse::<u32>().ok())
        .unwrap_or(60)
        .clamp(1, 300);
    let interval_ms: u64 = args
        .get(1)
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(40)
        .clamp(16, 250);

    let Some(sock) = hypr_socket_path() else {
        return 1;
    };

    let stdout = std::io::stdout();
    let mut out = stdout.lock();
    let interval = Duration::from_millis(interval_ms);
    for i in 0..count {
        if sys::stop_requested() {
            break;
        }
        let start = Instant::now();
        if let Some(resp) = hypr_request(&sock, "cursorpos") {
            let line = resp.trim();
            if !line.is_empty() {
                if writeln!(out, "{}", line).is_err() || out.flush().is_err() {
                    break;
                }
            }
        }
        if i + 1 < count {
            let elapsed = start.elapsed();
            if elapsed < interval {
                thread::sleep(interval - elapsed);
            }
        }
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hsv_primary_colors() {
        assert_eq!(hsv_to_rgba_hex(0.0, 1.0, 1.0, "ff"), "rgba(ff0000ff)");
        assert_eq!(hsv_to_rgba_hex(120.0, 1.0, 1.0, "ff"), "rgba(00ff00ff)");
        assert_eq!(hsv_to_rgba_hex(240.0, 1.0, 1.0, "ff"), "rgba(0000ffff)");
        assert_eq!(hsv_to_rgba_hex(360.0, 1.0, 1.0, "ee"), "rgba(ff0000ee)");
    }
}
