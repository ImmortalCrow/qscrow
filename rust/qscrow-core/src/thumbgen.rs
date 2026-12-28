//! Freedesktop thumbnail cache generator (port of scripts/thumbnails/thumbgen.py).
//!
//! Cache layout: $XDG_CACHE_HOME/thumbnails/<size>/<md5 of file uri>.png where the
//! uri is "file://" + the resolved path with every segment percent-encoded like
//! JavaScript's encodeURIComponent(), so hashes match ThumbnailImage.qml.

use crate::sys;
use std::collections::VecDeque;
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::mpsc;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

const IMAGE_SUFFIXES: &[&str] = &[
    "jpg", "jpeg", "png", "webp", "avif", "bmp", "tif", "tiff", "svg", "gif",
];
const VIDEO_SUFFIXES: &[&str] = &[
    "mp4", "webm", "mkv", "avi", "mov", "m4v", "wmv", "flv", "ogv", "3gp", "qt",
];

fn size_pixels(key: &str) -> Option<u32> {
    match key {
        "normal" => Some(128),
        "large" => Some(256),
        "x-large" => Some(512),
        "xx-large" => Some(1024),
        _ => None,
    }
}

// ───────────────────────────────────────────────────────────── md5

pub fn md5(data: &[u8]) -> [u8; 16] {
    const S: [u32; 64] = [
        7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5,
        9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10,
        15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
    ];
    let k: Vec<u32> = (0..64)
        .map(|i| ((i as f64 + 1.0).sin().abs() * 4294967296.0) as u32)
        .collect();
    let (mut a0, mut b0, mut c0, mut d0) = (0x67452301u32, 0xefcdab89u32, 0x98badcfeu32, 0x10325476u32);

    let mut msg = data.to_vec();
    msg.push(0x80);
    while msg.len() % 64 != 56 {
        msg.push(0);
    }
    msg.extend_from_slice(&((data.len() as u64).wrapping_mul(8)).to_le_bytes());

    for chunk in msg.chunks_exact(64) {
        let m: Vec<u32> = chunk
            .chunks_exact(4)
            .map(|w| u32::from_le_bytes([w[0], w[1], w[2], w[3]]))
            .collect();
        let (mut a, mut b, mut c, mut d) = (a0, b0, c0, d0);
        for i in 0..64 {
            let (mut f, g) = match i / 16 {
                0 => ((b & c) | (!b & d), i),
                1 => ((d & b) | (!d & c), (5 * i + 1) % 16),
                2 => (b ^ c ^ d, (3 * i + 5) % 16),
                _ => (c ^ (b | !d), (7 * i) % 16),
            };
            f = f.wrapping_add(a).wrapping_add(k[i]).wrapping_add(m[g]);
            a = d;
            d = c;
            c = b;
            b = b.wrapping_add(f.rotate_left(S[i]));
        }
        a0 = a0.wrapping_add(a);
        b0 = b0.wrapping_add(b);
        c0 = c0.wrapping_add(c);
        d0 = d0.wrapping_add(d);
    }
    let mut out = [0u8; 16];
    out[0..4].copy_from_slice(&a0.to_le_bytes());
    out[4..8].copy_from_slice(&b0.to_le_bytes());
    out[8..12].copy_from_slice(&c0.to_le_bytes());
    out[12..16].copy_from_slice(&d0.to_le_bytes());
    out
}

fn md5_hex(data: &[u8]) -> String {
    md5(data).iter().map(|b| format!("{:02x}", b)).collect()
}

fn js_encode_uri_component(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for &b in text.as_bytes() {
        let c = b as char;
        if c.is_ascii_alphanumeric() || "-_.!~*'()".contains(c) {
            out.push(c);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

fn thumbnail_uri(path: &Path) -> String {
    let abs = fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
    let abs = abs.to_string_lossy().into_owned();
    let encoded: Vec<String> = abs.split('/').map(js_encode_uri_component).collect();
    format!("file://{}", encoded.join("/"))
}

fn thumbnail_hash(path: &Path) -> String {
    md5_hex(thumbnail_uri(path).as_bytes())
}

fn cache_dir(size_key: &str) -> PathBuf {
    sys::xdg_cache_home().join("thumbnails").join(size_key)
}

// ───────────────────────────────────────────────────────────── rendering

fn ext_lower(path: &Path) -> String {
    path.extension()
        .and_then(|e| e.to_str())
        .map(|e| e.to_lowercase())
        .unwrap_or_default()
}

fn render_image(source: &Path, target: &Path, pixels: u32) -> bool {
    let geom = format!("{}x{}", pixels, pixels);
    sys::run_cmd_timeout(
        "magick",
        &[
            &source.to_string_lossy(),
            "-auto-orient",
            "-limit",
            "memory",
            "256MiB",
            "-limit",
            "map",
            "512MiB",
            "-resize",
            &geom,
            "-strip",
            &target.to_string_lossy(),
        ],
        Duration::from_secs(60),
    )
    .is_some()
}

fn render_video(source: &Path, target: &Path, pixels: u32) -> bool {
    let src = source.to_string_lossy().into_owned();
    let dst = target.to_string_lossy().into_owned();
    if sys::which("ffmpegthumbnailer").is_some() {
        return sys::run_cmd_timeout(
            "ffmpegthumbnailer",
            &["-s", &pixels.to_string(), "-i", &src, "-o", &dst],
            Duration::from_secs(60),
        )
        .is_some();
    }
    let vf = format!("scale={0}:{0}:force_original_aspect_ratio=decrease", pixels);
    for seek in ["00:00:03", "00:00:01", "00:00:00"] {
        if sys::run_cmd_timeout(
            "ffmpeg",
            &[
                "-y", "-ss", seek, "-i", &src, "-frames:v", "1", "-vf", &vf, "-f", "image2", &dst,
            ],
            Duration::from_secs(120),
        )
        .is_some()
        {
            return true;
        }
    }
    false
}

fn make_thumbnail(path: &Path, size_key: &str) -> bool {
    let ext = ext_lower(path);
    let is_video = VIDEO_SUFFIXES.contains(&ext.as_str());
    let is_image = IMAGE_SUFFIXES.contains(&ext.as_str());
    if !is_video && !is_image {
        return false;
    }
    let Some(pixels) = size_pixels(size_key) else {
        return false;
    };
    let target_dir = cache_dir(size_key);
    let target = target_dir.join(format!("{}.png", thumbnail_hash(path)));

    let Ok(meta) = fs::metadata(path) else {
        return false;
    };
    let Ok(mtime) = meta.modified() else {
        return false;
    };
    if let Ok(tm) = fs::metadata(&target).and_then(|m| m.modified()) {
        if tm >= mtime {
            return false;
        }
    }

    let _ = fs::create_dir_all(&target_dir);
    let tmp_name = format!("{}.tmp.png", target.file_name().unwrap().to_string_lossy());
    let temporary = target.with_file_name(tmp_name);
    let _ = fs::remove_file(&temporary);

    let ok = if is_video {
        render_video(path, &temporary, pixels)
    } else {
        render_image(path, &temporary, pixels)
    };
    if !ok || !temporary.exists() {
        let _ = fs::remove_file(&temporary);
        return false;
    }
    if fs::rename(&temporary, &target).is_err() {
        let _ = fs::remove_file(&temporary);
        return false;
    }
    if let Ok(f) = OpenOptions::new().write(true).open(&target) {
        let _ = f.set_modified(mtime);
    }
    true
}

fn collect_files(dir: &Path, recursive: bool, out: &mut Vec<PathBuf>) {
    let Ok(rd) = fs::read_dir(dir) else { return };
    for e in rd.flatten() {
        let p = e.path();
        let ft = e.file_type();
        if ft.as_ref().map(|t| t.is_dir()).unwrap_or(false) {
            if recursive {
                collect_files(&p, true, out);
            }
        } else if fs::metadata(&p).map(|m| m.is_file()).unwrap_or(false) {
            out.push(p);
        }
    }
}

pub fn run(args: &[String]) -> i32 {
    let mut img_dirs = String::new();
    let mut size = "normal".to_string();
    let mut workers: usize = 4;
    let mut only_images = false;
    let mut recursive = false;
    let mut machine_progress = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "-d" | "--img_dirs" if i + 1 < args.len() => {
                img_dirs = args[i + 1].clone();
                i += 2;
            }
            "-s" | "--size" if i + 1 < args.len() => {
                size = args[i + 1].clone();
                i += 2;
            }
            "-w" | "--workers" if i + 1 < args.len() => {
                workers = args[i + 1].parse().unwrap_or(4).max(1);
                i += 2;
            }
            "-i" | "--only_images" => {
                only_images = true;
                i += 1;
            }
            "-r" | "--recursive" => {
                recursive = true;
                i += 1;
            }
            "--machine_progress" => {
                machine_progress = true;
                i += 1;
            }
            _ => i += 1,
        }
    }
    if img_dirs.is_empty() || size_pixels(&size).is_none() {
        eprintln!("thumbgen: missing -d <dirs> or invalid --size (normal, large, x-large, xx-large)");
        return 2;
    }

    let stdout = io::stdout();
    for dir_str in img_dirs.split_whitespace() {
        let dir = PathBuf::from(dir_str);
        if !dir.is_dir() {
            eprintln!(
                "{} doesn't exist or isn't a valid directory!",
                fs::canonicalize(&dir).unwrap_or(dir.clone()).display()
            );
            return 1;
        }
        let mut files = Vec::new();
        collect_files(&dir, recursive, &mut files);
        files.retain(|f| {
            let e = ext_lower(f);
            let img = IMAGE_SUFFIXES.contains(&e.as_str());
            let vid = VIDEO_SUFFIXES.contains(&e.as_str());
            if only_images {
                img
            } else {
                img || vid
            }
        });
        let total = files.len();
        {
            let mut out = stdout.lock();
            let _ = writeln!(
                out,
                "Found {} files in the directory: {}",
                total,
                fs::canonicalize(&dir).unwrap_or(dir.clone()).display()
            );
            let _ = out.flush();
        }

        let queue = Arc::new(Mutex::new(files.into_iter().collect::<VecDeque<PathBuf>>()));
        let (tx, rx) = mpsc::channel::<PathBuf>();
        let mut handles = Vec::new();
        for _ in 0..workers.min(total.max(1)) {
            let queue = Arc::clone(&queue);
            let tx = tx.clone();
            let size = size.clone();
            handles.push(thread::spawn(move || loop {
                let next = queue.lock().ok().and_then(|mut q| q.pop_front());
                let Some(path) = next else { break };
                make_thumbnail(&path, &size);
                if tx.send(path).is_err() {
                    break;
                }
            }));
        }
        drop(tx);

        let mut completed = 0usize;
        for path in rx {
            completed += 1;
            if machine_progress {
                let mut out = stdout.lock();
                let _ = writeln!(out, "PROGRESS {}/{} FILE {}", completed, total, path.display());
                let _ = out.flush();
            }
        }
        for h in handles {
            let _ = h.join();
        }
    }
    println!("Thumbnail Generation Completed!");
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn md5_known_vectors() {
        assert_eq!(md5_hex(b""), "d41d8cd98f00b204e9800998ecf8427e");
        assert_eq!(md5_hex(b"abc"), "900150983cd24fb0d6963f7d28e17f72");
        assert_eq!(
            md5_hex(b"The quick brown fox jumps over the lazy dog"),
            "9e107d9d372bb6826bd81d3542a419d6"
        );
    }

    #[test]
    fn uri_encoding_matches_js() {
        assert_eq!(js_encode_uri_component("a b&é(1)"), "a%20b%26%C3%A9(1)");
    }
}
