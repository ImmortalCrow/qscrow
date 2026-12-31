#!/usr/bin/env python3
import argparse
import os
import re
import tempfile

BOOL_KEYS = {
    "decoration:blur:enabled",
    "decoration:shadow:enabled",
    "decoration:dim_inactive",
    "animations:enabled",
    "general:resize_on_border",
    "general:allow_tearing",
    "input:numlock_by_default",
    "input:force_no_accel",
    "input:left_handed",
    "input:touchpad:natural_scroll",
    "input:touchpad:disable_while_typing",
    "input:touchpad:clickfinger_behavior",
    "input:touchpad:tap_to_click",
    "input:touchpad:tap_and_drag",
    "input:touchpad:middle_button_emulation",
    "misc:focus_on_activate",
    "misc:disable_hyprland_logo",
    "misc:disable_splash_rendering",
    "misc:mouse_move_enables_dpms",
    "misc:key_press_enables_dpms",
    "misc:animate_manual_resizes",
    "misc:enable_swallow",
    "misc:middle_click_paste",
    "misc:close_special_on_empty",
    "cursor:hide_on_key_press",
    "dwindle:preserve_split",
    "dwindle:smart_split",
    "xwayland:force_zero_scaling",
    "binds:workspace_back_and_forth",
    "binds:allow_workspace_cycles",
    "group:auto_group",
}

ANIM_PRESETS = {
    "fast": """\
hl.curve("pc_wobble", { type = "bezier", points = { {0.15, 1.15}, {0.35, 1.0}  } })
hl.curve("pc_decel",  { type = "bezier", points = { {0.05, 0.9},  {0.1,  1.05} } })
hl.curve("pc_accel",  { type = "bezier", points = { {0.3,  0},    {0.8,  0.15} } })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = 5, bezier = "pc_wobble", style = "slide"     })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 5, bezier = "pc_accel",  style = "slide"     })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 5, bezier = "pc_decel",  style = "slide"     })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 4, bezier = "pc_decel"                       })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 4, bezier = "pc_accel"                       })
hl.animation({ leaf = "layersIn",            enabled = true, speed = 4, bezier = "pc_decel",  style = "slide"     })
hl.animation({ leaf = "layersOut",           enabled = true, speed = 4, bezier = "pc_accel",  style = "slide"     })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 6, bezier = "pc_decel",  style = "slide"     })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 2, bezier = "pc_wobble", style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 2, bezier = "pc_accel",  style = "slidevert" })
""",
    "normal": """\
hl.curve("emphasizedDecel", { type = "bezier", points = { {0.05, 0.7},  {0.1,  1}    } })
hl.curve("emphasizedAccel", { type = "bezier", points = { {0.3,  0},    {0.8,  0.15} } })
hl.curve("menu_decel",      { type = "bezier", points = { {0.1,  1},    {0,    1}    } })
hl.curve("menu_accel",      { type = "bezier", points = { {0.52, 0.03}, {0.72, 0.08} } })
hl.curve("stall",           { type = "bezier", points = { {1,    -0.1}, {0.7,  0.85} } })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = 3,   bezier = "emphasizedDecel", style = "popin 80%" })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 2,   bezier = "emphasizedDecel", style = "popin 90%" })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 3,   bezier = "emphasizedDecel", style = "slide"     })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 3,   bezier = "emphasizedDecel"  })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 2,   bezier = "emphasizedDecel"  })
hl.animation({ leaf = "border",              enabled = true, speed = 10,  bezier = "emphasizedDecel"  })
hl.animation({ leaf = "layersIn",            enabled = true, speed = 2.7, bezier = "emphasizedDecel", style = "popin 93%" })
hl.animation({ leaf = "layersOut",           enabled = true, speed = 2.4, bezier = "menu_accel",      style = "popin 94%" })
hl.animation({ leaf = "fadeLayersIn",        enabled = true, speed = 0.5, bezier = "menu_decel"       })
hl.animation({ leaf = "fadeLayersOut",       enabled = true, speed = 2.7, bezier = "stall"            })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 7,   bezier = "menu_decel",      style = "slide"     })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 2.8, bezier = "emphasizedDecel", style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 1.2, bezier = "emphasizedAccel", style = "slidevert" })
""",
    "niri": """\
hl.curve("niri_wobble", { type = "bezier", points = { {0.15, 1.15}, {0.35, 1.0}  } })
hl.curve("niri_decel",  { type = "bezier", points = { {0.05, 0.9},  {0.1,  1.05} } })
hl.curve("niri_accel",  { type = "bezier", points = { {0.3,  0},    {0.8,  0.15} } })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = 5, bezier = "niri_wobble", style = "slide"     })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 5, bezier = "niri_accel",  style = "slide"     })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 5, bezier = "niri_decel",  style = "slide"     })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 4, bezier = "niri_decel"                       })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 4, bezier = "niri_accel"                       })
hl.animation({ leaf = "layersIn",            enabled = true, speed = 4, bezier = "niri_decel",  style = "slide"     })
hl.animation({ leaf = "layersOut",           enabled = true, speed = 4, bezier = "niri_accel",  style = "slide"     })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 6, bezier = "niri_decel",  style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 4, bezier = "niri_wobble", style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 4, bezier = "niri_accel",  style = "slidevert" })
""",
    "ml4w_fast": """\
-- Inspired by JaKooLit / ML4W Fast preset
hl.curve("ml4w_linear", { type = "bezier", points = { {0.0,  0.0},  {1.0,  1.0}  } })
hl.curve("ml4w_snappy", { type = "bezier", points = { {0.05, 0.9},  {0.1,  1.02} } })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = 3,   bezier = "ml4w_snappy", style = "popin 85%" })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 2.5, bezier = "ml4w_snappy", style = "popin 85%" })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 3,   bezier = "ml4w_snappy", style = "slide"     })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 3,   bezier = "ml4w_linear"                        })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 2.5, bezier = "ml4w_linear"                        })
hl.animation({ leaf = "border",              enabled = true, speed = 5,   bezier = "ml4w_linear"                        })
hl.animation({ leaf = "layersIn",            enabled = true, speed = 2.5, bezier = "ml4w_snappy", style = "fade"      })
hl.animation({ leaf = "layersOut",           enabled = true, speed = 2,   bezier = "ml4w_snappy", style = "fade"      })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 4,   bezier = "ml4w_snappy", style = "slide"     })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 3,   bezier = "ml4w_snappy", style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 2.5, bezier = "ml4w_snappy", style = "slidevert" })
""",
    "hyde_optimized": """\
-- Inspired by JaKooLit / HyDE Optimized preset
hl.curve("hyde_wind",    { type = "bezier", points = { {0.05, 0.9},  {0.1,  1.05} } })
hl.curve("hyde_winIn",   { type = "bezier", points = { {0.1,  1.1},  {0.1,  1.1}  } })
hl.curve("hyde_winOut",  { type = "bezier", points = { {0.3, -0.3},  {0.0,  1.0}  } })
hl.curve("hyde_linear",  { type = "bezier", points = { {1.0,  1.0},  {1.0,  1.0}  } })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = 5, bezier = "hyde_winIn",  style = "slide"     })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 4, bezier = "hyde_winOut", style = "slide"     })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 5, bezier = "hyde_wind",   style = "slide"     })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 4, bezier = "hyde_wind"                        })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 4, bezier = "hyde_winOut"                      })
hl.animation({ leaf = "border",              enabled = true, speed = 8, bezier = "hyde_linear"                      })
hl.animation({ leaf = "layersIn",            enabled = true, speed = 4, bezier = "hyde_winIn",  style = "popin 88%" })
hl.animation({ leaf = "layersOut",           enabled = true, speed = 3, bezier = "hyde_winOut", style = "popin 92%" })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 5, bezier = "hyde_wind",   style = "slide"     })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 4, bezier = "hyde_winIn",  style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 4, bezier = "hyde_winOut", style = "slidevert" })
""",
    "snappy_dynamic": """\
-- Inspired by JaKooLit Dynamic & Snappy preset
hl.curve("dyn_overshoot", { type = "bezier", points = { {0.05, 0.9},  {0.1,  1.1}  } })
hl.curve("dyn_smoothIn",  { type = "bezier", points = { {0.25, 1.0},  {0.5,  1.0}  } })
hl.curve("dyn_smoothOut", { type = "bezier", points = { {0.36, 0.0},  {0.66, -0.56} } })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = 4.5, bezier = "dyn_overshoot", style = "popin 75%" })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 3.5, bezier = "dyn_smoothOut", style = "popin 80%" })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 4.5, bezier = "dyn_overshoot", style = "slide"     })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 3.5, bezier = "dyn_smoothIn"                         })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 3,   bezier = "dyn_smoothOut"                        })
hl.animation({ leaf = "border",              enabled = true, speed = 6,   bezier = "dyn_smoothIn"                         })
hl.animation({ leaf = "layersIn",            enabled = true, speed = 3.5, bezier = "dyn_overshoot", style = "slide"     })
hl.animation({ leaf = "layersOut",           enabled = true, speed = 3,   bezier = "dyn_smoothOut", style = "slide"     })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 5,   bezier = "dyn_overshoot", style = "slidefade 20%" })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 3.5, bezier = "dyn_overshoot", style = "slidevert" })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 3,   bezier = "dyn_smoothOut", style = "slidevert" })
""",
    "minimal": """\
-- Minimal / Ultra-crisp low-motion preset
hl.curve("min_ease", { type = "bezier", points = { {0.2, 0.0}, {0.0, 1.0} } })
hl.animation({ leaf = "windowsIn",           enabled = true, speed = 1.8, bezier = "min_ease", style = "popin 96%" })
hl.animation({ leaf = "windowsOut",          enabled = true, speed = 1.5, bezier = "min_ease", style = "popin 96%" })
hl.animation({ leaf = "windowsMove",         enabled = true, speed = 2,   bezier = "min_ease", style = "slide"     })
hl.animation({ leaf = "fadeIn",              enabled = true, speed = 1.8, bezier = "min_ease"                       })
hl.animation({ leaf = "fadeOut",             enabled = true, speed = 1.5, bezier = "min_ease"                       })
hl.animation({ leaf = "border",              enabled = true, speed = 3,   bezier = "min_ease"                       })
hl.animation({ leaf = "layersIn",            enabled = true, speed = 1.5, bezier = "min_ease", style = "fade"      })
hl.animation({ leaf = "layersOut",           enabled = true, speed = 1.5, bezier = "min_ease", style = "fade"      })
hl.animation({ leaf = "workspaces",          enabled = true, speed = 2.2, bezier = "min_ease", style = "fade"      })
hl.animation({ leaf = "specialWorkspaceIn",  enabled = true, speed = 2,   bezier = "min_ease", style = "fade"      })
hl.animation({ leaf = "specialWorkspaceOut", enabled = true, speed = 1.8, bezier = "min_ease", style = "fade"      })
""",
}


def escape_lua_string(value):
    return (
        str(value)
        .replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
    )


def to_lua_value(key, value):
    norm_key = key.replace("-", "_")
    if norm_key in BOOL_KEYS:
        return "false" if str(value).lower() in ("0", "false") else "true"
    try:
        return str(int(value))
    except ValueError:
        pass
    try:
        return str(float(value))
    except ValueError:
        pass
    return f'"{escape_lua_string(value)}"'


def to_lua_line(key, value):
    parts = key.replace("-", "_").replace(":", ".").split(".")
    val = to_lua_value(key, value)
    inner = f"{{ {parts[-1]} = {val} }}"
    for part in reversed(parts[:-1]):
        inner = f"{{ {part} = {inner} }}"
    return f"hl.config({inner})\n"


def make_marker(key):
    parts = key.replace("-", "_").replace(":", ".").split(".")

    fragment = " = { ".join(parts[:-1])
    if fragment:
        fragment += " = { " + parts[-1] + " ="
    else:
        fragment = parts[-1] + " ="
    return fragment


def write_atomic(path, content):
    try:
        with open(path, "r") as existing:
            if existing.read() == content:
                return False
    except FileNotFoundError:
        pass
    dir_name = os.path.dirname(os.path.abspath(path))
    os.makedirs(dir_name, exist_ok=True)
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", dir=dir_name, delete=False) as f:
            f.write(content)
            tmp_path = f.name
        if os.path.exists(path):
            os.chmod(tmp_path, os.stat(path).st_mode)
        os.replace(tmp_path, path)
        return True
    except Exception as e:
        if tmp_path and os.path.exists(tmp_path):
            os.remove(tmp_path)
        raise e


def edit_lua(file_path, set_pairs, reset_keys):
    try:
        with open(file_path) as f:
            lines = f.readlines()
    except FileNotFoundError:
        lines = []

    set_dict   = dict(set_pairs)
    reset_set  = set(reset_keys)
    all_keys   = list(set_dict) + list(reset_set)
    markers    = {k: make_marker(k) for k in all_keys}

    new_lines  = []
    found_keys = set()

    for line in lines:
        matched = None
        for k in all_keys:
            if markers[k] in line:
                matched = k
                break
        if matched is None:
            new_lines.append(line)
        elif matched in reset_set:
            print(f"Removed: {matched}")
        else:
            new_lines.append(to_lua_line(matched, set_dict[matched]))
            found_keys.add(matched)
            print(f"Updated: {to_lua_line(matched, set_dict[matched]).strip()}")

    for k, v in set_dict.items():
        if k not in found_keys:
            new_lines.append(to_lua_line(k, v))
            print(f"Added:   {to_lua_line(k, v).strip()}")

    write_atomic(file_path, "".join(new_lines))


WINDOW_SWITCHER_START = "-- >>> qscrow windowSwitcher binds"
WINDOW_SWITCHER_END = "-- <<< qscrow windowSwitcher binds"
WINDOW_SWITCHER_BLOCK = f"""{WINDOW_SWITCHER_START}
--##! Window
hl.bind("ALT + Tab", hl.dsp.global("quickshell:windowSwitcherNext"), {{ description = "Window: Switch next" }})
hl.bind("ALT + SHIFT + Tab", hl.dsp.global("quickshell:windowSwitcherPrev"), {{ description = "Window: Switch previous" }})
hl.bind("ALT + Q", hl.dsp.global("quickshell:windowSwitcherQuickToggle"), {{ description = "Window: Swap 2 recent windows" }})
hl.bind("CTRL + ALT + Tab", hl.dsp.global("quickshell:windowSwitcherLock"), {{ description = "Window: Pin window switcher" }})
hl.bind("Alt_L", hl.dsp.global("quickshell:windowSwitcherAlt"), {{ ignore_mods = true, transparent = true, non_consuming = true }}) -- [hidden]
hl.bind("Alt_R", hl.dsp.global("quickshell:windowSwitcherAlt"), {{ ignore_mods = true, transparent = true, non_consuming = true }}) -- [hidden]
hl.bind("Alt_L", hl.dsp.global("quickshell:windowSwitcherAlt"), {{ ignore_mods = true, transparent = true, non_consuming = true, release = true }}) -- [hidden]
hl.bind("Alt_R", hl.dsp.global("quickshell:windowSwitcherAlt"), {{ ignore_mods = true, transparent = true, non_consuming = true, release = true }}) -- [hidden]
{WINDOW_SWITCHER_END}
"""

UTILITY_BINDS_START = "-- >>> qscrow utility binds"
UTILITY_BINDS_END = "-- <<< qscrow utility binds"
_SMART_MEDIA_SH = "$HOME/.config/quickshell/${qsConfig:-qscrow}/scripts/media/smart-media-key.sh"
UTILITY_BINDS_BLOCK = f"""{UTILITY_BINDS_START}
--##! Shell
if hl.unbind then
    hl.unbind("CTRL + SUPER + R")
    hl.unbind("SUPER + ALT + R")
end
hl.bind("SUPER + ALT + BracketRight", hl.dsp.exec_cmd("$HOME/.config/quickshell/${{qsConfig:-qscrow}}/scripts/restart-qscrow.sh"), {{ description = "Shell: Restart widgets" }})
--##! Utilities
if hl.unbind then hl.unbind("SUPER + SHIFT + S") end
hl.bind("SUPER + SHIFT + S", hl.dsp.global("quickshell:regionScreenshot"), {{ description = "Utilities: Screen snip" }})
hl.bind("SUPER + SHIFT + V", hl.dsp.global("quickshell:advancedPaste"), {{ description = "Utilities: Advanced Paste" }})
hl.bind("SUPER + SHIFT + F", hl.dsp.global("quickshell:dropShelfToggle"), {{ description = "Utilities: Toggle DropShelf" }})
hl.bind("SUPER + SHIFT + U", hl.dsp.global("quickshell:screenRuler"), {{ description = "Utilities: Screen Ruler" }})
hl.bind("SUPER + ALT + U", hl.dsp.global("quickshell:findMouse"), {{ description = "Utilities: Find My Mouse" }})
hl.bind("SUPER + grave", hl.dsp.global("quickshell:dropdownTerminalToggle"), {{ description = "Utilities: Dropdown Terminal" }})
hl.bind("SUPER + ALT + T", hl.dsp.global("quickshell:remindersToggle"), {{ description = "Utilities: Quick Reminders" }})
hl.bind("SUPER + SHIFT + O", hl.dsp.global("quickshell:windowPopoutToggle"), {{ description = "Window: Pop-out sticky PiP" }})
hl.bind("SUPER + SHIFT + Return", hl.dsp.global("quickshell:terminalCwd"), {{ description = "App: Terminal in active directory" }})
hl.bind("SUPER + CTRL + D", hl.dsp.global("quickshell:dockToggle"), {{ description = "Shell: Toggle Dock visibility" }})
hl.bind("SUPER + ALT + D", hl.dsp.global("quickshell:dockTogglePin"), {{ description = "Shell: Toggle Dock pin / auto-hide" }})
hl.bind("SUPER + ALT + W", hl.dsp.global("quickshell:wallpaperNext"), {{ description = "Wallpaper: Next wallpaper" }})
hl.bind("SUPER + H", hl.dsp.global("quickshell:showDesktopPeek"), {{ description = "Window: Peek hidden desktop windows" }})
hl.bind("SUPER + ALT + H", hl.dsp.global("quickshell:showDesktopToggle"), {{ description = "Window: Show / restore desktop" }})
hl.bind("SUPER + SHIFT + Tab", hl.dsp.global("quickshell:stageManagerToggle"), {{ description = "Workspace: Toggle Stage Manager" }})
hl.bind("SUPER + ALT + P", hl.dsp.global("quickshell:peelOpen"), {{ description = "Utilities: Lite Peel (wallpaper / sticker)" }})
hl.bind("mouse:272", hl.dsp.global("quickshell:mouseClickRipple:left"), {{ non_consuming = true }}) -- [hidden]
hl.bind("mouse:273", hl.dsp.global("quickshell:mouseClickRipple:right"), {{ non_consuming = true }}) -- [hidden]
--##! Media
if hl.unbind then
    hl.unbind("XF86AudioPlay")
    hl.unbind("XF86AudioPause")
    hl.unbind("XF86AudioStop")
    hl.unbind("XF86AudioNext")
    hl.unbind("XF86AudioPrev")
    hl.unbind("SUPER + SHIFT + P")
    hl.unbind("SUPER + SHIFT + N")
    hl.unbind("SUPER + SHIFT + B")
    hl.unbind("SUPER + SHIFT + ALT + mouse:275")
    hl.unbind("SUPER + SHIFT + ALT + mouse:276")
end
hl.bind("SUPER + SHIFT + P", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris playPause || {_SMART_MEDIA_SH} play-pause"), {{ locked = true, description = "Media: Smart play/pause" }})
hl.bind("SUPER + SHIFT + N", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris next || {_SMART_MEDIA_SH} next"), {{ locked = true, description = "Media: Next track" }})
hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris previous || {_SMART_MEDIA_SH} previous"), {{ locked = true, description = "Media: Previous track" }})
hl.bind("SUPER + SHIFT + ALT + mouse:275", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris previous || {_SMART_MEDIA_SH} previous"))
hl.bind("SUPER + SHIFT + ALT + mouse:276", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris next || {_SMART_MEDIA_SH} next"))
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris playPause || {_SMART_MEDIA_SH} play-pause"), {{ locked = true }})
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris pause || {_SMART_MEDIA_SH} pause"), {{ locked = true }})
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris stop || {_SMART_MEDIA_SH} stop"), {{ locked = true }})
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris next || {_SMART_MEDIA_SH} next"), {{ locked = true }})
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call mpris previous || {_SMART_MEDIA_SH} previous"), {{ locked = true }})
{UTILITY_BINDS_END}
"""

LAYER_RULES_START = "-- >>> qscrow layer rules"
LAYER_RULES_END = "-- <<< qscrow layer rules"
LAYER_RULES_BLOCK = f"""{LAYER_RULES_START}
hl.layer_rule({{ match = {{ namespace = "quickshell:winterSnow" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:mouseClickRipple" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:findMouse" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:screenRuler" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:regionSelector" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:screenshotEditor" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:notificationBubble" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:accentPicker" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:advancedPaste" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:windowSwitcher" }}, blur = false }})
hl.layer_rule({{ match = {{ namespace = "quickshell:screensaver" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:accentSplash" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:reminders" }}, blur = false }})
hl.layer_rule({{ match = {{ namespace = "quickshell:stageManager" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:peel" }}, blur = false, no_anim = true }})
hl.layer_rule({{ match = {{ namespace = "quickshell:btPairing" }}, blur = false }})
hl.window_rule({{ match = {{ class = "^qscrow-dropdown-term$" }}, float = true }})
hl.window_rule({{ match = {{ class = "^qscrow-dropdown-term$" }}, center = true }})
hl.window_rule({{ match = {{ class = "^qscrow-dropdown-term$" }}, size = {{ "(monitor_w*0.64)", "(monitor_h*0.54)" }} }})
{LAYER_RULES_END}
"""

ACCENT_PICKER_START = "-- >>> qscrow accentPicker binds"
ACCENT_PICKER_END = "-- <<< qscrow accentPicker binds"
SAFE_CLOSE_START = "-- >>> qscrow safeClose binds"
SAFE_CLOSE_END = "-- <<< qscrow safeClose binds"
SAFE_CLOSE_BLOCK = f"""{SAFE_CLOSE_START}
--##! Window
if hl.unbind then hl.unbind("SUPER + Q") end
hl.bind("SUPER + Q", hl.dsp.global("quickshell:safeCloseWindow"), {{ description = "Window: Safe Close (protects background apps)" }})
{SAFE_CLOSE_END}
"""
_ACCENT_LETTERS = "abcdefghijklmnopqrstuvwxyz"
_ACCENT_DIGITS = "0123456789"
_ACCENT_BIND_LINES = "\n".join(
    [
        f'    hl.bind("{ch}", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent key {ch} 0"))\n'
        f'    hl.bind("SHIFT + {ch}", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent key {ch} 1"))'
        for ch in _ACCENT_LETTERS
    ] + [
        f'    hl.bind("{d}", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent key {d} 0"))'
        for d in _ACCENT_DIGITS
    ]
)
ACCENT_PICKER_BLOCK = f"""{ACCENT_PICKER_START}
--##! Utilities
hl.bind("SUPER + CTRL + A", function()
    hl.dispatch(hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent open"))
    hl.dispatch(hl.dsp.submap("qscrow-accent"))
end, {{ description = "Utilities: Quick Accent Picker" }})
hl.define_submap("qscrow-accent", function()
{_ACCENT_BIND_LINES}
    hl.bind("Left", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent prev"))
    hl.bind("Right", hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent next"))
    hl.bind("Return", function()
        hl.dispatch(hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent commit"))
        hl.dispatch(hl.dsp.submap("reset"))
    end)
    hl.bind("Space", function()
        hl.dispatch(hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent commit"))
        hl.dispatch(hl.dsp.submap("reset"))
    end)
    hl.bind("SUPER + CTRL + A", function()
        hl.dispatch(hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent cancel"))
        hl.dispatch(hl.dsp.submap("reset"))
    end)
    hl.bind("Escape", function()
        hl.dispatch(hl.dsp.exec_cmd("qs -c ${{qsConfig:-qscrow}} ipc call accent cancel"))
        hl.dispatch(hl.dsp.submap("reset"))
    end)
end)
{ACCENT_PICKER_END}
"""


def _strip_block(lines, start_marker, end_marker):
    out = []
    in_block = False
    for line in lines:
        stripped = line.strip()
        if stripped == start_marker:
            in_block = True
            continue
        if in_block:
            if stripped == end_marker:
                in_block = False
            continue
        out.append(line)
    return out


def set_window_switcher_binds(file_path, enabled):
    try:
        with open(file_path) as f:
            lines = f.readlines()
    except FileNotFoundError:
        lines = []

    new_lines = _strip_block(lines, WINDOW_SWITCHER_START, WINDOW_SWITCHER_END)
    new_lines = _strip_block(new_lines, UTILITY_BINDS_START, UTILITY_BINDS_END)
    new_lines = _strip_block(new_lines, LAYER_RULES_START, LAYER_RULES_END)

    if new_lines and not new_lines[-1].endswith("\n"):
        new_lines[-1] += "\n"
    if enabled:
        new_lines.append(WINDOW_SWITCHER_BLOCK)
    # Keep utility binds and layer rules active regardless of Window Switcher toggle.
    new_lines.append(UTILITY_BINDS_BLOCK)
    new_lines.append(LAYER_RULES_BLOCK)

    write_atomic(file_path, "".join(new_lines))
    print(f"Window switcher binds {'enabled' if enabled else 'disabled'} -> {file_path}")


def set_layer_rules(file_path, enabled):
    try:
        with open(file_path) as f:
            lines = f.readlines()
    except FileNotFoundError:
        lines = []

    new_lines = _strip_block(lines, LAYER_RULES_START, LAYER_RULES_END)
    if new_lines and not new_lines[-1].endswith("\n"):
        new_lines[-1] += "\n"
    if enabled:
        new_lines.append(LAYER_RULES_BLOCK)

    write_atomic(file_path, "".join(new_lines))
    print(f"Layer rules {'enabled' if enabled else 'disabled'} -> {file_path}")


def set_accent_picker_binds(file_path, enabled):
    try:
        with open(file_path) as f:
            lines = f.readlines()
    except FileNotFoundError:
        lines = []

    new_lines = _strip_block(lines, ACCENT_PICKER_START, ACCENT_PICKER_END)
    if new_lines and not new_lines[-1].endswith("\n"):
        new_lines[-1] += "\n"
    if enabled:
        new_lines.append(ACCENT_PICKER_BLOCK)

    write_atomic(file_path, "".join(new_lines))
    print(f"Accent picker binds {'enabled' if enabled else 'disabled'} -> {file_path}")


def set_safe_close_binds(file_path, enabled):
    try:
        with open(file_path) as f:
            lines = f.readlines()
    except FileNotFoundError:
        lines = []

    new_lines = _strip_block(lines, SAFE_CLOSE_START, SAFE_CLOSE_END)
    if new_lines and not new_lines[-1].endswith("\n"):
        new_lines[-1] += "\n"
    if enabled:
        new_lines.append(SAFE_CLOSE_BLOCK)

    write_atomic(file_path, "".join(new_lines))
    print(f"Safe close binds {'enabled' if enabled else 'disabled'} -> {file_path}")


def save_preset(anim_file, preset_name):
    content = ANIM_PRESETS.get(preset_name)
    if not content:
        print(f"Unknown preset '{preset_name}'")
        return
    write_atomic(anim_file, content)
    print(f"Wrote preset '{preset_name}' -> {anim_file}")


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--file", default="~/.config/hypr/hyprland/shellOverrides/main.lua")
    p.add_argument("--set", nargs=2, action="append", metavar=("KEY", "VALUE"))
    p.add_argument("--reset", action="append", metavar="KEY")
    p.add_argument("--anim-preset", metavar="PRESET")
    p.add_argument("--anim-file", default="~/.config/hypr/hyprland/shellOverrides/animations.lua")
    p.add_argument("--window-switcher-binds", choices=["on", "off"])
    p.add_argument("--layer-rules", choices=["on", "off"])
    p.add_argument("--accent-picker-binds", choices=["on", "off"])
    p.add_argument("--safe-close-binds", choices=["on", "off"])
    args = p.parse_args()

    if args.anim_preset:
        save_preset(os.path.expanduser(args.anim_file), args.anim_preset)

    if args.window_switcher_binds:
        set_window_switcher_binds(os.path.expanduser(args.file), args.window_switcher_binds == "on")

    if args.layer_rules:
        set_layer_rules(os.path.expanduser(args.file), args.layer_rules == "on")

    if args.accent_picker_binds:
        set_accent_picker_binds(os.path.expanduser(args.file), args.accent_picker_binds == "on")

    if args.safe_close_binds:
        set_safe_close_binds(os.path.expanduser(args.file), args.safe_close_binds == "on")

    raw_sets   = args.set or []
    reset_keys = args.reset or []
    set_pairs  = []
    for k, v in raw_sets:
        if v == "[[EMPTY]]":
            reset_keys.append(k)
        else:
            set_pairs.append((k, v))

    if set_pairs or reset_keys:
        edit_lua(os.path.expanduser(args.file), set_pairs, reset_keys)
    elif not args.anim_preset and not args.window_switcher_binds and not args.layer_rules and not args.accent_picker_binds and not args.safe_close_binds:
        print("Error: specify --set, --reset, --anim-preset, --window-switcher-binds, --layer-rules, or --accent-picker-binds")