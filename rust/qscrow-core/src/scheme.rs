//! Port of scripts/colors/scheme_for_image.py: picks a Material scheme from the
//! image's Hasler–Süsstrunk colorfulness (no OpenCV/NumPy needed; decoding and
//! box-filter downscaling are delegated to ImageMagick as PPM).

use std::process::{Command, Stdio};

fn load_small_rgb(path: &str) -> Option<Vec<u8>> {
    let src = format!("{}[0]", path);
    let out = Command::new("magick")
        .args([
            src.as_str(),
            "-alpha",
            "off",
            "-filter",
            "box",
            "-resize",
            "128x128>",
            "-depth",
            "8",
            "ppm:-",
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    let b = &out.stdout;
    if b.len() < 2 || &b[0..2] != b"P6" {
        return None;
    }
    let mut i = 2usize;
    let mut nums = [0usize; 3];
    for n in nums.iter_mut() {
        while i < b.len() && b[i].is_ascii_whitespace() {
            i += 1;
        }
        let s = i;
        while i < b.len() && b[i].is_ascii_digit() {
            i += 1;
        }
        *n = std::str::from_utf8(&b[s..i]).ok()?.parse().ok()?;
    }
    i += 1;
    let need = nums[0].checked_mul(nums[1])?.checked_mul(3)?;
    if nums[0] == 0 || nums[1] == 0 || b.len() < i + need {
        return None;
    }
    Some(b[i..i + need].to_vec())
}

pub fn colorfulness(rgb: &[u8]) -> f64 {
    let n = (rgb.len() / 3) as f64;
    let (mut s_rg, mut s_rg2, mut s_yb, mut s_yb2) = (0.0, 0.0, 0.0, 0.0);
    for px in rgb.chunks_exact(3) {
        let (r, g, b) = (px[0] as f64, px[1] as f64, px[2] as f64);
        let rg = (r - g).abs();
        let yb = (0.5 * (r + g) - b).abs();
        s_rg += rg;
        s_rg2 += rg * rg;
        s_yb += yb;
        s_yb2 += yb * yb;
    }
    let (mean_rg, mean_yb) = (s_rg / n, s_yb / n);
    let std_rg = (s_rg2 / n - mean_rg * mean_rg).max(0.0).sqrt();
    let std_yb = (s_yb2 / n - mean_yb * mean_yb).max(0.0).sqrt();
    (std_rg.powi(2) + std_yb.powi(2)).sqrt() + 0.3 * (mean_rg.powi(2) + mean_yb.powi(2)).sqrt()
}

pub fn run(args: &[String]) -> i32 {
    let mut mode = false;
    let mut path: Option<&String> = None;
    for a in args {
        if a == "--colorfulness" {
            mode = true;
        } else if path.is_none() {
            path = Some(a);
        }
    }
    let Some(path) = path else {
        println!("scheme-tonal-spot");
        return 1;
    };
    let Some(rgb) = load_small_rgb(path) else {
        println!("scheme-tonal-spot");
        return 1;
    };
    let c = colorfulness(&rgb);
    if mode {
        println!("{}", c);
    } else if c < 40.0 {
        println!("scheme-neutral");
    } else {
        println!("scheme-tonal-spot");
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grey_is_not_colorful_and_saturated_is() {
        let grey = vec![128u8; 30];
        assert!(colorfulness(&grey) < 1e-9);
        let mut vivid = Vec::new();
        for i in 0..20 {
            if i % 2 == 0 {
                vivid.extend_from_slice(&[255, 0, 0]);
            } else {
                vivid.extend_from_slice(&[0, 0, 255]);
            }
        }
        assert!(colorfulness(&vivid) > 40.0);
    }
}
