mod devices;
mod icons;
mod json;
mod menu;
mod ruler;
mod screentime;
mod sys;

use std::env;
use std::process::ExitCode;

fn usage() {
    eprintln!(
        "Usage: qscrow-core <subcommand> [args...]\n\
         Subcommands:\n\
         \x20 screentime                  Run single-instance Hyprland screentime daemon\n\
         \x20 devices-list                Print JSON list of connected devices\n\
         \x20 devices-monitor             Wait for next Bluetooth/UPower/KDEConnect/USB event\n\
         \x20 menu <cmd> [args...]        Fast launcher helper (complete, file-search, media-search, clipboard-classify)\n\
         \x20 ruler-edges [flags...]      Screen Ruler edge-detection stdin/stdout worker\n\
         \x20 icon-resolve <theme> [...]  Resolve icon theme names to absolute paths"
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
