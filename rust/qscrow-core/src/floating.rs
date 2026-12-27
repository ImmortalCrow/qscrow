use crate::json::Json;
use crate::sys;
use std::collections::BTreeMap;
use std::env;
use std::io::{self, Read, Write};
use std::os::unix::net::UnixStream;
use std::thread;
use std::time::Duration;

const INTERVAL: Duration = Duration::from_millis(4);

fn socket_path() -> Option<String> {
    let runtime = env::var("XDG_RUNTIME_DIR").ok()?;
    let sig = env::var("HYPRLAND_INSTANCE_SIGNATURE").ok()?;
    if runtime.is_empty() || sig.is_empty() {
        return None;
    }
    Some(format!("{}/hypr/{}/.socket.sock", runtime, sig))
}

fn query_active_window(path: &str, buf: &mut Vec<u8>) -> Option<(String, i64, i64)> {
    let mut stream = UnixStream::connect(path).ok()?;
    let _ = stream.set_read_timeout(Some(Duration::from_millis(250)));
    let _ = stream.set_write_timeout(Some(Duration::from_millis(250)));
    stream.write_all(b"j/activewindow").ok()?;
    buf.clear();
    stream.read_to_end(buf).ok()?;
    let text = std::str::from_utf8(buf).ok()?;
    let parsed = crate::json::parse(text).ok()?;
    let title = parsed.get("title")?.as_str()?;
    if title.is_empty() {
        return None;
    }
    let at = parsed.get("at")?.as_array()?;
    if at.len() < 2 {
        return None;
    }
    let x = at[0].as_i64()?;
    let y = at[1].as_i64()?;
    Some((title.to_string(), x, y))
}

pub fn run() -> i32 {
    sys::set_pdeathsig(sys::SIGKILL);
    sys::install_stop_handlers();

    let Some(path) = socket_path() else {
        return 1;
    };

    let mut stdout = io::stdout();
    let mut buf = Vec::with_capacity(4096);
    let mut last: Option<(String, i64, i64)> = None;

    while !sys::stop_requested() {
        if let Some(cur) = query_active_window(&path, &mut buf) {
            if last.as_ref() != Some(&cur) {
                let mut obj = BTreeMap::new();
                obj.insert("title".to_string(), Json::Str(cur.0.clone()));
                obj.insert(
                    "at".to_string(),
                    Json::Array(vec![Json::Int(cur.1), Json::Int(cur.2)]),
                );
                let line = format!("{}\n", Json::Object(obj).to_string_compact());
                if stdout.write_all(line.as_bytes()).is_err() || stdout.flush().is_err() {
                    break;
                }
                last = Some(cur);
            }
        }
        thread::sleep(INTERVAL);
    }
    0
}
