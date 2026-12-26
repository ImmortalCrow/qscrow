use crate::json::Json;
use crate::sys;
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};
use std::env;
use std::fs;
use std::io::{self, BufRead};
use std::path::{Path, PathBuf};

const WANTED_SIZE: i32 = 64;
const EXTENSIONS: &[&str] = &["svg", "png", "xpm"];

#[derive(Clone, Debug)]
struct DirEntry {
    root: PathBuf,
    dir: String,
    size: i32,
    kind: String,
    min: i32,
    max: i32,
    threshold: i32,
    scale: i32,
}

fn data_dirs() -> Vec<PathBuf> {
    let home = sys::home_dir();
    let data_home = env::var_os("XDG_DATA_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| home.join(".local/share"));
    let extra = env::var("XDG_DATA_DIRS").unwrap_or_else(|_| "/usr/local/share:/usr/share".into());

    let mut dirs = Vec::new();
    let mut seen = HashSet::new();
    let mut push_unique = |p: PathBuf| {
        let norm = PathBuf::from(sys::normpath(&p.to_string_lossy()));
        if seen.insert(norm.clone()) {
            dirs.push(norm);
        }
    };
    push_unique(home.join(".icons"));
    push_unique(data_home.join("icons"));
    for d in extra.split(':') {
        if !d.is_empty() {
            push_unique(PathBuf::from(d).join("icons"));
        }
    }
    dirs
}

fn find_theme_roots(theme: &str, dirs: &[PathBuf]) -> Vec<PathBuf> {
    dirs.iter()
        .map(|d| d.join(theme))
        .filter(|root| root.join("index.theme").is_file())
        .collect()
}

fn parse_ini(content: &str) -> HashMap<String, HashMap<String, String>> {
    let mut sections: HashMap<String, HashMap<String, String>> = HashMap::new();
    let mut current: Option<String> = None;
    for raw_line in content.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with(';') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') && line.len() >= 2 {
            let name = line[1..line.len() - 1].to_string();
            sections.entry(name.clone()).or_default();
            current = Some(name);
            continue;
        }
        if let (Some(ref sec), Some(eq)) = (&current, line.find('=')) {
            let k = line[..eq].trim().to_string();
            let v = line[eq + 1..].trim().to_string();
            sections.entry(sec.clone()).or_default().insert(k, v);
        }
    }
    sections
}

fn load_theme(theme: &str, dirs: &[PathBuf]) -> (Vec<DirEntry>, Vec<String>) {
    let roots = find_theme_roots(theme, dirs);
    let mut entries = Vec::new();
    let mut inherits = Vec::new();

    for root in roots {
        let Ok(content) = fs::read_to_string(root.join("index.theme")) else {
            continue;
        };
        let ini = parse_ini(&content);
        let Some(main_sec) = ini.get("Icon Theme") else {
            continue;
        };
        if let Some(inh) = main_sec.get("Inherits") {
            for t in inh.split(',') {
                let t = t.trim();
                if !t.is_empty() {
                    inherits.push(t.to_string());
                }
            }
        }
        let mut dir_names: Vec<&str> = Vec::new();
        if let Some(d) = main_sec.get("Directories") {
            dir_names.extend(d.split(',').filter(|s| !s.is_empty()));
        }
        if let Some(d) = main_sec.get("ScaledDirectories") {
            dir_names.extend(d.split(',').filter(|s| !s.is_empty()));
        }
        for directory in dir_names {
            let Some(info) = ini.get(directory) else {
                continue;
            };
            let size = info
                .get("Size")
                .and_then(|s| s.parse::<i32>().ok())
                .unwrap_or(0);
            let kind = info
                .get("Type")
                .cloned()
                .unwrap_or_else(|| "Threshold".to_string());
            let min = info
                .get("MinSize")
                .and_then(|s| s.parse::<i32>().ok())
                .unwrap_or(size);
            let max = info
                .get("MaxSize")
                .and_then(|s| s.parse::<i32>().ok())
                .unwrap_or(size);
            let threshold = info
                .get("Threshold")
                .and_then(|s| s.parse::<i32>().ok())
                .unwrap_or(2);
            let scale = info
                .get("Scale")
                .and_then(|s| s.parse::<i32>().ok())
                .unwrap_or(1);

            entries.push(DirEntry {
                root: root.clone(),
                dir: directory.to_string(),
                size,
                kind,
                min,
                max,
                threshold,
                scale,
            });
        }
    }
    (entries, inherits)
}

fn distance(entry: &DirEntry) -> i32 {
    if entry.kind == "Scalable" {
        if entry.min <= WANTED_SIZE && WANTED_SIZE <= entry.max {
            0
        } else {
            (entry.min - WANTED_SIZE)
                .abs()
                .min((entry.max - WANTED_SIZE).abs())
        }
    } else if entry.kind == "Fixed" {
        (entry.size - WANTED_SIZE).abs()
    } else {
        let low = entry.size - entry.threshold;
        let high = entry.size + entry.threshold;
        if low <= WANTED_SIZE && WANTED_SIZE <= high {
            0
        } else {
            (low - WANTED_SIZE).abs().min((high - WANTED_SIZE).abs())
        }
    }
}

struct ScoredDir {
    non_unit_scale: bool,
    dist: i32,
    dir_path: PathBuf,
}

struct ThemeCache {
    /// Existing theme directories sorted stably by (scale != 1, distance)
    dirs: Vec<ScoredDir>,
}

impl ThemeCache {
    fn build(entries: Vec<DirEntry>) -> Self {
        let mut seen_paths: HashSet<PathBuf> = HashSet::new();
        let mut dirs: Vec<ScoredDir> = Vec::new();
        for entry in entries {
            let dir_path = entry.root.join(&entry.dir);
            if !seen_paths.insert(dir_path.clone()) {
                continue;
            }
            if !dir_path.is_dir() {
                continue;
            }
            let dist = distance(&entry);
            let non_unit_scale = entry.scale != 1;
            dirs.push(ScoredDir {
                non_unit_scale,
                dist,
                dir_path,
            });
        }
        dirs.sort_by_key(|d| (d.non_unit_scale, d.dist));
        Self { dirs }
    }

    fn lookup(&self, name: &str) -> Option<PathBuf> {
        let mut best: Option<((bool, i32, usize), PathBuf)> = None;
        for d in &self.dirs {
            if let Some(((bs, bd, bext), _)) = &best {
                if (d.non_unit_scale, d.dist) > (*bs, *bd) {
                    break;
                }
                if *bext == 0 {
                    break;
                }
            }
            for (ext_idx, ext) in EXTENSIONS.iter().enumerate() {
                if let Some(((bs, bd, bext), _)) = &best {
                    if (d.non_unit_scale, d.dist, ext_idx) >= (*bs, *bd, *bext) {
                        break;
                    }
                }
                let path = d.dir_path.join(format!("{}.{}", name, ext));
                if path.is_file() {
                    let score = (d.non_unit_scale, d.dist, ext_idx);
                    if best.as_ref().map_or(true, |(bs, _)| score < *bs) {
                        best = Some((score, path));
                    }
                    break;
                }
            }
        }
        best.map(|(_, p)| p)
    }
}

fn theme_chain(theme: &str, dirs: &[PathBuf]) -> Vec<ThemeCache> {
    let mut chain_names: Vec<String> = Vec::new();
    let mut loaded_map: HashMap<String, Vec<DirEntry>> = HashMap::new();
    let mut seen: HashSet<String> = HashSet::new();
    let mut pending: VecDeque<String> = VecDeque::new();
    pending.push_back(theme.to_string());

    while let Some(current) = pending.pop_front() {
        if !seen.insert(current.clone()) {
            continue;
        }
        let (entries, inherits) = load_theme(&current, dirs);
        chain_names.push(current.clone());
        loaded_map.insert(current, entries);
        // Prepend inherits in order (matching `pending = load_theme(current)[1] + pending`)
        for inh in inherits.into_iter().rev() {
            pending.push_front(inh);
        }
    }

    if !seen.contains("hicolor") {
        let (entries, _) = load_theme("hicolor", dirs);
        chain_names.push("hicolor".to_string());
        loaded_map.insert("hicolor".to_string(), entries);
    }

    chain_names
        .into_iter()
        .map(|name| {
            let entries = loaded_map.remove(&name).unwrap_or_default();
            ThemeCache::build(entries)
        })
        .collect()
}

fn name_candidates(name: &str) -> Vec<String> {
    let mut out = vec![name.to_string()];
    let mut parts: Vec<&str> = name.split('-').collect();
    while parts.len() > 1 {
        parts.pop();
        out.push(parts.join("-"));
    }
    out
}

pub fn run(args: &[String]) -> i32 {
    let Some(theme) = args.first() else {
        println!("{{}}");
        return 0;
    };
    let names: Vec<String> = if args.len() > 1 {
        args[1..].to_vec()
    } else {
        io::stdin()
            .lock()
            .lines()
            .map_while(Result::ok)
            .map(|l| l.trim().to_string())
            .filter(|l| !l.is_empty())
            .collect()
    };

    let dirs = data_dirs();
    let chain = theme_chain(theme, &dirs);

    let mut result = BTreeMap::new();
    for name in names {
        let mut found = String::new();
        let p = Path::new(&name);
        if p.is_absolute() && p.is_file() {
            found = name.clone();
        } else {
            'outer: for candidate in name_candidates(&name) {
                for tc in &chain {
                    if let Some(hit) = tc.lookup(&candidate) {
                        found = hit.to_string_lossy().into_owned();
                        break 'outer;
                    }
                }
            }
            if found.is_empty() {
                for ext in EXTENSIONS {
                    let pix = PathBuf::from(format!("/usr/share/pixmaps/{}.{}", name, ext));
                    if pix.is_file() {
                        found = pix.to_string_lossy().into_owned();
                        break;
                    }
                }
            }
        }
        result.insert(name, Json::Str(found));
    }

    print!("{}", Json::Object(result).to_string_compact());
    0
}
