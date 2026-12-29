#!/usr/bin/env python3
import argparse
import re
import os
import json
from typing import Dict, List, Optional, Tuple

HIDE_MARKERS = ["[hidden]", "# [hidden]"]

parser = argparse.ArgumentParser(description='Hyprland Lua keybind reader')
parser.add_argument('--path', type=str, default="$HOME/.config/hypr/hyprland/keybinds.lua")
args = parser.parse_args()

content_lines = []
reading_line = 0


class KeyBinding(dict):
    def __init__(self, mods, key, dispatcher, params, comment):
        self["mods"]       = mods
        self["key"]        = key
        self["dispatcher"] = dispatcher
        self["params"]     = params
        self["comment"]    = comment


class Section(dict):
    def __init__(self, children, keybinds, name):
        self["children"] = children
        self["keybinds"] = keybinds
        self["name"]     = name


def read_content(path: str) -> str:
    expanded = os.path.expanduser(os.path.expandvars(path))
    if not os.access(expanded, os.R_OK):
        return "error"
    with open(expanded, "r") as f:
        return f.read()


def paren_delta(line: str) -> int:
    """Count net '(' - ')' outside single/double-quoted Lua strings and '--' comments."""
    depth = 0
    in_quote = None
    i = 0
    n = len(line)
    while i < n:
        ch = line[i]
        if in_quote:
            if ch == '\\' and i + 1 < n:
                i += 2
                continue
            if ch == in_quote:
                in_quote = None
        else:
            if ch == '-' and i + 1 < n and line[i + 1] == '-':
                break
            if ch in ('"', "'"):
                in_quote = ch
            elif ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
        i += 1
    return depth


def parse_key_string(key_str: str) -> Tuple[List[str], str]:
    """Parse 'SUPER + SHIFT + Q' into (['SUPER', 'SHIFT'], 'Q') with normalized mod names."""
    mod_aliases = {
        "SUPER": "SUPER",
        "SHIFT": "SHIFT",
        "CTRL": "CTRL",
        "CONTROL": "CTRL",
        "ALT": "ALT",
        "META": "META",
        "SUPER_L": "SUPER_L",
        "SUPER_R": "SUPER_R",
    }
    parts = [p.strip() for p in re.split(r'\s*[+,]\s*', key_str) if p.strip()]
    mods, key = [], ""
    for p in parts:
        upper = p.upper()
        if upper in mod_aliases:
            norm = mod_aliases[upper]
            if norm not in mods:
                mods.append(norm)
        else:
            key = p
    # If both SUPER and SUPER_L/SUPER_R appear, collapse to just SUPER
    if "SUPER" in mods:
        mods = [m for m in mods if m not in ("SUPER_L", "SUPER_R")]
    elif "SUPER_L" in mods or "SUPER_R" in mods:
        mods = ["SUPER" if m in ("SUPER_L", "SUPER_R") else m for m in mods]
        mods = list(dict.fromkeys(mods))
    return mods, key


def autogenerate_comment(dispatcher: str, params: str = "") -> str:
    d = dispatcher.lower()
    if "exec_cmd" in d or "exec" in d:
        noise = [
            "qsIsAlive", "qsIpcCall", "qsScripts", "hyprScripts",
            "grimhyprctl", "mediaNextCommand", "ipc call", "qs -c", "..",
        ]
        if any(x in params for x in noise):
            return ""
        cleaned = params.strip().strip('"').strip("'")
        if not cleaned:
            return ""
        return "Execute: {}".format(cleaned[:60] + "..." if len(cleaned) > 60 else cleaned)
    return ""


def is_hidden(line: str) -> bool:
    for marker in HIDE_MARKERS:
        if marker in line:
            return True
    return False


def parse_lua_bind(line: str, override_comment: str = "") -> Optional[KeyBinding]:
    """
    Handles:
      hl.bind("SUPER + Q", hl.dsp.window.close(), {description = "Close"})
      hl.bind("SUPER + Q", function() ... end, {description = "..."})
    """
    if is_hidden(line):
        return None

    m = re.match(r'\s*hl\.bind\s*\(\s*["\']([^"\']+)["\']\s*,\s*(.*)', line, re.DOTALL)
    if not m:
        return None

    key_str = m.group(1).strip()
    rest    = m.group(2)

    # Skip dynamically interpolated keys from Lua loops (e.g. "SUPER + " .. arrowkey[i])
    # that don't have a static key string.
    if re.match(r'^\s*\.\.', rest) or key_str.endswith("+") or key_str.endswith("_"):
        return None
    if "code:" in key_str.lower():
        return None

    # Extract description from options table
    desc_match = re.search(r'description\s*=\s*["\']([^"\']+)["\']', rest)
    comment    = override_comment or (desc_match.group(1) if desc_match else "")

    if is_hidden(rest) or is_hidden(comment):
        return None

    # Extract dispatcher name
    disp_match = re.match(r'(hl\.dsp\.[a-zA-Z_.]+)', rest)
    if disp_match:
        dispatcher = disp_match.group(1)
        params_match = re.search(r'hl\.dsp\.[a-zA-Z_.]+\(([^)]*)\)', rest)
        params = params_match.group(1).strip() if params_match else ""
    elif rest.strip().startswith("function"):
        dispatcher = "function"
        params     = ""
    else:
        dispatcher = rest.split(",")[0].strip()
        params     = ""

    if not comment:
        comment = autogenerate_comment(dispatcher, params)

    if not comment:
        return None  # Skip binds with no useful description

    mods, key = parse_key_string(key_str)
    if not mods and not key:
        return None
    return KeyBinding(mods, key, dispatcher, params, comment)


def parse_comment_placeholder(rest: str) -> Optional[KeyBinding]:
    """
    Parse Hyprland-style cheatsheet comment placeholders like:
      bind = SUPER + ←/↑/→/↓,, -- Focus in direction
      bind = SUPER+ALT, Hash,, -- Send to workspace -- (1, 2, 3,...)
      binde = SUPER, ;/',, -- Adjust split ratio
    """
    if " -- " not in rest:
        return None
    left, comment_part = rest.split(" -- ", 1)
    comment_part = comment_part.strip()
    if not comment_part or is_hidden(comment_part):
        return None
    # Strip trailing secondary hint like "-- (1, 2, 3,...)" cleanly into comment
    comment_part = re.sub(r'\s*--\s*', ' ', comment_part).strip()

    left = re.sub(r'^bind[a-z]*\s*=\s*', '', left.strip(), flags=re.IGNORECASE)
    left = re.sub(r',+\s*$', '', left).strip()
    if not left:
        return None

    # Split on first comma if present (Hyprland format: "MODS, KEY"), else parse combined string
    if "," in left:
        mod_part, key_part = left.split(",", 1)
        mods, leftover = parse_key_string(mod_part)
        key = key_part.strip().rstrip(",").strip()
        if not key and leftover:
            key = leftover
    else:
        mods, key = parse_key_string(left)

    if not mods and not key:
        return None
    return KeyBinding(mods, key, "comment", "", comment_part)


def get_binds_recursive(current_content: Section, scope: int) -> Section:
    global content_lines, reading_line

    while reading_line < len(content_lines):
        line = content_lines[reading_line]

        # ── Skip hl.define_submap(...) blocks completely ─────────────
        # Submap-local keys (e.g. 54 qscrow-accent letter binds or VM submap)
        # are NOT global shortcuts and must not pollute the cheatsheet.
        if re.match(r'\s*hl\.define_submap\s*\(', line):
            depth = paren_delta(line)
            lookahead = reading_line + 1
            while depth > 0 and lookahead < len(content_lines):
                depth += paren_delta(content_lines[lookahead])
                lookahead += 1
            reading_line = lookahead
            continue

        # ── Section headings ──────────────────────────────────────────
        # --##! Title  (scope 2)
        # --###! Title (scope 3)
        heading_match = re.match(r'^(-+#+)!\s*(.*)', line)
        if heading_match:
            heading_scope = heading_match.group(1).count("#")
            section_name  = heading_match.group(2).strip()
            if heading_scope <= scope:
                reading_line -= 1
                return current_content
            reading_line += 1
            current_content["children"].append(
                get_binds_recursive(Section([], [], section_name), heading_scope)
            )
            reading_line += 1
            continue

        # ── Special comment bind: --#/# ... ──────────────────────────
        comment_bind_match = re.match(r'^--#/#\s*(.*)', line)
        if comment_bind_match:
            rest = comment_bind_match.group(1).strip()
            if rest.startswith("hl.bind"):
                comment_part = ""
                if " -- " in rest:
                    comment_part = rest.split(" -- ", 1)[1].strip()
                if not is_hidden(comment_part):
                    kb = parse_lua_bind(rest, override_comment=comment_part)
                    if kb:
                        current_content["keybinds"].append(kb)
            else:
                kb = parse_comment_placeholder(rest)
                if kb:
                    current_content["keybinds"].append(kb)
            reading_line += 1
            continue

        # ── Normal hl.bind(...) ───────────────────────────────────────
        if re.match(r'\s*hl\.bind\s*\(', line):
            full_line = line
            depth = paren_delta(line)
            lookahead = reading_line + 1
            while depth > 0 and lookahead < len(content_lines):
                next_line = content_lines[lookahead]
                full_line += " " + next_line.strip()
                depth += paren_delta(next_line)
                lookahead += 1

            if is_hidden(full_line):
                reading_line = lookahead
                continue

            kb = parse_lua_bind(full_line)
            if kb:
                current_content["keybinds"].append(kb)
            reading_line = lookahead
            continue

        reading_line += 1

    return current_content


def parse_file(path: str) -> Section:
    global content_lines, reading_line
    raw = read_content(path)
    if raw == "error":
        return Section([], [], "error")
    content_lines = raw.splitlines()
    reading_line  = 0
    return get_binds_recursive(Section([], [], ""), 0)


def parse_keys(path: str) -> Section:
    expanded = os.path.expanduser(os.path.expandvars(path))

    if os.path.isdir(expanded):
        merged = Section([], [], "")
        for root_dir, _dirs, files in os.walk(expanded):
            for fname in sorted(files):
                if not fname.endswith(".lua"):
                    continue
                section = parse_file(os.path.join(root_dir, fname))
                if section["name"] == "error":
                    continue
                merged["children"].extend(section["children"])
                merged["keybinds"].extend(section["keybinds"])
        return merged

    return parse_file(path)


if __name__ == "__main__":
    result = parse_keys(args.path)
    print(json.dumps(result))
