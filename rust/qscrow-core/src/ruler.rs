use crate::json::Json;
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, BufRead, Write};
use std::process::{Command, Stdio};

const MAX_SCAN: usize = 640;
const DEFAULT_TOLERANCE: i32 = 30;

struct RgbImage {
    width: usize,
    height: usize,
    data: Vec<u8>, // RGB, 3 bytes per pixel
}

impl RgbImage {
    #[inline]
    fn pixel(&self, x: usize, y: usize) -> [u8; 3] {
        let i = (y * self.width + x) * 3;
        [self.data[i], self.data[i + 1], self.data[i + 2]]
    }
}

fn next_ppm_token(bytes: &[u8], pos: &mut usize) -> Option<String> {
    while *pos < bytes.len() {
        let b = bytes[*pos];
        if b == b'#' {
            while *pos < bytes.len() && bytes[*pos] != b'\n' {
                *pos += 1;
            }
        } else if b.is_ascii_whitespace() {
            *pos += 1;
        } else {
            break;
        }
    }
    let start = *pos;
    while *pos < bytes.len() && !bytes[*pos].is_ascii_whitespace() && bytes[*pos] != b'#' {
        *pos += 1;
    }
    if *pos == start {
        return None;
    }
    std::str::from_utf8(&bytes[start..*pos])
        .ok()
        .map(|s| s.to_string())
}

fn parse_p6_ppm(bytes: &[u8]) -> Result<RgbImage, String> {
    let mut pos = 0usize;
    let magic = next_ppm_token(bytes, &mut pos).ok_or("empty PPM stream")?;
    if magic != "P6" {
        return Err(format!("expected P6 PPM, got '{}'", magic));
    }
    let width: usize = next_ppm_token(bytes, &mut pos)
        .ok_or("missing PPM width")?
        .parse()
        .map_err(|_| "invalid PPM width")?;
    let height: usize = next_ppm_token(bytes, &mut pos)
        .ok_or("missing PPM height")?
        .parse()
        .map_err(|_| "invalid PPM height")?;
    let maxval: u32 = next_ppm_token(bytes, &mut pos)
        .ok_or("missing PPM maxval")?
        .parse()
        .map_err(|_| "invalid PPM maxval")?;
    if maxval != 255 {
        return Err(format!("unsupported PPM maxval {}", maxval));
    }
    // Exactly one single whitespace byte separates maxval from raw pixel data.
    if pos >= bytes.len() {
        return Err("truncated PPM header".into());
    }
    pos += 1;
    let expected = width
        .checked_mul(height)
        .and_then(|px| px.checked_mul(3))
        .ok_or("PPM dimensions overflow")?;
    if bytes.len() < pos + expected {
        return Err(format!(
            "truncated PPM payload: got {}, expected {}",
            bytes.len() - pos,
            expected
        ));
    }
    Ok(RgbImage {
        width,
        height,
        data: bytes[pos..pos + expected].to_vec(),
    })
}

fn load_image(output: Option<&str>, file: Option<&str>) -> Result<RgbImage, String> {
    if let Some(path) = file {
        let raw = fs::read(path).map_err(|e| format!("failed to read {}: {}", path, e))?;
        if raw.starts_with(b"P6") {
            return parse_p6_ppm(&raw);
        }
        // Convert PNG/other image formats to raw P6 PPM via ImageMagick if available.
        let out = Command::new("magick")
            .args([path, "ppm:-"])
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .map_err(|e| format!("failed to decode {} via magick: {}", path, e))?;
        if !out.status.success() {
            return Err(format!("magick failed decoding {}", path));
        }
        return parse_p6_ppm(&out.stdout);
    }

    let mut cmd = Command::new("grim");
    cmd.args(["-t", "ppm"]);
    if let Some(out_name) = output {
        cmd.args(["-o", out_name]);
    }
    cmd.arg("-").stdin(Stdio::null()).stderr(Stdio::piped());
    let out = cmd
        .output()
        .map_err(|e| format!("failed to run grim: {}", e))?;
    if !out.status.success() {
        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
        return Err(if err.is_empty() {
            "grim capture failed".to_string()
        } else {
            err
        });
    }
    parse_p6_ppm(&out.stdout)
}

#[inline]
fn color_diff(a: [u8; 3], b: [u8; 3], per_channel: bool) -> i32 {
    let dr = (a[0] as i32 - b[0] as i32).abs();
    let dg = (a[1] as i32 - b[1] as i32).abs();
    let db = (a[2] as i32 - b[2] as i32).abs();
    if per_channel {
        dr.max(dg).max(db)
    } else {
        dr + dg + db
    }
}

fn scan_horizontal(
    img: &RgbImage,
    row: usize,
    start: isize,
    step: isize,
    tolerance: i32,
    per_channel: bool,
) -> Option<usize> {
    let w = img.width as isize;
    for dist in 1..=(MAX_SCAN as isize) {
        let prev = start + step * (dist - 1);
        let curr = start + step * dist;
        if curr < 0 || curr >= w {
            return None;
        }
        if color_diff(
            img.pixel(prev as usize, row),
            img.pixel(curr as usize, row),
            per_channel,
        ) > tolerance
        {
            return Some(curr as usize);
        }
    }
    None
}

fn scan_vertical(
    img: &RgbImage,
    col: usize,
    start: isize,
    step: isize,
    tolerance: i32,
    per_channel: bool,
) -> Option<usize> {
    let h = img.height as isize;
    for dist in 1..=(MAX_SCAN as isize) {
        let prev = start + step * (dist - 1);
        let curr = start + step * dist;
        if curr < 0 || curr >= h {
            return None;
        }
        if color_diff(
            img.pixel(col, prev as usize),
            img.pixel(col, curr as usize),
            per_channel,
        ) > tolerance
        {
            return Some(curr as usize);
        }
    }
    None
}

fn measure(
    img: &RgbImage,
    mode: &str,
    x: f64,
    y: f64,
    ratio: f64,
    tolerance: i32,
    per_channel: bool,
) -> Json {
    let px = ((x * ratio).round() as isize).clamp(0, (img.width.saturating_sub(1)) as isize);
    let py = ((y * ratio).round() as isize).clamp(0, (img.height.saturating_sub(1)) as isize);

    let mut obj = BTreeMap::new();
    obj.insert("mode".into(), Json::Str(mode.to_string()));
    obj.insert("x".into(), Json::Float(x));
    obj.insert("y".into(), Json::Float(y));

    if mode == "h" || mode == "both" {
        let left = scan_horizontal(img, py as usize, px, -1, tolerance, per_channel).unwrap_or(0);
        let right = scan_horizontal(img, py as usize, px, 1, tolerance, per_channel)
            .unwrap_or(img.width.saturating_sub(1));
        obj.insert("left".into(), Json::Float(left as f64 / ratio));
        obj.insert("right".into(), Json::Float(right as f64 / ratio));
        let width = if right >= left {
            (right - left) as f64 / ratio
        } else {
            0.0
        };
        obj.insert("width".into(), Json::Float(width));
    }

    if mode == "v" || mode == "both" {
        let top = scan_vertical(img, px as usize, py, -1, tolerance, per_channel).unwrap_or(0);
        let bottom = scan_vertical(img, px as usize, py, 1, tolerance, per_channel)
            .unwrap_or(img.height.saturating_sub(1));
        obj.insert("top".into(), Json::Float(top as f64 / ratio));
        obj.insert("bottom".into(), Json::Float(bottom as f64 / ratio));
        let height = if bottom >= top {
            (bottom - top) as f64 / ratio
        } else {
            0.0
        };
        obj.insert("height".into(), Json::Float(height));
    }

    Json::Object(obj)
}

pub fn run(args: &[String]) -> i32 {
    let mut output: Option<String> = None;
    let mut file: Option<String> = None;
    let mut ratio: f64 = 1.0;
    let mut tolerance: i32 = DEFAULT_TOLERANCE;
    let mut per_channel = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--output" => {
                if let Some(v) = args.get(i + 1) {
                    output = Some(v.clone());
                    i += 2;
                    continue;
                }
            }
            "--file" => {
                if let Some(v) = args.get(i + 1) {
                    file = Some(v.clone());
                    i += 2;
                    continue;
                }
            }
            "--ratio" => {
                if let Some(v) = args.get(i + 1) {
                    if let Ok(r) = v.parse::<f64>() {
                        if r > 0.0 && r.is_finite() {
                            ratio = r;
                        }
                    }
                    i += 2;
                    continue;
                }
            }
            "--tolerance" => {
                if let Some(v) = args.get(i + 1) {
                    if let Ok(t) = v.parse::<i32>() {
                        tolerance = t;
                    }
                    i += 2;
                    continue;
                }
            }
            "--per-channel" => {
                per_channel = true;
            }
            _ => {}
        }
        i += 1;
    }

    let img = match load_image(output.as_deref(), file.as_deref()) {
        Ok(im) if im.width > 0 && im.height > 0 => im,
        Ok(_) => {
            let mut err = BTreeMap::new();
            err.insert("error".into(), Json::Str("captured image is empty".into()));
            println!("{}", Json::Object(err).to_string_compact());
            return 1;
        }
        Err(msg) => {
            let mut err = BTreeMap::new();
            err.insert("error".into(), Json::Str(msg));
            println!("{}", Json::Object(err).to_string_compact());
            return 1;
        }
    };

    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out_lock = stdout.lock();

    for line in stdin.lock().lines().map_while(Result::ok) {
        let parts: Vec<&str> = line.split_whitespace().collect();
        if parts.len() < 3 {
            continue;
        }
        let first_char = parts[0].chars().next().unwrap_or('\0');
        let mode = match first_char {
            'h' => "h",
            'v' => "v",
            'b' => "both",
            _ => continue,
        };
        let answer = match (parts[1].parse::<f64>(), parts[2].parse::<f64>()) {
            (Ok(x), Ok(y)) => measure(&img, mode, x, y, ratio, tolerance, per_channel),
            _ => {
                let mut err = BTreeMap::new();
                err.insert("error".into(), Json::Str("invalid coordinates".into()));
                Json::Object(err)
            }
        };
        let _ = writeln!(out_lock, "{}", answer.to_string_compact());
        let _ = out_lock.flush();
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ppm_parse_and_measure_box() {
        // 10x10 black image with a white vertical stripe at x=2..7, y=3..6
        let mut data = vec![0u8; 10 * 10 * 3];
        for y in 3..=6 {
            for x in 2..=7 {
                let idx = (y * 10 + x) * 3;
                data[idx] = 255;
                data[idx + 1] = 255;
                data[idx + 2] = 255;
            }
        }
        let mut ppm = b"P6\n10 10\n255\n".to_vec();
        ppm.extend_from_slice(&data);
        let img = parse_p6_ppm(&ppm).expect("ppm ok");
        let m = measure(&img, "both", 5.0, 5.0, 1.0, 30, false);
        assert_eq!(m.get("left"), Some(&Json::Float(1.0)));
        assert_eq!(m.get("right"), Some(&Json::Float(8.0)));
        assert_eq!(m.get("top"), Some(&Json::Float(2.0)));
        assert_eq!(m.get("bottom"), Some(&Json::Float(7.0)));
    }
}
