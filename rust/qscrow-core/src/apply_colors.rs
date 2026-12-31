use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

/// Fast native replacement for the ~100 sequential `sed -i` forks in
/// `scripts/colors/applycolor.sh`.
///
/// Usage: qscrow-core apply-colors --scss <path> --template-dir <dir> --out-dir <dir> [--alpha 100] [--push-pts]
pub fn run(args: &[String]) -> i32 {
    let mut scss_path = String::new();
    let mut template_dir = String::new();
    let mut out_dir = String::new();
    let mut term_alpha = "100".to_string();
    let mut push_pts = false;

    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--scss" if i + 1 < args.len() => {
                scss_path = args[i + 1].clone();
                i += 2;
            }
            "--template-dir" if i + 1 < args.len() => {
                template_dir = args[i + 1].clone();
                i += 2;
            }
            "--out-dir" if i + 1 < args.len() => {
                out_dir = args[i + 1].clone();
                i += 2;
            }
            "--alpha" if i + 1 < args.len() => {
                term_alpha = args[i + 1].clone();
                i += 2;
            }
            "--push-pts" => {
                push_pts = true;
                i += 1;
            }
            _ => i += 1,
        }
    }

    if scss_path.is_empty() || template_dir.is_empty() || out_dir.is_empty() {
        eprintln!("Usage: qscrow-core apply-colors --scss <path> --template-dir <dir> --out-dir <dir> [--alpha 100] [--push-pts]");
        return 2;
    }

    let scss_text = match fs::read_to_string(&scss_path) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("apply-colors: cannot read {}: {}", scss_path, e);
            return 1;
        }
    };

    let pairs = parse_scss_colors(&scss_text);
    if let Err(e) = fs::create_dir_all(&out_dir) {
        eprintln!("apply-colors: cannot create {}: {}", out_dir, e);
        return 1;
    }

    let tpl_root = Path::new(&template_dir);
    let out_root = Path::new(&out_dir);

    // 1. kitty-theme.conf
    let kitty_tpl = tpl_root.join("kitty-theme.conf");
    if let Ok(raw) = fs::read_to_string(&kitty_tpl) {
        let rendered = render_template(&raw, &pairs, None);
        let _ = write_atomic(&out_root.join("kitty-theme.conf"), rendered.as_bytes());
    }

    // 2. sequences.txt
    let seq_tpl = tpl_root.join("sequences.txt");
    if let Ok(raw) = fs::read_to_string(&seq_tpl) {
        let rendered = render_template(&raw, &pairs, Some(&term_alpha));
        let seq_bytes = rendered.as_bytes();
        let _ = write_atomic(&out_root.join("sequences.txt"), seq_bytes);
        if push_pts {
            broadcast_to_pts(seq_bytes);
        }
    }

    0
}

fn parse_scss_colors(scss: &str) -> Vec<(String, String)> {
    let mut pairs = Vec::new();
    for line in scss.lines() {
        let Some((lhs, rhs)) = line.split_once(':') else {
            continue;
        };
        let name = lhs.trim();
        if name.is_empty() {
            continue;
        }
        let val = rhs.split(';').next().unwrap_or("").trim();
        let hex = val.strip_prefix('#').unwrap_or(val).trim();
        if !hex.is_empty() {
            pairs.push((format!("{} #", name), hex.to_string()));
        }
    }
    // Sort longest key first so `$surface` never partially matches `$surfaceContainer`
    pairs.sort_by(|a, b| b.0.len().cmp(&a.0.len()));
    pairs
}

fn render_template(raw: &str, pairs: &[(String, String)], alpha: Option<&str>) -> String {
    let mut out = raw.to_string();
    for (needle, replacement) in pairs {
        if out.contains(needle.as_str()) {
            out = out.replace(needle.as_str(), replacement.as_str());
        }
    }
    if let Some(a) = alpha {
        out = out.replace("$alpha", a);
    }
    out
}

fn write_atomic(dest: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let mut tmp = PathBuf::from(dest);
    let fname = dest
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("tmp");
    tmp.set_file_name(format!(".{}.{}.tmp", fname, std::process::id()));
    fs::write(&tmp, bytes)?;
    fs::rename(&tmp, dest)?;
    Ok(())
}

fn kwrited_pts_paths() -> std::collections::HashSet<PathBuf> {
    let mut skip = std::collections::HashSet::new();
    let Ok(procs) = fs::read_dir("/proc") else {
        return skip;
    };
    for entry in procs.flatten() {
        let name = entry.file_name();
        let Some(pid_str) = name.to_str() else { continue };
        if !pid_str.chars().all(|c| c.is_ascii_digit()) {
            continue;
        }
        let comm_path = entry.path().join("comm");
        let Ok(comm) = fs::read_to_string(&comm_path) else { continue };
        if comm.trim() != "kwrited" {
            continue;
        }
        let fd_dir = entry.path().join("fd");
        if let Ok(fds) = fs::read_dir(fd_dir) {
            for fd in fds.flatten() {
                if let Ok(target) = fs::read_link(fd.path()) {
                    if target.starts_with("/dev/pts/") {
                        skip.insert(target);
                    }
                }
            }
        }
    }
    skip
}

fn broadcast_to_pts(bytes: &[u8]) {
    let Ok(entries) = fs::read_dir("/dev/pts") else {
        return;
    };
    let skip_pts = kwrited_pts_paths();
    const O_NONBLOCK: i32 = 0x800;
    for entry in entries.flatten() {
        let name = entry.file_name();
        let Some(s) = name.to_str() else { continue };
        if s.is_empty() || !s.chars().all(|c| c.is_ascii_digit()) {
            continue;
        }
        let p = entry.path();
        if skip_pts.contains(&p) {
            continue;
        }
        if let Ok(mut f) = OpenOptions::new()
            .write(true)
            .custom_flags(O_NONBLOCK)
            .open(&p)
        {
            let _ = f.write_all(bytes);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_scss_template_without_prefix_collision() {
        let scss = "$surface: #112233;\n$surfaceContainer: #445566;\n";
        let pairs = parse_scss_colors(scss);
        let tpl = "a=$surface #\nb=$surfaceContainer #\nc=$alpha\n";
        let rendered = render_template(tpl, &pairs, Some("100"));
        assert_eq!(rendered, "a=112233\nb=445566\nc=100\n");
    }
}
