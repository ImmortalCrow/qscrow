<div align="center">

# 💠 qscrow

### *Material 3 Expressive Quickshell — Supercharged for Hyprland*

<p>
  <a href="https://hyprland.org"><img src="https://img.shields.io/badge/Hyprland-Wayland-00B4D8?style=for-the-badge&logo=linux&logoColor=white" alt="Hyprland" /></a>
  <a href="https://quickshell.outfoxxed.me"><img src="https://img.shields.io/badge/Quickshell-Qt6%20QML-41CD52?style=for-the-badge&logo=qt&logoColor=white" alt="Quickshell Qt6" /></a>
  <a href="https://github.com/pctrade/end4-pC"><img src="https://img.shields.io/badge/Base-pctrade%2Fend4--pC-7C4DFF?style=for-the-badge&logo=github&logoColor=white" alt="Base pctrade/end4-pC" /></a>
  <a href="https://archlinux.org"><img src="https://img.shields.io/badge/Arch-Linux-1793D1?style=for-the-badge&logo=archlinux&logoColor=white" alt="Arch Linux" /></a>
</p>

**A feature-packed personal Quickshell fork built on [pctrade/end4-pC](https://github.com/pctrade/end4-pC)**  
*(downstream of [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) / `illogical-impulse`)*  
Maintained by **[@ImmortalCrow](https://github.com/ImmortalCrow)**

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

<sub>
  <a href="#-screenshots">Screenshots</a> ·
  <a href="#-whats-new-in-qscrow-vs-pctradeend4-pc">40+ Extra Features</a> ·
  <a href="#%EF%B8%8F-shortcuts-at-a-glance">Shortcuts</a> ·
  <a href="#-dependencies-beyond-end-4dots-hyprland">Dependencies</a> ·
  <a href="#-installation">Install</a> ·
  <a href="#-faq">FAQ</a> ·
  <a href="#-credits">Credits</a>
</sub>

</div>

---

## 🐈‍⬛ Wait… Why Does `qscrow` Exist?

I always wanted to try out **every** cool Hyprland dotfile and Quickshell fork out there — one had an awesome Stage Manager, another had live GPU shaders, another had die-cut screen stickers, another had a slick Performance HUD… you get the idea.

The problem? Switching between dotfiles every week is **massively time-consuming** (and usually ends with broken configs at 3 AM).

So I had a completely reasonable idea:  
**Why not take the best features from tons of forks and dotfiles and merge them all into ONE place** — engineered cleanly (supposed to be), but they **don't break** (at least for me), **don't eat your RAM/CPU**, and give you **tons of GUI toggles, menus, and live controls** so you can customize your entire desktop with clicks instead of hunting through code?

<p align="center">
  <img src="screenshots/our_code.jpg" alt="I don't steal ur code, I share our code" width="320" style="border-radius: 14px;" />
  <br />
  <sub><em>Open source is about sharing, comrade — every upstream author & repo is credited with love in <a href="#-credits">Credits</a> below 🫡</em></sub>
</p>

---

## 📸 Screenshots

<div align="center">

| ☀️ Light Theme, Greeter Quotes & Visualizer | 🌑 Dark Theme, Stage Manager & Live Stocks |
|:---:|:---:|
| ![Light Theme & Greeter](screenshots/1.png) | ![Dark Theme & Stage Manager](screenshots/2.png) |
| ✂️ Interactive Peel Mode (`Super + Alt + P`) | 📊 Overlay Hub (`Super + G`): Multi-GPU HUD, MPV & Captions |
| ![Peel Mode](screenshots/7.png) | ![Overlay Hub](screenshots/8.png) |
| 🖼️ Wallpaper Selector (Slice View & Live Walls) | 📅 Cheatsheet (`Super + /`): Timetable, Keybinds & Pokémon |
| ![Wallpaper Selector](screenshots/6.png) | ![Cheatsheet Overlay](screenshots/5.png) |
| 🎛️ Desktop Menu, Lyrics, Sticker & Widgets | 🧭 Left Sidebar Hub & Modular Quick Toggles |
| ![Desktop Menu & Widgets](screenshots/9.png) | <img src="screenshots/3.png" width="46%" alt="Left Sidebar Hub" /> <img src="screenshots/4.png" width="49%" alt="Right Sidebar Quick Toggles" /> |

</div>

---

## 🚀 What's New in `qscrow` vs `pctrade/end4-pC`

`qscrow` keeps full compatibility with upstream presets while adding **40+ integrated features & shell overhauls** on top of [pctrade/end4-pC](https://github.com/pctrade/end4-pC):

| Category | Feature | Highlight |
|---|---|---|
| 🌐 **Feeds & Network** | **Weather Auto-Location & Prayer Times** | Keyless IP geolocation chain, AlAdhan (100+ countries, selectable methods) + offline fallback, custom Adhan & `1–15m` alerts |
| 🌐 **Feeds & Network** | **Live Stocks Ticker & Desktop Widget** | Yahoo Finance WS/REST + Binance Spot/Alpha + DexScreener, interactive `1D–1Y` charts |
| 🌐 **Feeds & Network** | **News & Stock Headlines** | 10 categories + auto-synced stock news across Bar, Left Sidebar & Desktop (`0` API keys) |
| 🌐 **Feeds & Network** | **Phone Integration (KDE Connect & scrcpy)** | Notifications, SMS, MPRIS, SFTP, Run Commands, wireless ADB, screen mirror, apps, **Webcam & Mic** |
| 🌐 **Feeds & Network** | **Tailnet (Tailscale) & Taildrop Inbox** | Opt-in sidebar, exit-node switcher, SSH launcher, Taildrop send/receive into `~/Tailnet` |
| 🌐 **Feeds & Network** | **Enhanced NetworkManager VPN Controls** | 12-protocol importer, WireGuard native, active interface badge, bar `vpn_lock`, auto-recovery |
| 🎬 **Media & Walls** | **MoeWalls Live Wallpapers & Video Engine** | Keyless MoeWalls search/preview/4K remux, local video picker, `ffmpeg` thumbs & 4K60 proxies |
| 🎬 **Media & Walls** | **Unified Lyrics & Live Captions *(Beta)*** | Multi-source lyrics + shared `-0.5s`/`+0.5s` sync + lazy `Super + G` offline April ASR fallback |
| 🎬 **Media & Walls** | **MPV Overlay Video Player** | Strictly lazy real `mpv` in `Super + G` with EQ/zoom/subs & borderless watch-only mode |
| 🎬 **Media & Walls** | **PipeWire Audio Overhaul & Peak Meter** | `pactl` Devices tab, live peak meter, unified MPRIS soft-pin, native EasyEffects bypass |
| ⚡ **Launcher & Capture** | **Overview Tabs, Completions & Emoji Grid** | 8 category pills, compact icon-only Emoji grid, Clipboard previews, working Links & Settings tabs |
| ⚡ **Launcher & Capture** | **Screenshot Annotation Editor & Recording** | Split instant Copy vs Edit canvas (pen, arrows, shapes, text, blur/pixelate) + HiDPI rec fixes |
| ⚡ **Launcher & Capture** | **Searchable Window Switcher** | Instant `Alt`-release `Alt + Tab` switcher (`Alt + Q` MRU swap), scrollable zoomed grid, `P` pin & `[`/`]` order, `/` filter |
| ⚡ **Launcher & Capture** | **Standalone Cheatsheet Overlay** | `Super + /` keybinds (clean `Vol +`/`Play` labels + Left Sidebar Super icon), interactive Timetable (weekly repeat + `.ics` import), Periodic Table & playable **Pokémon Mini-Game** |
| ⚡ **Launcher & Capture** | **Compact Floating Advanced Paste** | `Super + Shift + V` neat glass menu with `1–9` text/JSON/code/case/AI transforms + MIME guard |
| 🛠️ **Utilities & QoL** | **Desktop Utilities Overlays** | Pixel-snapping Screen Ruler (`Super+Shift+U`), Find My Mouse (`Super+Alt+U`), Click Ripples & Winter Snow (Right Sidebar toggles) |
| 🛠️ **Utilities & QoL** | **GPU, ZRAM & Deduplicated Disk Monitor** | Multi-GPU (NVIDIA + AMD/Intel) utilization/VRAM/temp, ZRAM & Btrfs-deduplicated disks |
| 🛠️ **Utilities & QoL** | **Unified Performance HUD (`Super + G`)** | Compact multi-GPU telemetry HUD (CPU/GPU/VRAM/clocks/power, SMBIOS RAM, `Battery / ZRAM / Swap` tabs, optional MangoHud FPS) |
| 🛠️ **Utilities & QoL** | **Connected Devices & Screen Time Widgets** | Native M3 desktop cards for `upower` peripheral batteries & 24h per-app screen time |
| 🛠️ **Utilities & QoL** | **Liquid-Drop Notification Bubbles** | Optional Material You liquid-drop notifications melting out of the center bar island or corners |
| 🛠️ **Utilities & QoL** | **Wi-Fi, BlueZ, XKB, Smart Tray & Media Keys** | Wi-Fi Disconnect/Forget, BlueZ recovery, live XKB switcher, smart tray focus/open & active-only media pause/stop |
| 🎵 **Desktop & Bar** | **Floating Desktop Lyrics & Blurred Clock** | Synced desktop karaoke/line lyrics widget & wallpaper-blurred glass clock glyphs |
| 🎵 **Desktop & Bar** | **Lockscreen Media, Layout & Widget Controls** | Expandable `LockMediaWidget`, always-visible XKB layout indicator & per-widget lockscreen visibility exclusions |
| 🎵 **Desktop & Bar** | **Interactive Bar Pomodoro & Record Pill** | Bar Pomodoro pill with hover preview & interactive popup controls/steppers + live `MM:SS` recorder pill |
| 🎵 **Desktop & Bar** | **Multi-Instance Images, Cards & Stickers** | Up to 5 Custom Images & Image Cards and up to **10 Stickers** (true aspect ratio + Copy-to-Clipboard button) via desktop menu & Settings steppers |
| 🐱 **Mascots & Fun** | **Shimeji Cat, Bongo Cat, Bad Apple & Dino Runner** | Liftable pizza-thinking Shimeji Cat (`1–5`), BPM Bongo Cat, Kuru Kuru session mascot, Bad Apple wallpaper cutout & playable Dino/Kuru Runner |
| 🌊 **Visuals & HUD** | **Blurred Visualizer, 25 Shaders, Hex/Slice & Tank** | Wallpaper-blurred auto-hiding Visualizer, Rotating M3 radial cover, 11 extra GPU transitions, Hex/Slice wallpaper views & animated liquid Battery Tank |
| 🎵 **Desktop & Bar** | **GitHub Heatmap, Greeter, Desktop Icons & Show Desktop** | Synced keyless GitHub Activity bar + resizable (`1x2`/`2x2`/`2x3`) desktop widget with inline `@user` edit, Time-of-Day animated Greeter with inline edit & 1,278 non-repeating hover quotes, opt-in `~/Desktop` icons & `Super + Alt + H` / `Super + H` Show Desktop keybinds |
| 🛠️ **Utilities & QoL** | **Window Inspector, Recordings, Sounds, GameMode & Solar** | Hyprland Window Inspector (with `SIGKILL` Force Kill), Recordings Browser, 24 Notification chimes + per-app muting, Auto-GameMode targets, BT Auto-Reconnect, Solar Light/Dark, Idle Auto-Inhibit & Status Toasts |
| 🛠️ **Utilities & QoL** | **Quick Accent Picker & Zerochan Booru** | PowerToys-style `Super + Ctrl + A` accent strip with instant armed indicator + fixed Zerochan RSS feed & tag autocomplete |
| 🎬 **Media & Walls** | **ImageMagick Wallpaper Effects & Lo-Fi Radio** | 12 non-destructive ImageMagick filters + Reset (desktop menu & Wallpaper Selector) + Right Sidebar Lo-Fi / Online Radio & `~/Music` shuffle player (`mpv`) |
| ⚡ **Launcher & Capture** | **Quake Dropdown Terminal & Per-Window XKB** | `Super + \`` floating scratchpad terminal (`special:qscrow_dropdown`) + optional per-window keyboard layout memory (`US`/`ARA`) |
| 🛠️ **Utilities & QoL** | **Laptop Hardware, Monitor Profiles, 4-Way Tiling & Rainbow Borders** | Airplane Mode (`rfkill`), Touchpad & Keyboard Backlight quick toggles, Multi-Monitor Profiles, live 4-way `Dwindle / Master / Scrolling / Monocle` switcher, Animated Rainbow Borders & 4 extra animation presets |
| ⏱️ **Productivity & Shell** | **Quick Reminders, Sticky PiP, CWD Terminal & Firefox PWAs** | `Super + Alt + T` countdown reminders + bar pill, `Super + Shift + O` sticky floating PiP, `Super + Shift + Enter` terminal in active CWD & Firefox/Zen frameless Webapps |
| 🌌 **Visuals & Styling** | **Retro/Matrix Screensaver & Live Font Switcher** | 4-style Material You fullscreen screensaver (*Matrix Rain, ASCII Clock, Warp Starfield, Bouncing Logo*) + live UI/Monospace font switcher with Kitty sync |
| 🌌 **Visuals & Styling** | **Live Hyprland Screen Shaders & Unified Workflows** | 7 bundled GLSL GPU screen shaders (*Vibrance, Reading/Paper, Blue Light, Grayscale, CRT, Night Dimmer, Invert* — left-click toggle, right-click cycle) + unified **Power & Mode** workflows & opt-in Auto Power Saver on low battery or AC unplug |
| ⚡ **Launcher & Capture** | **Glyph Picker, Clipboard Favorites & Safe Close Guard** | Searchable Unicode & Nerd Font **Glyphs & Symbols** tab inside Overview, permanent **Clipboard Favorites / Snippets**, and opt-in **Safe Close Guard** hiding protected background apps on `Super + Q` |
| 🛠️ **Utilities & QoL** | **DropShelf, Wallpaper Slideshow, Dock Hotkeys & Health Check** | Floating drag-and-drop **DropShelf** staging tray (`Super + Shift + F`), smart **Wallpaper Slideshow** (`Super + Alt + W`), instant **Dock** toggle/pin (`Super + Ctrl/Alt + D`), and **Maintenance & Shell Health** diagnostics |
| 🫧 **Kazahana Aesthetics** | **Bubble Walls, Accent Splash, Uneri Visualizer & Living Scenes** | Shabon floating **Soap Bubble** wallpaper view, **Shibuki** wallpaper accent splash burst, **Uneri** liquid oil-ring visualizer, translucent **Living Wall** atmospheric overlays (`Garyu / Nagisa / Yoake / Susuki`), **Ukiyo** color scheme & **Suikin** water-drop UI audio |
| 🧮 **Kazahana Productivity** | **Calc Pad, Screenshot Pro Tools, Timed DND, Particles & Privacy** | Live **Calc Pad** math/unit scratchpad inside `Super + G` Notes, Screenshot **Step Numbers / Spotlight / Loupe / Pretty Backdrop**, **Timed DND** (`30m / 1h / 2h / 07:00`), **Clipboard Privacy Guard + Shrink to WebP**, and single-button **Ambient Particles** (`Snow / Sakura / Bubbles / Fireflies / Leaves`) |
| 🎒 **Pocket-Dots QoL** | **Stage Manager, BlueZ Agent, Frecency, Remote Mode & Power Report** | macOS-style edge **Stage Manager** (`Super + Shift + Tab` + Right Sidebar toggle), native **BlueZ D-Bus Bluetooth pairing agent** (PIN/passkey dialogs), **30-day frecency** app ranking, **Pixel Colony** wallpaper shader, **Remote-Access Mode** (lock-on, no screen-off/sleep), and rootless **Battery Discharge & CPU Power Report** |
| ✂️ **Peel & Mini-Game** | **Interactive Peel Mode & Pocket Pokémon Game** | Persistent `Super + Alt + P` **Peel Mode** (hides bar/dock/widgets, RMBG-1.4 + MobileSAM click-to-peel die-cut vinyl stickers, `Ctrl` multi-select combine, instant draggable/copyable preview & 3D corner wallpaper curl) + standalone **Pocket Pokémon Mini-Game** inside `Super + /` (starters, Tall Grass battles, catching, evolutions & 8 Gym Badges) |
| 🧠 **Modern AI & Launcher** | **Multi-Provider AI Sidebar & Launcher Quick AI** | Native **Anthropic Claude** API, **GPT-4.1 / o4-mini**, **Gemini 2.5 Pro** (fixed `<think>` blocks), **OpenRouter Free**, **Groq**, **DeepSeek**, **LM Studio** auto-discovery, keyless DuckDuckGo Web Search & tool calling for all providers, GUI Model/Key picker, Chat History drawer, Stop button, 1-click **"Ask about my screen"** & inline `?` / `ai` Launcher answers |
| 🎨 **Wallpapers & Polish** | **Full-Screen 360° Radial Fan, Romanized Lyrics & AniTrack** | Frameless Full-Screen Wallpaper Showcase with **GPU bottom-pivot 360° Radial Fan** (hover-expand + ring-buffer zero-flash rendering), **360° Slanted Cascade**, enlarged **Hex** & **Soap Bubbles**, 4-way `WASD`/arrow nav, bounded subfolder back nav & **960px borderless HD Live Wallpaper thumbnails**; zero-latency **Lyrics Romanizer** (JP/KR/AR/Cyrillic/Greek), **Per-App Dock Glow**, themed **Material You Bubble Notifications**, **Hardware State Toasts**, **AniTrack** AniList schedule widget, **Auto-HDR**, **Outline-Aware Subtitle OCR** & modifier-sorted `Super + /` |
| 📡 **Network, Island & Apps** | **Wi-Fi QR Share, Dynamic Island Hub, App Drawer & Shaders** | Scannable **Wi-Fi QR Code Share** & 1-click **Hotspot** inside Wi-Fi dialog (`nmcli` + `qrencode`), lazy **Dynamic Island Hub Drawer** (Calendar, Tasks, Pomodoro & 2h auto-expiring Drop Drawer with per-item Pin + paused track title), **Visual App Drawer** (search, 9 categories & Dock-synced pins), **Fluid Silk & Ryoku Wave** GPU visualizers + **Ryoku Wave** transition, single-popup bar sweep guard & `$HOME` preset expansion |

---

### 🌐 Feeds, Productivity & Connectivity

<details open>
<summary><strong>🕌 Weather Auto-Location & Islamic Prayer Times</strong></summary>

- **What it does:** Adds an HTTPS-first IP geolocation fallback chain (`ipwho.is` → `ipapi.co` → `geojs.io` → `ip-api.com`, refreshed every 30 min) whenever GPS/GeoClue is unavailable, plus keyless Open-Meteo fallback when no OpenWeather key is set. Displays daily Islamic prayer times (`Fajr`, `Sunrise`, `Dhuhr`, `Asr`, `Maghrib`, `Isha`) via **AlAdhan** (configurable calculation method & 100+ country selector) with an **offline astronomical fallback**, live countdown, configurable `1–15 min` pre-Adhan reminder, custom Adhan audio path with Browse/Test/Stop, 12h/24h toggle, and an enable toggle (showing `Sunrise` & `Sunset` cleanly when disabled).
- **Where to find it:** Bar **Weather** popup; configure under **Settings → Services → Weather & Prayer Times** (`Super + Esc`).
- **API keys:** None required (optional `apiKeys.openweather` in keyring).

</details>

<details>
<summary><strong>📈 Live Stock Ticker & Desktop Stocks Widget</strong></summary>

- **What it does:** Real-time quotes and interactive historical charts (`1D`, `5D`, `1M`, `6M`, `1Y` with hover crosshair) for equities, ETFs, crypto, and Binance Alpha/bStocks via **Yahoo Finance** (WebSocket + REST), **Binance Spot/Alpha**, and **DexScreener** fallback. Pin up to 3 symbols, manage a custom watchlist, and search inline.
- **Where to find it:** Bar **Stock Ticker** + popup, resizable Desktop **Stocks** card (`1x1`–`2x3` with clean Wayland keyboard focus handoff), **Settings → Bar → Stock Ticker** & **Desktop → Desktop widgets**.
- **API keys:** None required.

</details>

<details>
<summary><strong>📰 News & Stock Headlines</strong></summary>

- **What it does:** Aggregates headlines across 10 categories (`Business`, `Markets`, `Tech`, `Health`, `Selected Stocks`, `Top`, `World`, `Science`, `Sports`, `Entertainment`) plus multi-ticker stock news synced with your pinned `Stocks` symbols. Backed by `scripts/news/news.py` with local caching (`~/.cache/quickshell/news`), per-provider HTTP 429 backoff, and stale-cache offline fallback.
- **Where to find it:** **Left Sidebar → News**, Bar **News Ticker** + popup, and resizable Desktop **News** card (`1x2`–`3x3`); configure in **Settings → Interface → News** and **Bar → News Ticker**.
- **API keys:** None required (Google News/CNBC/BBC/NPR/ESPN RSS, Yahoo Finance, HN); optional `FINNHUB_API_KEY`, `NEWSAPI_KEY`, or `GNEWS_API_KEY` via env or keyring.

</details>

<details>
<summary><strong>📱 Phone Integration (KDE Connect & ADB / scrcpy)</strong></summary>

- **What it does:** Full Android device integration inspired by [P3DROVFX/ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx): **KDE Connect** (grouped notifications with reply/dismiss, phone MPRIS media controls, battery + low-battery alerts, contacts & SMS, ring/find phone, push URL/text, drag-and-drop file sharing, SFTP browse, and Run Commands exposing shell actions to your phone) plus **ADB / `scrcpy`** (wired & wireless ADB with mDNS auto-discovery & port `5555` pinning, standalone screen mirror & record, virtual-display Android App Launcher with APK icons, and remote keyboard input).
- **Where to find it:** **Left Sidebar → Phone** (toggle via **Settings → Interface → Left Sidebar → Phone**). Includes an inline Missing Dependencies guide.

</details>

<details>
<summary><strong>🕸️ Tailnet (Tailscale) & Taildrop Inbox</strong></summary>

- **What it does:** Opt-in **Tailnet** Left Sidebar page (zero background polling while disabled) featuring a Tailscale up/down toggle, online peer counter, key-expiry warnings (`<= 14` days), operator setup guidance, interactive exit-node pill switcher, peer reachability notifications, expandable device cards (OS icon, Tailscale IP, Direct/Relay/Last Seen, RX/TX totals, auto-ping, Copy IP, terminal SSH with per-host remembered usernames, and Taildrop send), plus a collapsible **Taildrop** inbox receiving files into `~/Tailnet`.
- **Where to find it:** Enable under **Settings → Interface → Left Sidebar → Enable Tailnet**, then open **Left Sidebar → Tailnet**.

</details>

<details>
<summary><strong>🔒 Enhanced NetworkManager VPN Controls</strong></summary>

- **What it does:** Live `vpn_lock` bar status icon, Classic & Android quick-panel toggles, **12-protocol** VPN importer (`WireGuard`, `OpenVPN`, `OpenConnect`, `vpnc`, `Fortinet`, `Libreswan`, `strongSwan`, `L2TP`, `PPTP`, `SSTP`, `Iodine`, `SSH`), automatic `connection.autoconnect no`, inline error banners, active interface badge (`Connected · wg0`), two-step delete confirmation, `Disconnect all`, and automatic `Stocks` feed recovery on VPN changes.
- **Where to find it:** Right Sidebar Quick Toggles & bar `SystemIcons`.

</details>

---

### 🎬 Media, Wallpapers & Audio

<details open>
<summary><strong>🎞️ MoeWalls Online Live Wallpapers & Video Wallpaper Overhaul</strong></summary>

- **What it does:**
  - **Keyless MoeWalls browser:** Search [MoeWalls](https://moewalls.com) by keyword, `#tag`, or anime category with `Page X / Y` pagination, title + source attribution, and a single shared `QtMultimedia` hover/arrow preview overlay (zero decoder stacking). Clicking downloads the original-resolution clip (with 720p fallback), remuxes/transcodes cleanly to H.264 MP4 in the background (surviving picker close!), and applies it via `mpvpaper`.
  - **Local video wallpaper upgrades:** The Local picker now lists all video formats (`mp4`, `webm`, `mkv`, `avi`, `mov`, `gif`, etc.), adds a probed **Live walls** quick directory (removing dead hardcoded `Homework`/`Random` slots and deduplicating `userPath`), generates non-black `ffmpeg` video thumbnails & cached 4K60 hover proxies (`scripts/wallpapers/__video_wallpaper.sh`), and auto-pauses `mpvpaper` while Overview is open so launcher typing stays smooth.
- **Where to find it:** Open Wallpaper Selector (`Super + Ctrl + T` / desktop menu) → switch source to **MoeWalls** or click **Live walls** under **Local**.

</details>

<details>
<summary><strong>💬 Unified Multi-Source Lyrics & Live Captions Overlay <em>(Beta)</em></strong></summary>

- **What it does:** Per-player/track scoped lyrics across flash cards, desktop widgets, Left Sidebar, and Dashboard (local `.lrc`/`library.db`, MPRIS `xesam:asText`, `ffprobe` tags, LRCLIB/Boidu, `yt-dlp` YouTube captions, and local video `.srt`/`.vtt` subtitles) with **shared Lyrics Timing Controls** (`-0.5s`, `Sync`, `+0.5s`). Adds a lazy, pin-gated `Super + G` **Live Captions** overlay using offline April ASR (`livecaptions` + `parec`) as a non-blocking fallback (0% CPU / 0 MB RAM when lyrics resolve or unpinned), plus Force Live Captions override, Desktop/Mic switch, uppercase/profanity toggles, session history, and optional Shazam (`songrec`) lookup.
- **Where to find it:** Built into all media widgets; press `Super + G` → **Live Captions** (`closed_caption`) and pin to start.

</details>

<details>
<summary><strong>🎬 MPV Overlay Video Player</strong></summary>

- **What it does:** Strictly lazy real `mpv` video player inside the `Super + G` overlay (zero background processes when idle) over IPC: local file picker, YouTube/stream URLs (`yt-dlp`), drag-and-drop media & `.srt`/`.ass`/`.vtt` subtitles, aspect/size presets, **Zoom / Scale / Pan / Picture EQ** (`1–8`), rotation, horizontal flip, opacity, playback speed, frame step, Loop File & A-B Loop, track selection, and native `mpv` shortcuts. Automatically enters pure borderless watch-only mode when `Super + G` closes.
- **Where to find it:** Press `Super + G` → **Video Player** (`movie`).

</details>

<details>
<summary><strong>🔊 PipeWire Audio Overhaul, Live Peak Meter & EasyEffects Native Bypass</strong></summary>

- **What it does:** Upgrades the volume mixer with `pactl`-backed sink/source/stream routing (`services/AudioDevices.qml`), a dedicated **Devices** tab, per-stream output selectors, a real-time **Volume Level Meter** (`VolumeLevelMeter.qml`), unified MPRIS player resolution with debounce & soft-pin, and native **EasyEffects** bypass toggling.
- **Where to find it:** Right Sidebar **Volume Mixer** dialog & Quick Toggles.

</details>

---

### ⚡ Launcher, Switcher, Capture & Clipboard

<details open>
<summary><strong>🔎 Overview Category Tabs, Inline Completions & Compact Emoji Grid</strong></summary>

- **What it does:** Upgrades the `Super` launcher with compact icon category pills (**All**, **Apps**, **Links**, **Commands**, **Settings**, **Emojis**, **Clipboard**, **Media**):
  - **Compact Emoji Grid:** Icon-only `36×36` tile grid (no bloated text descriptions, hover tooltips for names, arrow + Enter copy, up to 240 tiles).
  - **Working Links Tab:** Direct URL/domain/`localhost`/IPv4 launching, browser history matches, and instant web search for any typed query — even without `?` or global omni flags.
  - **Dedicated Settings Tab:** Lists all Settings pages immediately on click and filters every page/section/option as you type.
  - **Media & Clipboard Previews:** Clicking **Media** lists local media immediately (hiding Workspaces cleanly); **Clipboard** shows floating image/video/file/URL preview popovers; inline Tab-completions suggest commands and paths.
- **Where to find it:** Press `Super` (auto-clears the previous search on reopen so Workspaces appear immediately, plus a 350 ms Super-tap guard so Super combos don't accidentally toggle Overview).

</details>

<details>
<summary><strong>✏️ Native Screenshot Annotation Editor & Multi-Monitor Recording Fixes</strong></summary>

- **What it does:** Splits `Super + Shift + S` region capture into **instant Direct Copy** (clean copy to clipboard) vs **Edit / Annotate** (native canvas with freehand pen, arrows, rectangles, circles, text, blur/pixelate, highlighter, color picker, and undo/redo). Fixes HiDPI/multi-monitor screen recording geometry and copies finished recordings to the clipboard as `text/uri-list`.
- **Where to find it:** `Super + Shift + S` (region selector) and `Super + Alt + R` / `Super + Shift + R` (recording).

</details>

<details>
<summary><strong>🪟 Searchable Window Switcher & Standalone Cheatsheet</strong></summary>

- **Window Switcher (`Alt + Tab` / `Alt + Shift + Tab` / `Alt + Q` / `Ctrl + Alt + Tab`):** Visual list & scrollable zoomed-grid switcher (`G` view, `+`/`-` zoom with scrollbar & arrow auto-scroll, `M` monitor scope, `P` pin app, `[`/`]` reorder tabs, `/` pin-open search filter, `Alt + Q` instant 2-window MRU swap) that switches immediately on `Alt` release.
- **Standalone Cheatsheet (`Super + /`):** Fast, lazy-loaded live Hyprland keybind reference (clean readable `Vol +` / `Mute` / `Play` / `Bright +` labels instead of raw `XF86*` names, plus your chosen **Left Sidebar button icon** inside Super keycaps!), interactive **Timetable** (click any slot/event to add, edit, or delete, weekly recurring schedules, and `.ics` calendar import), interactive Periodic Table, and a standalone **Pocket Pokémon Mini-Game** (starter selection, Tall Grass wild encounters, turn-based battles, catching, auto-evolutions, 8 Gym Leaders & local auto-save).

</details>

<details>
<summary><strong>📋 Compact Floating Advanced Paste</strong></summary>

- **What it does:** Opens a compact `268px` glass popup near your cursor (`Super + Shift + V`) with `1–9` keyboard shortcuts to transform and paste clipboard text: **Plain text**, **Markdown**, **JSON (pretty)**, **JSON string**, **Code block**, **Shell quote**, **UPPERCASE**, **lowercase**, **Title Case**, and **AI transform** — with a MIME guard so binary images don't dump garbage text.
- **Where to find it:** `Super + Shift + V` (managed automatically in Hyprland shell overrides).

</details>

---

### 🛠️ Desktop Utilities, Hardware & Connectivity QoL

<details>
<summary><strong>📐 Desktop Utilities Overlays</strong></summary>

- **Screen Ruler (`Super + Shift + U`):** Interactive on-screen pixel ruler with `grim` + NumPy/Pillow edge snapping.
- **Find My Mouse (`Super + Alt + U`):** Animated concentric rings around your cursor (`hyprctl cursorpos`).
- **Mouse Click / Touchpad Tap Ripples & Winter Snow:** Click-through visual overlays toggleable directly from the Right Sidebar Quick Toggles (Android & Classic styles).

</details>

<details>
<summary><strong>📊 GPU, ZRAM & Deduplicated Disk Monitoring</strong></summary>

- Extends the bar's **Resources** popup with live multi-GPU utilization, VRAM, and temperature (NVIDIA via `nvidia-smi` + AMD/Intel via sysfs/`lspci`), **ZRAM** usage, and **Btrfs-deduplicated** physical disk bars (preventing subvolume double-counting).

</details>

<details>
<summary><strong>🏎️ Unified Performance HUD Overlay (<code>Super + G</code>)</strong></summary>

- Compact, draggable **Performance** HUD (`bars`, `graph`, `text`, or `fpsOnly` styles) combining system resources and live telemetry: CPU usage/temp/clocks/power, multi-GPU (dGPU + iGPU) usage/VRAM/temps/clocks/power/driver, RAM + SMBIOS speed, a compact `Battery / ZRAM / Swap` switcher, network rates + ping, GameMode status, and optional **MangoHud** live FPS & stutter tracking — respecting laptop dGPU runtime PM so pinned HUDs never wake a sleeping dGPU.

</details>

<details>
<summary><strong>📱 Connected Devices & ⏳ Screen Time Desktop Widgets</strong></summary>

- **Connected Devices:** Native Material 3 glass desktop card (`2x2` / `1x4`) displaying live battery rings & charging status for wireless mice, keyboards, headphones, and controllers via `upower`.
- **Screen Time:** Native Material 3 desktop card (`2x2` / `1x4`) with a 24-hour activity timeline and top-apps breakdown tracked cleanly via Hyprland (auto-pausing when locked).

</details>

<details>
<summary><strong>💧 Liquid-Drop Notification Bubbles</strong></summary>

- Optional **Bubble** notification style (**Settings → Bar → Notifications → Bubble**) using Drip spring physics and a custom liquid shader re-themed to your Material You palette — oozing smoothly out of the center bar island (or floating in any corner) with hover-pause countdown rings, queue overflow counter, and click-to-focus.

</details>

<details>
<summary><strong>📶 Wi-Fi, BlueZ, XKB, Smart Tray, Sidebar & Media Keys</strong></summary>

- **Wi-Fi & Bluetooth:** Search filter, password reveal, **Disconnect** / **Forget** actions, `scripts/bluetooth/bluez-state.py` D-Bus recovery, and Right Sidebar quick toggles with drag-to-reorder in Edit Mode, bounded 3–4 column scrolling, and auto-expanding Wi-Fi/Bluetooth tiles when connected.
- **XKB Keyboard Layout Switcher:** Click the bar's XKB layout indicator to actively switch Hyprland keyboard layouts (`HyprlandXkbMenu.qml`), synced with shortcuts and always visible on the lock screen even during media playback.
- **Smart Top Bar Tray, Media Controls & Media Keys:** Left-clicking background/pinned tray icons focuses an existing window across workspaces or restores/launches it cleanly; bar media pill features `[Prev / Play-Pause / Next]`, automatic cover art fallback (`TrackArt.qml` via Deezer/iTunes for local players like `rox` that omit `mpris:artUrl`), Spotify-style 3-second Previous restart/skip timing, and smart media keys (`Play/Pause`, `Stop`, `Next`, `Previous` across both laptop & USB keyboards) that always target the currently playing player without hijacking paused browser tabs.

</details>

---

## ⌨️ Shortcuts at a Glance

| Shortcut | Action |
|---|---|
| `Super` | Overview & Tabbed Search (`All`, `Apps`, `Links`, `Commands`, `Settings`, `Emojis`, `Clipboard`, `Media`, plus inline `? <question>` / `ai <question>` Quick AI) |
| `Super + /` | Standalone Cheatsheet (modifier-grouped Keybinds, Timetable, Periodic Table, Pokémon Mini-Game) |
| `Alt + Tab` / `Alt + Q` | Instant-release Window Switcher (`Alt + Q` swaps 2 recent windows; `Ctrl + Alt + Tab` pins open) |
| `Super + Shift + S` | Region Screenshot (Direct Copy or Edit in Annotation Canvas) |
| `Super + Shift + V` | Compact Floating Advanced Paste (`1–9` transforms) |
| `Super + Shift + F` | Toggle floating DropShelf file/image staging tray |
| `Super + G` | Overlay Widgets (**Performance HUD**, **Live Captions**, **MPV Video Player**, etc.) |
| `Super + Ctrl + T` | Wallpaper Selector (Local, **Live walls**, **MoeWalls**, Wallhaven, Unsplash, Pexels) |
| `Super + Shift + U` | Screen Ruler overlay |
| `Super + Alt + U` | Find My Mouse highlight rings |
| ``Super + ` `` | Quake-style Dropdown Scratchpad Terminal |
| `Super + Alt + T` | Quick Countdown Reminders (`15m Check oven`, `14:30 Call`, `+5m` snooze) |
| `Super + Shift + O` | Pop-out / dock active window as sticky floating PiP across workspaces |
| `Super + Shift + Enter` | Open new terminal in the active terminal's working directory (CWD) |
| `Super + Ctrl + D` / `Super + Alt + D` | Toggle Dock visibility / Toggle Dock pin vs auto-hide |
| `Super + Alt + W` | Switch to next wallpaper (Wallpaper Slideshow) |
| `Super + H` / `Super + Alt + H` | Peek hidden desktop workspace (`special:qscrow_desktop`) / Show & restore desktop windows |
| `Super + Shift + Tab` | Toggle macOS-style Stage Manager edge workspace stacks |
| `Super + Alt + P` | Toggle persistent **Peel Mode** (click-to-peel vinyl stickers, `Ctrl` multi-select combine, corner wallpaper curl) |
| `Super + Alt + ]` | Safely restart `qscrow` widgets (watchdog-aware, prevents duplicate instances) |
| `Super + Escape` | Toggle Settings overlay |

---

## 📦 Dependencies (Beyond `end-4/dots-hyprland`)

> [!IMPORTANT]
> `qscrow` assumes you already have **[end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) (`illogical-impulse`)** installed and working. Everything below lists **only what you need to install in addition** to `illogical-impulse`.

### 1. Mandatory Prerequisites (Loaded at Startup)

These three Qt6 QML modules are imported unconditionally — install them before launching `qscrow`:

```bash
# Arch Linux / CachyOS / EndeavourOS
sudo pacman -S --needed qt6-websockets qt6-positioning qt6-multimedia
```

| Package | Why it is required |
|---|---|
| `qt6-websockets` | Live streaming quotes in the **Stocks** ticker & desktop widget |
| `qt6-positioning` | Geolocation support in **Weather & Prayer Times** |
| `qt6-multimedia` | Live hover/arrow video previews in **MoeWalls** & **Local Live Walls** |

### 2. Optional Feature Dependencies (Install Only What You Use)

Every extra feature degrades gracefully if its tool is missing — pick only the ones you want:

| Feature | Arch (`pacman`) Packages | AUR (`yay` / `paru`) | Service / Setup Notes |
|---|---|---|---|
| **MoeWalls & Live Video Wallpapers** | `ffmpeg` `curl` `imagemagick` | `mpvpaper` | Required to play video wallpapers & extract thumbnails/proxies |
| **MPV Overlay Video Player (`Super+G`)** | `mpv` `yt-dlp` `kdialog` *(or `zenity`)* | — | `yt-dlp` only needed for YouTube/web URLs |
| **Unified Lyrics & Live Captions** | `yt-dlp` `ffmpeg` `pipewire-pulse` | `livecaptions` *(ASR)*, `songrec` *(optional Shazam)* | Unified lyrics work without `livecaptions`; `livecaptions` adds offline April ASR |
| **Phone Integration (KDE Connect + scrcpy)** | `kdeconnect` `python-gobject` `android-tools` `scrcpy` `wl-clipboard` `avahi` `python-pillow` | `python-pyaxmlparser` *(optional APK icons)* | Enable `avahi-daemon` for wireless ADB discovery |
| **Tailnet & Taildrop** | `tailscale` `openssh` `curl` `kdialog` *(or `zenity`)* | — | `sudo systemctl enable --now tailscaled` and `sudo tailscale set --operator=$USER`; opt-in via Settings |
| **Enhanced VPN & Wi-Fi** | `networkmanager` `kdialog` *(or `zenity`)* | — | WireGuard is native; install NM plugins (e.g. `networkmanager-openvpn`, `networkmanager-openconnect`) for other protocols |
| **Advanced Paste (`Super+Shift+V`)** | `wl-clipboard` `ydotool` | — | `systemctl --user enable --now ydotool` (or configure `pressPasteCommand`) |
| **Screenshot Editor & Recording** | `grim` `slurp` `wl-clipboard` `imagemagick` `wf-recorder` | — | Mostly already in `illogical-impulse`; `wf-recorder` for screen recording |
| **Desktop Utilities** | `grim` `python-pillow` `python-numpy` `python-evdev` | — | `pillow`+`numpy` only needed for Screen Ruler edge snapping if not using `qscrow-core`; `evdev` + `input` group only for touchpad tap ripples |
| **GPU, ZRAM, Disk & Performance HUD** | `pciutils` `util-linux` `nvidia-utils` *(NVIDIA only)* `mangohud` *(optional FPS)* | — | `nvidia-smi`/NVML for NVIDIA GPUs; AMD/Intel read sysfs automatically |
| **Connected Devices & Screen Time Widgets** | `upower` `python` *(or `rust` for `qscrow-core`)* | — | `upower` for wireless peripheral batteries; accelerated natively by `qscrow-core` when built |
| **PipeWire Audio & Bluetooth** | `pipewire-pulse` `wireplumber` `bluez` `bluez-utils` | — | `pactl` powers the Devices tab & peak meter; `bluez` powers fallback |
| **Peel Mode (`Super + Alt + P`)** | `grim` `wl-clipboard` `uv` *(optional for AI cutouts)* | — | Run `~/.config/quickshell/qscrow/scripts/peel/install-models.sh` once to install `onnxruntime` + MobileSAM & RMBG-1.4 (~74 MB) |

<details>
<summary><strong>⚡ Copy-paste Arch install blocks (All Recommended Extras)</strong></summary>

```bash
# Core + recommended pacman packages for all qscrow features
sudo pacman -S --needed \
  qt6-websockets qt6-positioning qt6-multimedia \
  mpv ffmpeg yt-dlp imagemagick curl wf-recorder \
  kdeconnect python-gobject android-tools scrcpy avahi \
  tailscale openssh ydotool \
  python-pillow python-numpy python-evdev \
  pciutils pipewire-pulse bluez bluez-utils kdialog

# Optional AUR packages (live video wallpapers + offline Live Captions ASR + Shazam)
yay -S --needed mpvpaper livecaptions songrec
```

> [!TIP]
> If you enable **Tailnet**, grant your user operator access once so the sidebar can toggle Tailscale and switch exit nodes without password prompts:
> ```bash
> sudo systemctl enable --now tailscaled
> sudo tailscale set --operator="$USER"
> ```

</details>

---

## 🎨 Community Presets

Share your whole desktop with one button, or try someone else's in a click.

**[end4-pCpresets](https://github.com/pctrade/end4-pCpresets)** is the upstream-compatible community gallery for this shell. Open **Dashboard → Presets**, pick a preset and press **Download** to try it or **Install** to keep it. Made your own? Press **Upload**, choose a screenshot and it is sent for you with one click.

- 🔒 **Private by design:** nothing is collected from you — the shell only reads public files from GitHub.
- 🧹 **Clean exports:** personal paths, keys, and commands are stripped before anything is shared.
- ✅ **Automated checks:** every preset is verified automatically before appearing in the gallery.

[Browse the gallery](https://github.com/pctrade/end4-pCpresets) · [How to share yours](https://github.com/pctrade/end4-pCpresets#share-your-preset)

---

## ⚡ Installation

> [!NOTE]
> `qscrow` lives in its own isolated config directory (`~/.config/quickshell/qscrow`) — it does **not** overwrite your existing `ii` setup.

```bash
# 1. Install mandatory Qt6 modules (Arch Linux)
sudo pacman -S --needed qt6-websockets qt6-positioning qt6-multimedia

# 2. Clone into Quickshell's config directory
cd ~/.config/quickshell/
git clone https://github.com/ImmortalCrow/qscrow.git

# 3. Launch qscrow
killall qs 2>/dev/null; qs -c qscrow > /dev/null 2>&1 & disown
```

### 🦀 Build optional Rust accelerator (`qscrow-core`, recommended)

`qscrow` ships an optional zero-dependency Rust binary (`rust/qscrow-core`) that compiles offline in ~15 seconds and transparently accelerates hot-path helpers & background daemons (zero external crates, auto-detected at startup):

- **Launcher** tab completions, `/path` file search, media search, clipboard classification, Spotify history, and Firefox/Zen browser-history smart suggestions via `dlopen("libsqlite3.so.0")` (`50–85×` faster cold-start)
- **Performance HUD & Multi-GPU** (`perf-monitor` + `gpu-usage`: native `dlopen` NVML + AMD/Intel sysfs, laptop dGPU runtime PM respect, MangoHud CSV tailer, network/ping — zero `bash`/`nvidia-smi` fork storms)
- **Direct Hyprland UNIX socket daemons** (`rainbow-borders`, `cursor-stream` for Find My Mouse — zero `hyprctl` forks per frame)
- **Screen Ruler** pixel edge detection (`grim -t ppm`), **Desktop Widget** smart placement (`least-busy-region`), and **Screen Translator** `text-color` detection (no Pillow/NumPy/OpenCV needed)
- **Icon theme** path resolution, **Screen Time** tracker, **Connected Devices** list/event monitor, **Floating window** tracker, and **Touchpad tap ripple** (`evdev` `ioctl`, no `python-evdev` needed)
- **Wallpaper thumbnails** (`thumbgen`, same freedesktop cache hashes as the Python version), **auto scheme detection** (`scheme-for-image`, no OpenCV/venv needed), **fast Material 3 theming** (`apply-colors`, eliminating wallpaper/preset switching lag), and **real-time audio BPM detection** (`beat-tracker` for BPM-synced Bongo Cat, with automatic `cava` QML fallback)
- **Crash watchdog (optional):** `scripts/quickshell-watchdog.sh` supervises `qs -c qscrow` with automatic recovery and crash-loop protection.

```bash
# Optional — requires rust/cargo (`sudo pacman -S --needed rust`)
./scripts/build-rust.sh   # installs scripts/bin/qscrow-core (~1 MB, auto-detected at startup)
```

If `scripts/bin/qscrow-core` is not built, `services/CoreBinary.qml` automatically falls back to the bundled Python scripts with zero configuration.

### 🔄 Sync from a local development clone (optional)

If you edit a separate Git clone outside `~/.config/quickshell/`, use the bundled sync script to mirror changes cleanly into `~/.config/quickshell/qscrow` (excluding `.git/` and `__pycache__/`):

```bash
./scripts/sync-quickshell.sh --dry-run  # preview changes
./scripts/sync-quickshell.sh            # deploy repo -> ~/.config/quickshell/qscrow
```

### 🔧 Set `qscrow` as your default shell (optional)

**Hyprland-Lua** (`~/.config/hypr/hyprland/variables.lua`):

```lua
hl.env("qsConfig", "qscrow")
```

**Standard `hyprland.conf`:**

```ini
env = qsConfig, qscrow
```

### ⚙️ Settings keybind

**Hyprland-Lua:**

```lua
hl.bind("SUPER + escape", hl.dsp.global("quickshell:settingsToggle"), {description = "Toggle settings"})
```

**Standard `hyprland.conf`:**

```ini
bind = Super, Escape, global, quickshell:settingsToggle
```

> [!TIP]
> After editing your Hyprland config, run `hyprctl reload`. Settings is an overlay panel, so close it with the same keybind or `Escape` (not `Super + Q`).

---

## ❓ FAQ

### How do I see all my keybinds?
Press **`Super + /`** to open the standalone **Cheatsheet** overlay (showing your live Hyprland keybinds, Timetable, and Periodic Table), or open Overview (`Super`) and type `<`.

### How do I search Settings?
Open Overview (`Super`) and either type any setting/keyword directly (e.g. `wallpaper`, `bar`, `blur`) or click the dedicated **Settings** gear pill on the search bar to browse every Settings page and filter options live.

### Do I need API keys for Weather, Prayer Times, Stocks, News, or MoeWalls?
**No** — all five work completely out of the box with zero API keys. Optional keys (OpenWeather, Finnhub, NewsAPI, GNews, Wallhaven) are only needed if you want higher limits or private feeds.

---

## 🙏 Credits

Huge thanks to the people whose work made `qscrow` possible:

- **[@pctrade](https://github.com/pctrade)** — for creating [end4-pC](https://github.com/pctrade/end4-pC), the base fork of `illogical-impulse` that `qscrow` is built upon 🙌
- **[@end-4](https://github.com/end-4)** — for creating the original [dots-hyprland](https://github.com/end-4/dots-hyprland) / `illogical-impulse` shell — an absolute masterpiece of a dotfiles project 🫡
- **[@rusnakdima](https://github.com/rusnakdima)** — for sharing his [end4-pC](https://github.com/rusnakdima/end4-pC) fork, which inspired and contributed several features and improvements ✨
- **[@rubberpirate](https://github.com/rubberpirate)** — for [end4-enhanced](https://github.com/rubberpirate/end4-enhanced), the source of the Performance HUD overlay, Connected Devices & Screen Time desktop widgets, and Liquid Notification Bubbles 💧
- **[@Satoxyan](https://github.com/Satoxyan)** — for [expressive-pC](https://github.com/Satoxyan/expressive-pC), which inspired and contributed Floating Desktop Lyrics, Blurred Clock Text, Lockscreen Media Player, Bar Pomodoro/Record indicators, Phone Webcam & Mic, Quick Accent Picker, Multi-Instance desktop media widgets, and Zerochan RSS Booru support ✨
- **[@soramanew](https://github.com/soramanew) & [caelestia-dots/shell](https://github.com/caelestia-dots/shell)** — for inspiring and providing assets/designs for BPM-synced Bongo Cat, Kuru Kuru session mascot, Dino empty state, Rotating M3-shape radial cover visualiser, Wallpaper-blurred auto-hiding visualiser, Window Inspector, Recordings Browser, Liquid Battery Tank, GPU wallpaper transition shaders, Smart Idle Auto-Inhibit, Status Toasts, and Lockscreen Fetch Card 🌌
- **[@LuYishan-4](https://github.com/LuYishan-4)** — for [caelestia-dots-kde](https://github.com/LuYishan-4/caelestia-dots-kde) and [caelestia-kde-plugins](https://github.com/LuYishan-4/caelestia-kde-plugins), the source of the Bad Apple wallpaper cutout shader (`badapple.frag` + `nutrition` toggle), liftable pizza-thinking Shimeji Cat (`shimeji-cat`), Dino/Kuru Runner sprites, Greeter GIFs, Notification sound pack, GitHub Activity, Desktop Icons, Auto-GameMode targets, Bluetooth Auto-Reconnect, Solar theme scheduling, Show Desktop, and Hex/Slice wallpaper views 🍎🐱🦖
- **[@JaKooLit](https://github.com/JaKooLit)** — for [Hyprland-Dots](https://github.com/JaKooLit/Hyprland-Dots), which inspired the Quake Dropdown Terminal, ImageMagick Wallpaper Effects, Lo-Fi Radio & Local Beats player, Per-Window Keyboard Layout memory, Laptop Hardware quick toggles (Airplane Mode, Touchpad, Keyboard Backlight), Multi-Monitor Profiles, Live Tiling Layout switcher (`Dwindle ↔ Master`), Force-Kill action, Animated Rainbow Borders, and extra Hyprland animation presets 🌈📻💻
- **[@omacom](https://github.com/omacom) / [Omarchy](https://github.com/omacom/omarchy)** — for inspiring Quick Countdown Reminders, Pop-Out Sticky PiP windows, Retro / Matrix Quickshell Screensaver, Terminal-in-CWD spawning, Live System Font Switcher, and standalone Firefox/Zen frameless Web App support ⏱️🖥️✨
- **[@HyDE-Project](https://github.com/HyDE-Project/HyDE)** — for inspiring Live Hyprland GPU Screen Shaders (`decoration:screen_shader`), Unified Desktop Workflow modes (*Power Saver, Focus, Game Mode, Presentation*), Unicode & Nerd Font Glyph Picker, Clipboard Favorites, Smart Low-Battery Auto Power Saver, and the opt-in Safe Close Guard (`dontkillsteam`) 🎨⚡🛡️
- **[@mylinuxforwork](https://github.com/mylinuxforwork) / [ML4W](https://github.com/mylinuxforwork/dotfiles)** — for inspiring Automated Wallpaper Slideshow, System Maintenance & Shell Health Check, and Quick Dock visibility/pin shortcuts 🖼️🗂️🛠️
- **[@NeshHari](https://github.com/NeshHari) / [Kazahana](https://github.com/NeshHari/Kazahana)** — for inspiring the Shabon Soap Bubble wallpaper view, Shibuki accent splash burst, Uneri liquid oil-ring visualizer, translucent Living Reactive Wallpaper overlays, Utakata live math/unit scratchpad, Screenshot Editor Step Numbers / Spotlight / Loupe / Pretty Backdrop, Clipboard Privacy Guard & WebP shrink, Timed Do Not Disturb, Ukiyo color scheme, seasonal ambient particles (Sakura / Bubbles / Fireflies / Leaves), and Suikin procedural water-drop micro UI audio 🫧🌸💧
- **[@diegoMalagrida](https://github.com/diegoMalagrida) / [pocket-dots](https://github.com/diegoMalagrida/pocket-dots)** — for inspiring macOS-style Stage Manager workspace stacks, the BlueZ D-Bus pairing agent (`bt-agent`), 30-day frecency app ranking (with [Impasto](https://github.com/andreumassanet/impasto)), the Pixel Colony cellular wallpaper transition shader, Remote-Access Mode (`remote-mode`), the rootless Battery Discharge & CPU Power Report, interactive Peel Mode (MobileSAM + RMBG-1.4 die-cut stickers & 3D corner wallpaper curl), and the Pokémon trainer concept 🎒🔋✂️
- **[@P3DROVFX](https://github.com/P3DROVFX)** — for [ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx), used as the reference for the phone integration feature 📱
- **[@gh0stzk](https://github.com/gh0stzk)** — for providing the weather API integration that made the weather widget possible 🙌
- **[@StarS2112](https://github.com/StarS2112)** — for showcasing `end4-pC` 🙌
- **[@simeulinuxkaliaiwr](https://github.com/simeulinuxkaliaiwr)** — for shader transitions 🎨

---

<div align="center">

Made with ❤️ by **[@ImmortalCrow](https://github.com/ImmortalCrow)** — feel free to fork and make it your own

</div>
