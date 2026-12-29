mod apply_colors;
mod beat_tracker;
mod devices;
mod floating;
mod hypr_ipc;
mod icons;
mod images;
mod json;
mod menu;
mod perf;
mod ruler;
mod scheme;
mod screentime;
mod sys;
mod thumbgen;
mod touchpad;

use std::env;
use std::process::ExitCode;

fn usage() {
    eprintln!(
        "Usage: qscrow-core <subcommand> [args...]\n\
         Subcommands:\n\
         \x20 screentime                  Run single-instance Hyprland screentime daemon\n\
         \x20 devices-list                Print JSON list of connected devices\n\
         \x20 devices-monitor             Wait for next Bluetooth/UPower/KDEConnect/USB event\n\
         \x20 menu <cmd> [args...]        Fast launcher helper (complete, file-search, media-search, clipboard-classify, suggestions, spotify-history)\n\
         \x20 ruler-edges [flags...]      Screen Ruler edge-detection stdin/stdout worker\n\
         \x20 icon-resolve <theme> [...]  Resolve icon theme names to absolute paths\n\
         \x20 floating-tracker            Stream Hyprland active floating window title/position\n\
         \x20 touchpad-tap-ripple [...]   Watch evdev multitouch touchpads for 3-5 finger taps\n\
         \x20 text-color                  Detect background & text hex colors from stdin image\n\
         \x20 least-busy-region [...]     Find least/most busy region and dominant color in image\n\
         \x20 perf-monitor <run|watch>    Hardware & MangoHud FPS sampler for Performance HUD\n\
         \x20 thumbgen -d <dirs> [...]    Freedesktop thumbnail cache generator\n\
         \x20 scheme-for-image <img> [..] Pick Material scheme from image colorfulness\n\
         \x20 apply-colors [flags...]     Fast in-memory terminal theme template expander\n\
         \x20 beat-tracker                Stream real-time audio BPM & beat JSON from PipeWire/PulseAudio\n\
         \x20 gpu-usage                   Fast multi-GPU usage/VRAM/temp reporter (NVML + sysfs)\n\
         \x20 rainbow-borders [speed_ms]  Zero-fork Hyprland UNIX socket rainbow border daemon\n\
         \x20 cursor-stream [n] [ms]      Zero-fork Hyprland UNIX socket cursor coordinate stream"
    );
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.is_empty() {
        usage();
        return ExitCode::from(2);
    }
    let sub = args[0].as_str();
    let rest = &args[1..];
    let code = match sub {
        "screentime" => screentime::run(),
        "devices-list" => devices::run_list(),
        "devices-monitor" => devices::run_monitor(),
        "menu" => menu::run(rest),
        "ruler-edges" => ruler::run(rest),
        "icon-resolve" => icons::run(rest),
        "floating-tracker" => floating::run(),
        "touchpad-tap-ripple" => touchpad::run(rest),
        "text-color" => images::run_text_color(),
        "least-busy-region" => images::run_least_busy_region(rest),
        "perf-monitor" => perf::run(rest),
        "thumbgen" => thumbgen::run(rest),
        "scheme-for-image" => scheme::run(rest),
        "apply-colors" => apply_colors::run(rest),
        "beat-tracker" => beat_tracker::run(rest),
        "gpu-usage" => perf::run_gpu_usage(),
        "rainbow-borders" => hypr_ipc::run_rainbow_borders(rest),
        "cursor-stream" => hypr_ipc::run_cursor_stream(rest),
        "-h" | "--help" | "help" => {
            usage();
            0
        }
        other => {
            eprintln!("qscrow-core: unknown subcommand '{}'", other);
            usage();
            2
        }
    };
    ExitCode::from((code & 0xff) as u8)
}
