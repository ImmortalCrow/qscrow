use crate::json::{self, Json};
use crate::sys;
use std::collections::{BTreeMap, HashSet};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Duration;

const MEDIA_IMAGES: &[&str] = &[
    "png", "jpg", "jpeg", "gif", "webp", "bmp", "svg", "tif", "tiff", "ico", "heic",
];
const MEDIA_VIDEOS: &[&str] = &["mp4", "mkv", "webm", "avi", "mov", "m4v", "3gp", "ogv"];
const MEDIA_AUDIOS: &[&str] = &["mp3", "flac", "ogg", "opus", "wav", "aac", "m4a", "wma"];

fn media_kind(path: &str) -> Option<&'static str> {
    let ext = Path::new(path)
        .extension()
        .and_then(|e| e.to_str())?
        .to_ascii_lowercase();
    if MEDIA_IMAGES.contains(&ext.as_str()) {
        Some("image")
    } else if MEDIA_VIDEOS.contains(&ext.as_str()) {
        Some("video")
    } else if MEDIA_AUDIOS.contains(&ext.as_str()) {
        Some("audio")
    } else {
        None
    }
}

fn shortcut_dir(low: &str, home: &Path) -> Option<PathBuf> {
    match low {
        "home" => Some(home.to_path_buf()),
        "downloads" => Some(home.join("Downloads")),
        "documents" => Some(home.join("Documents")),
        "desktop" => Some(home.join("Desktop")),
        "pictures" => Some(home.join("Pictures")),
        "videos" => Some(home.join("Videos")),
        "music" => Some(home.join("Music")),
        "config" => Some(home.join(".config")),
        _ => None,
    }
}

fn make_file_entry(path_str: &str) -> Option<BTreeMap<String, Json>> {
    let p = Path::new(path_str);
    let sym_meta = fs::symlink_metadata(p).ok()?;
    let meta = fs::metadata(p).ok()?;
    let is_dir = meta.is_dir();
    let abs_path = if sym_meta.file_type().is_symlink() {
        p.to_string_lossy().into_owned()
    } else {
        fs::canonicalize(p)
            .unwrap_or_else(|_| p.to_path_buf())
            .to_string_lossy()
            .into_owned()
    };
    let display_name = if matches!(abs_path.as_str(), "/" | "/home" | "/tmp" | "/mnt") {
        abs_path.clone()
    } else {
        p.file_name()
            .and_then(|n| n.to_str())
            .filter(|s| !s.is_empty())
            .map(|s| s.to_string())
            .unwrap_or_else(|| abs_path.clone())
    };
    let comment = if is_dir {
        format!("{} — Open folder", abs_path)
    } else {
        format!("{} — Reveal in file manager", abs_path)
    };
    let verb = if is_dir { "Open" } else { "Reveal" };

    let mut obj = BTreeMap::new();
    obj.insert("path".to_string(), Json::Str(abs_path));
    obj.insert("name".to_string(), Json::Str(display_name));
    obj.insert("is_dir".to_string(), Json::Bool(is_dir));
    obj.insert("comment".to_string(), Json::Str(comment));
    obj.insert("verb".to_string(), Json::Str(verb.to_string()));
    Some(obj)
}

fn add_file_path(results: &mut Vec<Json>, seen: &mut HashSet<String>, p_str: &str) {
    let norm = sys::normpath(p_str);
    if seen.contains(&norm) {
        return;
    }
    if let Some(entry) = make_file_entry(&norm) {
        seen.insert(norm);
        results.push(Json::Object(entry));
    }
}

fn search_files(raw_query: &str) -> Json {
    let q = raw_query.trim();
    if !q.starts_with('/') {
        return Json::Array(Vec::new());
    }

    let home = sys::home_dir();
    let home_str = home.to_string_lossy().into_owned();
    let mut results: Vec<Json> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();

    let stripped = q.trim_start_matches('/').trim();
    if stripped.is_empty() {
        for d in [
            home_str.as_str(),
            "/home",
            "/tmp",
            &format!("{}/Documents", home_str),
            &format!("{}/Downloads", home_str),
            &format!("{}/Desktop", home_str),
        ] {
            add_file_path(&mut results, &mut seen, d);
        }
        return Json::Array(results);
    }

    let low = stripped.to_lowercase();
    if let Some(sc) = shortcut_dir(&low, &home) {
        if Path::new(q).exists() {
            add_file_path(&mut results, &mut seen, q);
        }
        add_file_path(&mut results, &mut seen, &sc.to_string_lossy());
    }

    let home_prefixed = format!("{}{}", home_str, q);
    let expanded = if !Path::new(q).exists() && Path::new(&home_prefixed).exists() {
        home_prefixed.as_str()
    } else {
        q
    };

    if Path::new(expanded).exists() {
        add_file_path(&mut results, &mut seen, expanded);
        if Path::new(expanded).is_dir() {
            if let Ok(rd) = fs::read_dir(expanded) {
                let mut children: Vec<(bool, String, PathBuf)> = rd
                    .flatten()
                    .filter_map(|e| {
                        let name = e.file_name().to_str()?.to_string();
                        if name.starts_with('.') {
                            return None;
                        }
                        let p = e.path();
                        let is_dir = p.is_dir();
                        Some((!is_dir, name, p))
                    })
                    .collect();
                children.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.to_lowercase().cmp(&b.1.to_lowercase())));
                for (_, _, p) in children {
                    add_file_path(&mut results, &mut seen, &p.to_string_lossy());
                    if results.len() >= 12 {
                        break;
                    }
                }
            }
        }
    }

    for candidate in [q, home_prefixed.as_str()] {
        let p = Path::new(candidate);
        let parent_dir = p.parent();
        let partial_name = p
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("")
            .to_lowercase();
        if let Some(parent) = parent_dir {
            if parent.is_dir() {
                if let Ok(rd) = fs::read_dir(parent) {
                    let mut children: Vec<(bool, bool, String, PathBuf)> = rd
                        .flatten()
                        .filter_map(|e| {
                            let name = e.file_name().to_str()?.to_string();
                            if !partial_name.starts_with('.') && name.starts_with('.') {
                                return None;
                            }
                            let nlow = name.to_lowercase();
                            if !nlow.contains(&partial_name) {
                                return None;
                            }
                            let cp = e.path();
                            let starts = nlow.starts_with(&partial_name);
                            let is_dir = cp.is_dir();
                            Some((!starts, !is_dir, name, cp))
                        })
                        .collect();
                    children.sort_by(|a, b| {
                        a.0.cmp(&b.0)
                            .then_with(|| a.1.cmp(&b.1))
                            .then_with(|| a.2.to_lowercase().cmp(&b.2.to_lowercase()))
                    });
                    for (_, _, _, cp) in children {
                        add_file_path(&mut results, &mut seen, &cp.to_string_lossy());
                        if results.len() >= 12 {
                            break;
                        }
                    }
                }
            }
        }
    }

    if results.len() < 10
        && !stripped.contains('/')
        && stripped.len() >= 2
        && sys::which("fd").is_some()
    {
        if let Some(fd_out) = sys::run_cmd_timeout(
            "fd",
            &[
                "--follow",
                "--max-depth",
                "4",
                "--max-results",
                "12",
                "--color",
                "never",
                "-i",
                stripped,
                &home_str,
            ],
            Duration::from_millis(1500),
        ) {
            let mut lines: Vec<&str> = fd_out
                .lines()
                .map(|l| l.trim())
                .filter(|l| !l.is_empty())
                .collect();
            lines.sort_by(|a, b| {
                let da = !Path::new(a).is_dir();
                let db = !Path::new(b).is_dir();
                da.cmp(&db).then_with(|| a.len().cmp(&b.len()))
            });
            for line in lines {
                add_file_path(&mut results, &mut seen, line);
                if results.len() >= 12 {
                    break;
                }
            }
        }
    }

    results.truncate(12);
    Json::Array(results)
}

fn xdg_media_folders() -> Vec<String> {
    let home = sys::home_dir();
    let home_str = home.to_string_lossy().into_owned();
    let mut values: BTreeMap<String, String> = BTreeMap::new();

    if let Ok(content) = fs::read_to_string(home.join(".config/user-dirs.dirs")) {
        for raw_line in content.lines() {
            let line = raw_line.trim();
            for key in ["PICTURES", "VIDEOS", "MUSIC"] {
                let prefix = format!("XDG_{}_DIR=", key);
                if let Some(rest) = line.strip_prefix(&prefix) {
                    let unquoted = rest.trim().trim_matches('"').trim();
                    let replaced = unquoted.replace("$HOME", &home_str);
                    let expanded = sys::expand_tilde(&replaced);
                    let full = if expanded.is_absolute() {
                        expanded
                    } else {
                        home.join(expanded)
                    };
                    values.insert(key.to_string(), full.to_string_lossy().into_owned());
                }
            }
        }
    }

    let mut folders = Vec::new();
    for (key, fallback) in [
        ("PICTURES", "Pictures"),
        ("VIDEOS", "Videos"),
        ("MUSIC", "Music"),
    ] {
        let f = values
            .get(key)
            .cloned()
            .unwrap_or_else(|| home.join(fallback).to_string_lossy().into_owned());
        if !folders.contains(&f) {
            folders.push(f);
        }
    }
    let downloads = home.join("Downloads").to_string_lossy().into_owned();
    if !folders.contains(&downloads) {
        folders.push(downloads);
    }
    folders
}

fn walk_media_dir(
    dir: &Path,
    depth: usize,
    q_low: &str,
    limit: usize,
    seen: &mut HashSet<String>,
    paths: &mut Vec<String>,
) {
    if paths.len() >= limit || depth > 4 {
        return;
    }
    let Ok(rd) = fs::read_dir(dir) else { return };
    let mut subdirs = Vec::new();
    for entry in rd.flatten() {
        if paths.len() >= limit {
            return;
        }
        let name = entry.file_name();
        let Some(name_str) = name.to_str() else {
            continue;
        };
        if name_str.starts_with('.') {
            continue;
        }
        let p = entry.path();
        let is_dir = entry.file_type().map(|ft| ft.is_dir()).unwrap_or(false);
        if is_dir {
            if depth < 4 {
                subdirs.push(p);
            }
        } else if media_kind(name_str).is_some()
            && (q_low.is_empty() || name_str.to_lowercase().contains(q_low))
        {
            let norm = sys::normpath(&p.to_string_lossy());
            if seen.insert(norm.clone()) {
                paths.push(norm);
            }
        }
    }
    for sub in subdirs {
        if paths.len() >= limit {
            return;
        }
        walk_media_dir(&sub, depth + 1, q_low, limit, seen, paths);
    }
}

fn media_search(query: &str, folders_arg: &str, limit_arg: &str) -> Json {
    let q = query.trim();
    let limit = limit_arg.parse::<usize>().unwrap_or(12).max(1);

    let explicit_folders: Vec<String> = json::parse(folders_arg)
        .ok()
        .and_then(|v| v.as_array().map(|arr| {
            arr.iter()
                .filter_map(|x| x.as_str().map(|s| sys::expand_tilde(s).to_string_lossy().into_owned()))
                .collect()
        }))
        .unwrap_or_default();

    let raw_dirs = if explicit_folders.is_empty() {
        xdg_media_folders()
    } else {
        explicit_folders
    };
    let search_dirs: Vec<String> = raw_dirs
        .into_iter()
        .filter(|d| !d.is_empty() && Path::new(d).is_dir())
        .collect();
    if search_dirs.is_empty() {
        return Json::Array(Vec::new());
    }

    let mut paths: Vec<String> = Vec::new();
    let mut seen: HashSet<String> = HashSet::new();

    let mut used_fd = false;
    if let Some(fd_bin) = sys::which("fd") {
        let mut args: Vec<String> = vec![
            "--follow".into(),
            "--type".into(),
            "f".into(),
            "--max-depth".into(),
            "4".into(),
            "--max-results".into(),
            limit.to_string(),
            "--color".into(),
            "never".into(),
            "-i".into(),
            if q.is_empty() { ".".into() } else { q.into() },
        ];
        for ext in MEDIA_IMAGES
            .iter()
            .chain(MEDIA_VIDEOS.iter())
            .chain(MEDIA_AUDIOS.iter())
        {
            args.push("--extension".into());
            args.push((*ext).into());
        }
        args.extend(search_dirs.iter().cloned());
        let str_refs: Vec<&str> = args.iter().map(|s| s.as_str()).collect();
        if let Some(out) = sys::run_cmd_timeout(
            &fd_bin.to_string_lossy(),
            &str_refs,
            Duration::from_millis(1500),
        ) {
            used_fd = true;
            for line in out.lines() {
                let l = line.trim();
                if !l.is_empty() && media_kind(l).is_some() {
                    let norm = sys::normpath(l);
                    if seen.insert(norm.clone()) {
                        paths.push(norm);
                    }
                }
            }
        }
    }

    if !used_fd {
        let q_low = q.to_lowercase();
        for dir in &search_dirs {
            walk_media_dir(Path::new(dir), 0, &q_low, limit, &mut seen, &mut paths);
            if paths.len() >= limit {
                break;
            }
        }
    }

    let mut results = Vec::new();
    for path in paths.into_iter().take(limit) {
        let Some(mut entry) = make_file_entry(&path) else {
            continue;
        };
        let kind = media_kind(&path).unwrap_or("image");
        entry.insert(
            "comment".to_string(),
            Json::Str(format!("{} — Open with default app", path)),
        );
        entry.insert("verb".to_string(), Json::Str("Open".to_string()));
        entry.insert("is_dir".to_string(), Json::Bool(false));
        entry.insert("kind".to_string(), Json::Str(kind.to_string()));
        results.push(Json::Object(entry));
    }
    Json::Array(results)
}

fn complete_commands(token: &str) -> Vec<(String, &'static str)> {
    let low = token.to_lowercase();
    let Some(path_var) = env::var_os("PATH") else {
        return Vec::new();
    };
    let mut names: HashSet<String> = HashSet::new();
    for dir in env::split_paths(&path_var) {
        if dir.as_os_str().is_empty() {
            continue;
        }
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in rd.flatten() {
            let Some(name) = entry.file_name().to_str().map(|s| s.to_string()) else {
                continue;
            };
            if !name.to_lowercase().starts_with(&low) {
                continue;
            }
            if sys::is_executable_file(&entry.path()) {
                names.insert(name);
            }
        }
    }
    let mut matches: Vec<String> = names.into_iter().collect();
    matches.sort_by(|a, b| a.len().cmp(&b.len()).then_with(|| a.to_lowercase().cmp(&b.to_lowercase())));
    matches.into_iter().map(|n| (n, "command")).collect()
}

fn complete_paths(token: &str) -> Vec<(String, &'static str)> {
    let home = sys::home_dir();
    let cwd = env::current_dir().unwrap_or_else(|_| PathBuf::from("/"));

    let expanded = if let Some(rest) = token.strip_prefix("~/") {
        home.join(rest)
    } else if let Some(rest) = token.strip_prefix('~') {
        home.join(rest)
    } else if let Some(rest) = token.strip_prefix("./") {
        cwd.join(rest)
    } else if let Some(rest) = token.strip_prefix('.') {
        cwd.join(rest)
    } else {
        PathBuf::from(token)
    };

    let (parent, partial) = if matches!(token, "~" | "~/" | "." | "./") || token.ends_with('/') {
        (expanded, String::new())
    } else {
        let p = expanded
            .parent()
            .filter(|par| !par.as_os_str().is_empty())
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("/"));
        let b = expanded
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("")
            .to_string();
        (p, b)
    };
    let low = partial.to_lowercase();

    let Ok(rd) = fs::read_dir(&parent) else {
        return Vec::new();
    };
    let mut suggestions: Vec<String> = Vec::new();
    for entry in rd.flatten() {
        let Some(child) = entry.file_name().to_str().map(|s| s.to_string()) else {
            continue;
        };
        if child.starts_with('.') && !low.starts_with('.') {
            continue;
        }
        if !child.to_lowercase().starts_with(&low) {
            continue;
        }
        let abs_path = parent.join(&child);
        let is_dir = abs_path.is_dir();
        let label = if token.starts_with('~') {
            match abs_path.strip_prefix(&home) {
                Ok(rel) if rel.as_os_str().is_empty() => "~".to_string(),
                Ok(rel) => format!("~/{}", rel.to_string_lossy()),
                Err(_) => abs_path.to_string_lossy().into_owned(),
            }
        } else if token.starts_with('.') {
            match abs_path.strip_prefix(&cwd) {
                Ok(rel) if rel.as_os_str().is_empty() => ".".to_string(),
                Ok(rel) => format!("./{}", rel.to_string_lossy()),
                Err(_) => abs_path.to_string_lossy().into_owned(),
            }
        } else {
            abs_path.to_string_lossy().into_owned()
        };
        suggestions.push(if is_dir { format!("{}/", label) } else { label });
    }
    suggestions.sort_by(|a, b| {
        (!a.ends_with('/'))
            .cmp(&!b.ends_with('/'))
            .then_with(|| a.to_lowercase().cmp(&b.to_lowercase()))
    });
    suggestions.into_iter().map(|t| (t, "path")).collect()
}

fn complete(query: &str, limit: usize) -> Json {
    if query.is_empty() {
        let mut root = BTreeMap::new();
        root.insert("token".into(), Json::Str(String::new()));
        root.insert("start".into(), Json::Int(0));
        root.insert("end".into(), Json::Int(0));
        root.insert("prefix".into(), Json::Str(String::new()));
        root.insert("suggestions".into(), Json::Array(Vec::new()));
        return Json::Object(root);
    }

    // Find start of final non-whitespace token after whitespace (if any), matching `\s+(\S*)$`
    let (mut start_byte, mut token) = match query.rfind(|c: char| c.is_whitespace()) {
        Some(ws_idx) => {
            let ch_len = query[ws_idx..].chars().next().map(|c| c.len_utf8()).unwrap_or(1);
            let s = ws_idx + ch_len;
            (s, &query[s..])
        }
        None => (0, query),
    };

    let mut prefix = "";
    if let Some(rest) = token.strip_prefix('$') {
        prefix = "$";
        start_byte += 1;
        token = rest;
    }

    // Use UTF-16 code-unit offsets so JS string slicing matches QML exactly.
    let start_utf16 = query[..start_byte].encode_utf16().count() as i64;
    let end_utf16 = query.encode_utf16().count() as i64;

    let raw_suggestions = if token.is_empty() {
        Vec::new()
    } else if token.starts_with('/')
        || token.starts_with('~')
        || token.starts_with('.')
        || token.contains('/')
    {
        complete_paths(token)
    } else {
        complete_commands(token)
    };

    let decorated: Vec<Json> = raw_suggestions
        .into_iter()
        .take(limit)
        .map(|(text, kind)| {
            let mut obj = BTreeMap::new();
            obj.insert("text".into(), Json::Str(text.clone()));
            obj.insert("display".into(), Json::Str(text));
            obj.insert("kind".into(), Json::Str(kind.to_string()));
            obj.insert("start".into(), Json::Int(start_utf16));
            obj.insert("end".into(), Json::Int(end_utf16));
            obj.insert("prefix".into(), Json::Str(prefix.to_string()));
            Json::Object(obj)
        })
        .collect();

    let mut root = BTreeMap::new();
    root.insert("token".into(), Json::Str(token.to_string()));
    root.insert("start".into(), Json::Int(start_utf16));
    root.insert("end".into(), Json::Int(end_utf16));
    root.insert("prefix".into(), Json::Str(prefix.to_string()));
    root.insert("suggestions".into(), Json::Array(decorated));
    Json::Object(root)
}

fn classify_clipboard(raw_json: &str) -> Json {
    let texts: Vec<String> = json::parse(raw_json)
        .ok()
        .and_then(|v| {
            v.as_array().map(|arr| {
                arr.iter()
                    .filter_map(|x| x.as_str().map(|s| s.to_string()))
                    .collect()
            })
        })
        .unwrap_or_default();

    let mut out = BTreeMap::new();
    for raw in texts {
        let text = raw.trim();
        let mut entry = BTreeMap::new();
        if text.is_empty()
            || text.chars().count() > 300
            || text.contains('\n')
            || text.contains('\r')
        {
            entry.insert("kind".into(), Json::Str(String::new()));
            out.insert(raw, Json::Object(entry));
            continue;
        }

        let path_syntax = text.starts_with('/')
            || text.starts_with('~')
            || text.starts_with("./")
            || text.starts_with("../")
            || (text.contains('/') && !text.chars().any(|c| c.is_whitespace()));
        let expanded = sys::expand_tilde(text);
        if path_syntax && expanded.exists() {
            entry.insert("kind".into(), Json::Str("path".into()));
            entry.insert("isDir".into(), Json::Bool(expanded.is_dir()));
            out.insert(raw, Json::Object(entry));
            continue;
        }

        let head = text.split_whitespace().next().unwrap_or("");
        let kind = if !head.is_empty() && sys::which(head).is_some() {
            "command"
        } else {
            ""
        };
        entry.insert("kind".into(), Json::Str(kind.into()));
        out.insert(raw, Json::Object(entry));
    }
    Json::Object(out)
}

pub fn run(args: &[String]) -> i32 {
    if args.is_empty() {
        println!("[]");
        return 0;
    }
    let cmd = args[0].as_str();
    let arg = args.get(1).map(|s| s.as_str()).unwrap_or("");
    let arg2 = args.get(2).map(|s| s.as_str()).unwrap_or("");
    let arg3 = args.get(3).map(|s| s.as_str()).unwrap_or("");

    let result = match cmd {
        "complete" => complete(arg, 5),
        "file-search" => search_files(arg),
        "media-search" => media_search(arg, arg2, arg3),
        "clipboard-classify" => classify_clipboard(arg),
        other => {
            eprintln!("qscrow-core menu: unsupported command '{}'", other);
            return 2;
        }
    };
    println!("{}", result.to_string_compact());
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn complete_empty_and_prefix() {
        let res = complete("", 5);
        assert_eq!(res.get("token").and_then(|v| v.as_str()), Some(""));
        let res2 = complete("$sh", 5);
        assert_eq!(res2.get("prefix").and_then(|v| v.as_str()), Some("$"));
        assert_eq!(res2.get("start").and_then(|v| v.as_i64()), Some(1));
    }
}
