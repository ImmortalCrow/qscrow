use crate::json::Json;
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Read, Write};
use std::path::Path;
use std::process::{Command, Stdio};

struct RgbImage {
    width: usize,
    height: usize,
    data: Vec<u8>,
}

fn parse_ppm_p6(bytes: &[u8]) -> Option<RgbImage> {
    if bytes.len() < 2 || &bytes[0..2] != b"P6" {
        return None;
    }
    let mut i = 2usize;
    let mut tokens: Vec<usize> = Vec::with_capacity(3);
    while tokens.len() < 3 {
        while i < bytes.len() {
            let b = bytes[i];
            if b == b'#' {
                while i < bytes.len() && bytes[i] != b'\n' {
                    i += 1;
                }
            } else if b.is_ascii_whitespace() {
                i += 1;
            } else {
                break;
            }
        }
        let start = i;
        while i < bytes.len() && !bytes[i].is_ascii_whitespace() && bytes[i] != b'#' {
            i += 1;
        }
        if start == i {
            return None;
        }
        let s = std::str::from_utf8(&bytes[start..i]).ok()?;
        tokens.push(s.parse::<usize>().ok()?);
    }
    if i >= bytes.len() || !bytes[i].is_ascii_whitespace() {
        return None;
    }
    i += 1;
    let (width, height, maxval) = (tokens[0], tokens[1], tokens[2]);
    if width == 0 || height == 0 || maxval == 0 || maxval > 255 {
        return None;
    }
    let needed = width.checked_mul(height)?.checked_mul(3)?;
    if bytes.len() < i + needed {
        return None;
    }
    Some(RgbImage {
        width,
        height,
        data: bytes[i..i + needed].to_vec(),
    })
}

fn decode_bytes_via_magick(input: &[u8]) -> Option<RgbImage> {
    if let Some(img) = parse_ppm_p6(input) {
        return Some(img);
    }
    let mut child = Command::new("magick")
        .args(["-", "-alpha", "off", "-depth", "8", "ppm:-"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    if let Some(mut stdin) = child.stdin.take() {
        let _ = stdin.write_all(input);
    }
    let out = child.wait_with_output().ok()?;
    if !out.status.success() {
        return None;
    }
    parse_ppm_p6(&out.stdout)
}

fn load_image_scaled(
    path: &str,
    screen_w: Option<usize>,
    screen_h: Option<usize>,
    screen_mode: &str,
) -> Result<RgbImage, String> {
    if !Path::new(path).is_file() {
        return Err(format!("Image not found: {}", path));
    }
    if screen_w.is_none() || screen_h.is_none() {
        if let Ok(raw) = fs::read(path) {
            if let Some(img) = parse_ppm_p6(&raw) {
                return Ok(img);
            }
        }
    }
    let src = format!("{}[0]", path);
    let mut args: Vec<String> = vec![src, "-auto-orient".into(), "-alpha".into(), "off".into()];
    if let (Some(sw), Some(sh)) = (screen_w, screen_h) {
        if screen_mode == "fill" {
            args.push("-resize".into());
            args.push(format!("{}x{}^", sw, sh));
            args.push("-gravity".into());
            args.push("center".into());
            args.push("-crop".into());
            args.push(format!("{}x{}+0+0", sw, sh));
            args.push("+repage".into());
        } else {
            args.push("-resize".into());
            args.push(format!("{}x{}", sw, sh));
        }
    }
    args.push("-depth".into());
    args.push("8".into());
    args.push("ppm:-".into());

    let out = Command::new("magick")
        .args(&args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .map_err(|e| format!("Failed to run magick: {}", e))?;
    if !out.status.success() {
        return Err(format!("Could not decode image: {}", path));
    }
    parse_ppm_p6(&out.stdout).ok_or_else(|| format!("Invalid PPM output for: {}", path))
}

fn median_u8(vals: &mut [u8]) -> u8 {
    if vals.is_empty() {
        return 0;
    }
    vals.sort_unstable();
    let n = vals.len();
    if n % 2 == 1 {
        vals[n / 2]
    } else {
        ((vals[n / 2 - 1] as u16 + vals[n / 2] as u16) / 2) as u8
    }
}

fn percentile_f64(sorted: &[f64], pct: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let k = (sorted.len() - 1) as f64 * (pct / 100.0);
    let lo = k.floor() as usize;
    let hi = k.ceil() as usize;
    if lo == hi {
        sorted[lo]
    } else {
        sorted[lo] + (sorted[hi] - sorted[lo]) * (k - lo as f64)
    }
}

fn to_hex(rgb: [u8; 3]) -> String {
    format!("#{:02x}{:02x}{:02x}", rgb[0], rgb[1], rgb[2])
}

fn compute_text_color(img: &RgbImage) -> ([u8; 3], [u8; 3]) {
    let px = |x: usize, y: usize| -> [u8; 3] {
        let i = (y * img.width + x) * 3;
        [img.data[i], img.data[i + 1], img.data[i + 2]]
    };
    let c0 = px(0, 0);
    let c1 = px(img.width - 1, 0);
    let c2 = px(0, img.height - 1);
    let c3 = px(img.width - 1, img.height - 1);
    let mut rs = [c0[0], c1[0], c2[0], c3[0]];
    let mut gs = [c0[1], c1[1], c2[1], c3[1]];
    let mut bs = [c0[2], c1[2], c2[2], c3[2]];
    let bg = [median_u8(&mut rs), median_u8(&mut gs), median_u8(&mut bs)];

    let n = img.width * img.height;
    let mut distances = Vec::with_capacity(n);
    for chunk in img.data.chunks_exact(3) {
        let dr = chunk[0] as f64 - bg[0] as f64;
        let dg = chunk[1] as f64 - bg[1] as f64;
        let db = chunk[2] as f64 - bg[2] as f64;
        distances.push((dr * dr + dg * dg + db * db).sqrt());
    }
    let mut sorted = distances.clone();
    sorted.sort_by(|a, b| a.total_cmp(b));
    let threshold = percentile_f64(&sorted, 95.0);

    let mut tr = Vec::new();
    let mut tg = Vec::new();
    let mut tb = Vec::new();
    for (idx, &d) in distances.iter().enumerate() {
        if d >= threshold {
            let off = idx * 3;
            tr.push(img.data[off]);
            tg.push(img.data[off + 1]);
            tb.push(img.data[off + 2]);
        }
    }
    let fg = if tr.is_empty() {
        [255, 255, 255]
    } else {
        [median_u8(&mut tr), median_u8(&mut tg), median_u8(&mut tb)]
    };
    (bg, fg)
}

pub fn run_text_color() -> i32 {
    let mut input = Vec::new();
    if io::stdin().read_to_end(&mut input).is_err() || input.is_empty() {
        let mut obj = BTreeMap::new();
        obj.insert("error".into(), Json::Str("No data received via stdin".into()));
        println!("{}", Json::Object(obj).to_string_compact());
        return 0;
    }
    let Some(img) = decode_bytes_via_magick(&input) else {
        let mut obj = BTreeMap::new();
        obj.insert("error".into(), Json::Str("Could not decode image data".into()));
        println!("{}", Json::Object(obj).to_string_compact());
        return 0;
    };
    let (bg, fg) = compute_text_color(&img);
    let mut obj = BTreeMap::new();
    obj.insert("background".into(), Json::Str(to_hex(bg)));
    obj.insert("text".into(), Json::Str(to_hex(fg)));
    println!("{}", Json::Object(obj).to_string_compact());
    0
}

struct IntegralGray {
    w: usize,
    h: usize,
    ii: Vec<f64>,
    ii2: Vec<f64>,
}

impl IntegralGray {
    fn from_rgb(img: &RgbImage) -> Self {
        let w = img.width;
        let h = img.height;
        let stride = w + 1;
        let mut ii = vec![0.0f64; (h + 1) * stride];
        let mut ii2 = vec![0.0f64; (h + 1) * stride];
        for y in 0..h {
            let mut row_s = 0.0f64;
            let mut row_s2 = 0.0f64;
            let cur_row = (y + 1) * stride;
            let prev_row = y * stride;
            let img_row = y * w * 3;
            for x in 0..w {
                let off = img_row + x * 3;
                let g = (0.299 * img.data[off] as f64
                    + 0.587 * img.data[off + 1] as f64
                    + 0.114 * img.data[off + 2] as f64)
                    .round();
                row_s += g;
                row_s2 += g * g;
                ii[cur_row + x + 1] = ii[prev_row + x + 1] + row_s;
                ii2[cur_row + x + 1] = ii2[prev_row + x + 1] + row_s2;
            }
        }
        Self { w, h, ii, ii2 }
    }

    #[inline]
    fn variance(&self, x: usize, y: usize, rw: usize, rh: usize) -> f64 {
        let stride = self.w + 1;
        let x2 = x + rw;
        let y2 = y + rh;
        let a = y * stride + x;
        let b = y * stride + x2;
        let c = y2 * stride + x;
        let d = y2 * stride + x2;
        let area = (rw * rh) as f64;
        let s = self.ii[d] - self.ii[b] - self.ii[c] + self.ii[a];
        let s2 = self.ii2[d] - self.ii2[b] - self.ii2[c] + self.ii2[a];
        let mean = s / area;
        (s2 / area) - mean * mean
    }
}

fn dominant_color_rgb(img: &RgbImage, x: usize, y: usize, w: usize, h: usize) -> [u8; 3] {
    if img.width == 0 || img.height == 0 {
        return [0, 0, 0];
    }
    let x0 = x.min(img.width.saturating_sub(1));
    let y0 = y.min(img.height.saturating_sub(1));
    let rw = w.max(1).min(img.width - x0);
    let rh = h.max(1).min(img.height - y0);

    // Subsample if region has many pixels (keeps K-means sub-millisecond with identical palette)
    let total_px = rw * rh;
    let step = ((total_px as f64 / 4096.0).sqrt().ceil() as usize).max(1);
    let mut non_black: Vec<[f64; 3]> = Vec::new();
    let mut all_px: Vec<[f64; 3]> = Vec::new();
    let mut py = y0;
    while py < y0 + rh {
        let mut px = x0;
        while px < x0 + rw {
            let off = (py * img.width + px) * 3;
            let r = img.data[off];
            let g = img.data[off + 1];
            let b = img.data[off + 2];
            let p = [r as f64, g as f64, b as f64];
            all_px.push(p);
            if r > 10 || g > 10 || b > 10 {
                non_black.push(p);
            }
            px += step;
        }
        py += step;
    }

    let pts = if non_black.is_empty() {
        &all_px
    } else {
        &non_black
    };
    if pts.is_empty() {
        return [0, 0, 0];
    }
    if pts.len() < 3 {
        let n = pts.len() as f64;
        let mut sum = [0.0; 3];
        for p in pts {
            sum[0] += p[0];
            sum[1] += p[1];
            sum[2] += p[2];
        }
        return [
            (sum[0] / n) as u8,
            (sum[1] / n) as u8,
            (sum[2] / n) as u8,
        ];
    }

    let k = 3usize;
    let mut centers = [
        pts[0],
        pts[pts.len() / 2],
        pts[pts.len() - 1],
    ];
    let mut counts = [0usize; 3];

    for _ in 0..10 {
        let mut sums = [[0.0f64; 3]; 3];
        counts = [0usize; 3];
        for p in pts {
            let mut best_c = 0usize;
            let mut best_d = f64::INFINITY;
            for c in 0..k {
                let dr = p[0] - centers[c][0];
                let dg = p[1] - centers[c][1];
                let db = p[2] - centers[c][2];
                let d = dr * dr + dg * dg + db * db;
                if d < best_d {
                    best_d = d;
                    best_c = c;
                }
            }
            counts[best_c] += 1;
            sums[best_c][0] += p[0];
            sums[best_c][1] += p[1];
            sums[best_c][2] += p[2];
        }
        let mut max_shift = 0.0f64;
        for c in 0..k {
            if counts[c] > 0 {
                let nc = [
                    sums[c][0] / counts[c] as f64,
                    sums[c][1] / counts[c] as f64,
                    sums[c][2] / counts[c] as f64,
                ];
                let shift = ((nc[0] - centers[c][0]).powi(2)
                    + (nc[1] - centers[c][1]).powi(2)
                    + (nc[2] - centers[c][2]).powi(2))
                .sqrt();
                if shift > max_shift {
                    max_shift = shift;
                }
                centers[c] = nc;
            }
        }
        if max_shift < 1.0 {
            break;
        }
    }

    let best_cluster = (0..k).max_by_key(|&c| counts[c]).unwrap_or(0);
    [
        centers[best_cluster][0].clamp(0.0, 255.0) as u8,
        centers[best_cluster][1].clamp(0.0, 255.0) as u8,
        centers[best_cluster][2].clamp(0.0, 255.0) as u8,
    ]
}

fn find_least_or_busiest(
    ig: &IntegralGray,
    mut region_w: usize,
    mut region_h: usize,
    stride: usize,
    mut h_pad: usize,
    mut v_pad: usize,
    busiest: bool,
) -> Result<((usize, usize), f64), String> {
    let w = ig.w;
    let h = ig.h;
    let stride = stride.max(1);
    if h_pad * 2 >= w || v_pad * 2 >= h {
        h_pad = h_pad.min(w.saturating_sub(1) / 2);
        v_pad = v_pad.min(h.saturating_sub(1) / 2);
    }
    let max_rw = w.saturating_sub(2 * h_pad);
    let max_rh = h.saturating_sub(2 * v_pad);
    if max_rw == 0 || max_rh == 0 {
        return Err("Image too small for the specified padding.".into());
    }
    region_w = region_w.clamp(1, max_rw);
    region_h = region_h.clamp(1, max_rh);

    let x_start = h_pad;
    let y_start = v_pad;
    let x_end = (w - region_w - h_pad).max(x_start);
    let y_end = (h - region_h - v_pad).max(y_start);

    let mut min_var: Option<f64> = None;
    let mut max_var: Option<f64> = None;
    let mut min_coords = (h_pad, v_pad);
    let mut max_coords = (h_pad, v_pad);

    let mut y = y_start;
    while y <= y_end {
        let mut x = x_start;
        while x <= x_end {
            if x + region_w <= w && y + region_h <= h {
                let var = ig.variance(x, y, region_w, region_h);
                if min_var.map_or(true, |mv| var < mv) {
                    min_var = Some(var);
                    min_coords = (x, y);
                }
                if max_var.map_or(true, |mv| var > mv) {
                    max_var = Some(var);
                    max_coords = (x, y);
                }
            }
            x += stride;
        }
        y += stride;
    }
    if busiest {
        Ok((max_coords, max_var.unwrap_or(0.0)))
    } else {
        Ok((min_coords, min_var.unwrap_or(0.0)))
    }
}

fn find_largest_region(
    ig: &IntegralGray,
    stride: usize,
    threshold: f64,
    aspect_ratio: f64,
    mut h_pad: usize,
    mut v_pad: usize,
) -> Option<(usize, usize, usize, usize, f64)> {
    let w = ig.w;
    let h = ig.h;
    let stride = stride.max(1);
    let threshold = threshold.max(0.0);
    if h_pad * 2 >= w || v_pad * 2 >= h {
        h_pad = h_pad.min(w.saturating_sub(1) / 2);
        v_pad = v_pad.min(h.saturating_sub(1) / 2);
    }
    let eff_w = w.saturating_sub(2 * h_pad);
    let eff_h = h.saturating_sub(2 * v_pad);
    if eff_w == 0 || eff_h == 0 {
        return None;
    }

    let mut min_size = 10usize;
    let mut max_size = if aspect_ratio >= 1.0 {
        eff_h.min((eff_w as f64 / aspect_ratio) as usize)
    } else {
        ((eff_h as f64 * aspect_ratio) as usize).min(eff_w)
    };
    if max_size < min_size {
        min_size = 1;
        max_size = max_size.max(1);
    }

    let mut best: Option<(usize, usize, usize, usize, f64)> = None;
    while min_size <= max_size {
        let mid = (min_size + max_size) / 2;
        let (rw, rh) = if aspect_ratio >= 1.0 {
            ((mid as f64 * aspect_ratio).round() as usize, mid)
        } else {
            let rh = if aspect_ratio != 0.0 {
                (mid as f64 / aspect_ratio).round() as usize
            } else {
                mid
            };
            (mid, rh)
        };
        if rw == 0 || rh == 0 {
            break;
        }
        if rw > eff_w || rh > eff_h {
            if mid == 0 {
                break;
            }
            max_size = mid - 1;
            continue;
        }
        let mut found = false;
        let x_end = w - rw - h_pad;
        let y_end = h - rh - v_pad;
        let mut y = v_pad;
        'search: while y <= y_end {
            let mut x = h_pad;
            while x <= x_end {
                if x + rw <= w && y + rh <= h {
                    let var = ig.variance(x, y, rw, rh);
                    if var <= threshold {
                        found = true;
                        best = Some((x, y, rw, rh, var));
                        break 'search;
                    }
                }
                x += stride;
            }
            y += stride;
        }
        if found {
            min_size = mid + 1;
        } else if mid == 0 {
            break;
        } else {
            max_size = mid - 1;
        }
    }
    best
}

pub fn run_least_busy_region(args: &[String]) -> i32 {
    let mut image_path = String::new();
    let mut width: usize = 300;
    let mut height: usize = 200;
    let mut screen_width: Option<usize> = Some(1920);
    let mut screen_height: Option<usize> = Some(1080);
    let mut stride: usize = 10;
    let mut screen_mode = "fill".to_string();
    let mut largest_region = false;
    let mut variance_threshold: f64 = 1000.0;
    let mut aspect_ratio: f64 = 1.78;
    let mut h_pad: usize = 50;
    let mut v_pad: usize = 50;
    let mut busiest = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--width" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    width = v;
                }
                i += 2;
            }
            "--height" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    height = v;
                }
                i += 2;
            }
            "--screen-width" if i + 1 < args.len() => {
                screen_width = args[i + 1].parse().ok();
                i += 2;
            }
            "--screen-height" if i + 1 < args.len() => {
                screen_height = args[i + 1].parse().ok();
                i += 2;
            }
            "--stride" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    stride = v;
                }
                i += 2;
            }
            "--screen-mode" if i + 1 < args.len() => {
                screen_mode = args[i + 1].clone();
                i += 2;
            }
            "-l" | "--largest-region" => {
                largest_region = true;
                i += 1;
            }
            "-t" | "--variance-threshold" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    variance_threshold = v;
                }
                i += 2;
            }
            "--aspect-ratio" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    aspect_ratio = v;
                }
                i += 2;
            }
            "--horizontal-padding" | "-hp" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    h_pad = v;
                }
                i += 2;
            }
            "--vertical-padding" | "-vp" if i + 1 < args.len() => {
                if let Ok(v) = args[i + 1].parse() {
                    v_pad = v;
                }
                i += 2;
            }
            "--busiest" => {
                busiest = true;
                i += 1;
            }
            "-v" | "--visual-output" | "--verbose" => {
                i += 1;
            }
            other if !other.starts_with('-') && image_path.is_empty() => {
                image_path = other.to_string();
                i += 1;
            }
            _ => i += 1,
        }
    }

    if image_path.is_empty() {
        eprintln!("least-busy-region: missing image_path");
        return 2;
    }

    let img = match load_image_scaled(&image_path, screen_width, screen_height, &screen_mode) {
        Ok(img) => img,
        Err(e) => {
            eprintln!("{}", e);
            return 1;
        }
    };
    let ig = IntegralGray::from_rgb(&img);

    if largest_region {
        if let Some((x, y, rw, rh, var)) =
            find_largest_region(&ig, stride, variance_threshold, aspect_ratio, h_pad, v_pad)
        {
            let dom = dominant_color_rgb(&img, x, y, rw, rh);
            let mut obj = BTreeMap::new();
            obj.insert("center_x".into(), Json::Int((x + rw / 2) as i64));
            obj.insert("center_y".into(), Json::Int((y + rh / 2) as i64));
            obj.insert("width".into(), Json::Int(rw as i64));
            obj.insert("height".into(), Json::Int(rh as i64));
            obj.insert("variance".into(), Json::Float(var));
            obj.insert("dominant_color".into(), Json::Str(to_hex(dom)));
            println!("{}", Json::Object(obj).to_string_compact());
        } else {
            let mut obj = BTreeMap::new();
            obj.insert(
                "error".into(),
                Json::Str("No region found under the threshold.".into()),
            );
            println!("{}", Json::Object(obj).to_string_compact());
        }
        return 0;
    }

    match find_least_or_busiest(&ig, width, height, stride, h_pad, v_pad, busiest) {
        Ok(((x, y), var)) => {
            let dom = dominant_color_rgb(&img, x, y, width, height);
            let mut obj = BTreeMap::new();
            obj.insert("center_x".into(), Json::Int((x + width / 2) as i64));
            obj.insert("center_y".into(), Json::Int((y + height / 2) as i64));
            obj.insert("width".into(), Json::Int(width as i64));
            obj.insert("height".into(), Json::Int(height as i64));
            obj.insert("variance".into(), Json::Float(var));
            obj.insert("dominant_color".into(), Json::Str(to_hex(dom)));
            println!("{}", Json::Object(obj).to_string_compact());
            0
        }
        Err(e) => {
            eprintln!("{}", e);
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn text_color_finds_bg_and_fg() {
        // 40x20 dark navy image with a small bright yellow block in the center
        let (w, h) = (40, 20);
        let mut data = vec![0u8; w * h * 3];
        for y in 0..h {
            for x in 0..w {
                let off = (y * w + x) * 3;
                if (15..25).contains(&x) && (8..12).contains(&y) {
                    data[off] = 250;
                    data[off + 1] = 240;
                    data[off + 2] = 40;
                } else {
                    data[off] = 20;
                    data[off + 1] = 30;
                    data[off + 2] = 60;
                }
            }
        }
        let img = RgbImage { width: w, height: h, data };
        let (bg, fg) = compute_text_color(&img);
        assert_eq!(bg, [20, 30, 60]);
        assert_eq!(fg, [250, 240, 40]);
    }

    #[test]
    fn least_busy_picks_flat_half_and_busiest_picks_noisy_half() {
        let (w, h) = (120, 60);
        let mut data = vec![0u8; w * h * 3];
        for y in 0..h {
            for x in 0..w {
                let off = (y * w + x) * 3;
                if x < 60 {
                    // Flat teal left half
                    data[off] = 30;
                    data[off + 1] = 120;
                    data[off + 2] = 140;
                } else {
                    // Checkerboard high-variance right half
                    let v = if (x + y) % 2 == 0 { 240 } else { 10 };
                    data[off] = v;
                    data[off + 1] = v;
                    data[off + 2] = v;
                }
            }
        }
        let img = RgbImage { width: w, height: h, data };
        let ig = IntegralGray::from_rgb(&img);
        let ((lx, _), lvar) = find_least_or_busiest(&ig, 30, 30, 5, 5, 5, false).unwrap();
        let ((bx, _), bvar) = find_least_or_busiest(&ig, 30, 30, 5, 5, 5, true).unwrap();
        assert!(lx < 40, "least busy should be on left half, got x={}", lx);
        assert!(lvar < 1.0, "flat variance should be ~0, got {}", lvar);
        assert!(bx >= 60, "busiest should be on right half, got x={}", bx);
        assert!(bvar > 5000.0, "checkerboard variance should be high, got {}", bvar);
        let dom = dominant_color_rgb(&img, lx, 10, 30, 30);
        assert_eq!(dom, [30, 120, 140]);
    }
}
