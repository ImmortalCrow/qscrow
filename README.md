<div align="center">

# 💠 qscrow

**A customized Quickshell setup based on [pctrade/end4-pC](https://github.com/pctrade/end4-pC)**  
*(a fork of [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) / illogical-impulse)*  
Customized and maintained by **[@ImmortalCrow](https://github.com/ImmortalCrow)**

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md)

</div>

---

## 🎬 Showcase

<p align="center">
  <a href="https://www.youtube.com/watch?v=o0Vsh7eVchs">
    <img src="https://github.com/user-attachments/assets/0c4345d7-42b5-47f2-b1af-e6f22ef7938a" alt="Material 3 Expressive x Linux" width="85%" style="border-radius: 12px; box-shadow: 0px 10px 30px rgba(0,0,0,0.5);" />
  </a>
</p>

---

## 📸 Screenshots

<div align="center">

| 🎵 Lyrics | 🖼️ Online Wallpapers |
|:---:|:---:|
| ![Screenshot 1](screenshots/1.png) | ![Screenshot 2](screenshots/2.png) |
| 🪟 Desktop Widgets | 🔧 Hyprland Configs |
| ![Screenshot 5](screenshots/5.png) | ![Screenshot 6](screenshots/6.png) |
| ⚙️ Configurable Bar | ✨ And More |
| ![Screenshot 3](screenshots/3.png) | ![Screenshot 4](screenshots/4.png) |

</div>

---

## ✨ Custom Features

`qscrow` adds eight integrated features on top of [pctrade/end4-pC](https://github.com/pctrade/end4-pC):

### 🕌 Weather Auto-Location & Islamic Prayer Times

- **What it does:** Enhances the weather service with an automatic HTTPS-first IP geolocation fallback chain (`ipwho.is` → `ipapi.co` → `geojs.io` → `ip-api.com`, refreshed every 30 minutes) whenever GPS/GeoClue is unavailable, enriching city, country, coordinates, and timezone. Adds daily Islamic prayer times (`Fajr`, `Sunrise`, `Dhuhr`, `Asr`, `Maghrib`, `Isha`) via the **AlAdhan API** with automatic regional calculation method selection across 20+ countries, an **offline astronomical fallback**, a live next-prayer countdown with a 5-minute early reminder buffer, 12h/24h formatting, and audio alerts (freedesktop sound themes, synthesized fallback tone, or a custom sound file).
- **Where to find it:** Bar **Weather** popup (live location badge, next-prayer countdown, and 6-chip prayer grid); configure auto-location/manual city and units under **Settings → Services → Weather**, and customize prayer times (`enable`, `enableAlerts`, `reminderBufferMinutes`, `use12HourFormat`, `customSoundPath`, `methodId`) under `prayerTimes` (`Config.options.prayerTimes`) in `~/.config/illogical-impulse/config.json`.
- **Dependencies & API notes:** **Works out of the box with no extra API keys** (IP geolocation and AlAdhan are keyless, astronomical calculation works offline, and OpenWeatherMap uses a shared default key — you can optionally set `apiKeys.openweather` in the shell keyring if rate-limited). Requires `QtPositioning` (`qt6-positioning`, mandatory at startup), `curl`, and `pw-play` / `paplay` / `ffplay` for audio alerts.

### 📈 Live Stock Ticker & Desktop Stocks Widget

- **What it does:** Streams live market quotes and interactive historical charts (`1D`, `5D`, `1M`, `6M`, `1Y` with hover crosshair) for equities, ETFs, crypto, and Binance Alpha/bStocks using **Yahoo Finance** (WebSocket & REST) and **Binance Spot/Alpha** with **DexScreener** fallback. Supports pinning up to **3 active symbols**, a customizable watchlist, popular presets, and inline symbol search.
- **Where to find it:**
  - **Bar:** `Stock Ticker` widget (trend icon, compact or full symbol, % change, scroll-wheel watchlist cycling) with an interactive chart & switcher popup.
  - **Desktop:** Resizable `Stocks` widget (`1x1`, `1x2`, `2x2`, `2x3` snap sizes) with interactive chart and inline search.
  - **Settings:** Add to the bar in **Bar → Bar layout**, customize in **Bar → Stock Ticker**, and toggle the desktop card under **Desktop → Desktop widgets**.
- **Dependencies & API notes:** **Zero API keys required** (public feeds). Requires `QtWebSockets` (`qt6-websockets`, mandatory at startup) for live streaming quotes and `curl`.

### 📰 News & Stock Headlines

- **What it does:** Aggregates headlines across 10 categories (`Business`, `Markets`, `Tech`, `Health`, `Selected Stocks`, `Top`, `World`, `Science`, `Sports`, `Entertainment`) plus dedicated multi-ticker stock news automatically synced with your pinned `Stocks` symbols (or a custom ticker). Backed by a Python fetcher (`scripts/news/news.py`) with local disk caching (`~/.cache/quickshell/news`), per-provider HTTP 429 rate-limit backoff, and offline/stale-cache fallback.
- **Where to find it:**
  - **Left Sidebar:** `News` tab with category chips, live tracked-stock quote & headline card, instant search filter, and offline/rate-limit indicators.
  - **Bar:** `News Ticker` rotating headline widget with category & stock badges and an interactive popup.
  - **Desktop:** Resizable `News` widget (`1x2`, `1x3`, `2x2`, `2x3`, `3x3` layouts).
  - **Settings:** Enable the sidebar tab in **Interface → Left Sidebar**, configure provider/category/ticker sync and bar/desktop toggles in **Interface → News**, and tune bar rotation/width in **Bar → News Ticker** (or place widgets via **Bar → Bar layout** and **Desktop → Desktop widgets**).
- **Dependencies & API notes:** **Works out of the box with zero API keys** via public RSS feeds (Google News, CNBC, BBC, NPR, ESPN), Yahoo Finance, and Hacker News. Optional **Finnhub**, **NewsAPI**, or **GNews** keys can be supplied via environment variables (`FINNHUB_API_KEY`, `NEWSAPI_KEY` / `NEWS_API_KEY`, `GNEWS_API_KEY`) or stored in the shell keyring (`KeyringStorage`). Uses Python 3 standard library only (`python3`).

### 📱 Phone Integration (KDE Connect & scrcpy Mirror/Apps)

- **What it does:** Brings Android device control into the shell (inspired by [P3DROVFX/ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx)) with **KDE Connect** (grouped notifications with reply/dismiss, live phone MPRIS media controls, battery indicator with low-battery alerts, contacts sync & SMS, ring/find phone, push URL/text, drag-and-drop file sharing, SFTP browse, and Run Commands exposing shell actions to your phone) and **ADB / `scrcpy`** (wired & wireless ADB with mDNS auto-discovery and optional port `5555` pinning, standalone screen mirroring & recording, virtual-display Android App Launcher with APK icon extraction, and remote keyboard input).
- **Where to find it:** **Left Sidebar → Phone** tab (enabled by default; device header, quick actions, media card, notifications, Screen Mirror/Record/Wireless ADB footer, plus slide-over **Contacts**, **Android Apps**, **scrcpy**, **Keyboard**, **Settings**, and **Missing Dependencies** install-guide views). Toggle the tab under **Settings → Interface → Left Sidebar → Phone** (`sidebar.phone.enable`).
- **Dependencies:**
  - **KDE Connect:** `kdeconnect` (`kdeconnect-cli`), Python `PyGObject` (`gi`), `busctl`, `gdbus` (for Run Commands), `notify-send`.
  - **Mirroring, Apps & Wireless ADB:** `adb`, `scrcpy`, `wl-copy`, plus optional `avahi` (`avahi-browse` for wireless discovery) and `pyaxmlparser` / `Pillow` (APK icons).

### 🕸️ Tailnet (Tailscale) & Taildrop Inbox

- **What it does:** Adds an opt-in **Tailnet** page to the Left Sidebar with a Tailscale connect/disconnect toggle (`tailscale up`/`down`), online/total peer counter, key-expiry warnings (`<= 14` days), operator-permission guidance (`sudo tailscale set --operator=$USER`), interactive exit-node pill switcher (disabling offline exit nodes), peer reachability notifications, expandable device cards (OS icon, Tailscale IP, Direct/Relay/Last Seen status, RX/TX transfer totals, auto-ping on expand, Copy IP, Ping, interactive terminal SSH with per-host remembered usernames and terminfo handoff, and Taildrop send), plus a collapsible **Taildrop** inbox panel polling `tailscaled`'s local Unix socket for incoming files into `~/Tailnet` with single-file or Receive All actions.
- **Where to find it:** Opt-in (disabled by default so non-Tailscale users have zero background polling). Enable under **Settings → Interface → Left Sidebar → Enable Tailnet** (`sidebar.tailnet.enable`), then open **Left Sidebar → Tailnet**.
- **Dependencies:** `tailscale` (with `tailscaled` running), `curl`, `ssh`, `kdialog` or `zenity`, and `notify-send`.

### 🔒 Enhanced NetworkManager VPN Controls

- **What it does:** Upgrades the shell's NetworkManager VPN integration with a live `vpn_lock` status icon in the bar (`SystemIcons`) backed by startup and network-change refresh, both **Android** and **Classic** quick-panel toggles, a **12-protocol** VPN import picker (`WireGuard`, `OpenVPN`, `OpenConnect`, `vpnc`, `Fortinet SSLVPN`, `Libreswan`, `strongSwan`, `L2TP`, `PPTP`, `SSTP`, `Iodine`, `SSH`) with `kdialog`/`zenity` fallback, automatic `connection.autoconnect no` on imported profiles, inline error banners, active interface display (`Connected · wg0`), per-profile busy spinners/switches, two-step delete confirmation, `Disconnect all`, and automatic `Stocks` feed recovery on VPN state changes.
- **Where to find it:** Right Sidebar Quick Toggles (**Classic** or **Android** style — left-click to toggle or open setup when empty, right-click / menu button to manage profiles) and the bar's `SystemIcons` widget when connected.
- **Dependencies:** `nmcli` (`networkmanager`), `kdialog` or `zenity`, and the matching NetworkManager VPN plugin for non-WireGuard protocols (WireGuard is supported natively).

### 💬 Unified Lyrics & Live Captions Overlay *(Beta)*

- **What it does:** Upgrades `qscrow`'s shared `LyricsService` + `Lyrics` component and adds a lazy, pin-gated `Super + G` Live Captions overlay with a compact 3-line display:
  - **Unified Multi-Source Lyrics (no `livecaptions` or audio capture required):** Media flash cards, desktop media widgets, Left Sidebar media player, and Dashboard Media Page all share an ordered non-ASR resolver: instant offline local lyrics (`rox` `.lrc` / read-only `library.db`, MPRIS `xesam:asText`, local `file://` sidecar `.lrc` and `ffprobe` tags), synced online lyrics (LRCLIB / Boidu with strict artist & duration matching), YouTube English & auto-translated captions via `yt-dlp`, local video `.srt`/`.vtt`/embedded subtitles, strict plain lyrics pacing, and fuzzy AMV/remix/loop search with loop cycling, instant seek resync, and **shared Lyrics Timing Controls** (`Delay -0.5s`, `Sync`, `Advance +0.5s` with shared per-track offset & instant cross-surface resync across Live Captions, flash cards, desktop widgets, Left Sidebar, and Dashboard).
  - **Live Captions Overlay (`Super + G`):** Reuses the shared lyrics cache without duplicating fetches while running offline April ASR (`livecaptions` / `libaprilasr.so` + `parec`) as a **non-blocking live fallback** while fetching (6s timeout cap), stopping ASR cleanly (0% CPU / 0 MB model RAM) once a lyrics or subtitle source is ready. Also supports live `mpv` IPC subtitles, brief warm-ASR drift alignment for plain/looped lyrics, an optional opt-in Shazam (`songrec`) lookup hook, a **Force Live Captions** override toggle, Desktop/Mic switching, Pause/Resume, font sizing, normal sentence casing (with live `UPPERCASE` toggle), profanity filter, quick copy-last-line, scrollable session history, multi-model selection, and an inline missing-dependency guide.
- **Where to find it:**
  - **Unified Lyrics:** Built directly into media flash cards (bar popup), desktop `Media` widgets, **Left Sidebar → Media**, and **Dashboard → Media** (works out of the box without installing `livecaptions`).
  - **Live Captions Overlay:** Press `Super + G` → click the **Live Captions** (`closed_caption`) icon on the overlay taskbar → pin the widget to start (stays completely idle at 0% CPU / 0 MB RAM while unpinned or paused).
- **Dependencies:**
  - **Unified Lyrics & Video Subs:** `python3` (standard library only), plus optional `yt-dlp` (YouTube captions) and `ffmpeg` / `ffprobe` (embedded audio/video tags & subtitle tracks).
  - **Live Captions ASR (optional):** AUR package `livecaptions` (`yay -S livecaptions`, providing `/usr/bin/livecaptions`, `libaprilasr.so`, and `.april` models), `parec` (`pipewire-pulse` / `libpulse`), and optional `songrec` (opt-in Shazam fallback).

### 🎬 MPV Overlay Video Player

- **What it does:** Adds a strictly lazy, real **`mpv`** video player to the `Super + G` overlay (zero background `mpv` or helper processes when idle or closed) driven over a dedicated `mpv` IPC socket:
  - **Full `mpv` controls while `Super + G` is open:** Open local files (`kdialog`/`zenity`), load stream or YouTube URLs (`yt-dlp`), drag-and-drop media files or external `.srt`/`.ass`/`.vtt` subtitles directly onto the player, freely drag and resize dimensions, switch fit/aspect modes (`Fit`, `Fill`, `Stretch`, `16:9`, `4:3`) and size presets (`480×270`, `640×360`, `960×540`, `Match Video`), adjust **Video Zoom** (`-3.0..4.0` + explicit `0` reset), **Scale X/Y** (`0.25×–4×`), **Pan X/Y**, **Picture EQ** (`1`–`8` contrast, brightness, gamma, saturation + reset), rotation (`0°–270°`), horizontal flip, window opacity (`30%–100%`), playback speed (`0.25×–4×`), frame step, Loop File and A-B Loop, volume (`0–150%`) & mute, audio/subtitle tracks & subtitle delay, hardware decoding / deinterlacing, and **native `mpv` keyboard shortcuts** (with brief OSD feedback while `Super + G` is open).
  - **Pure watch-only mode when `Super + G` closes:** Automatically pins on media load so closing `Super + G` immediately strips away all controls, titlebar, borders, resize handles, and input — leaving only the clean borderless video on screen with zero visual jump.
- **Where to find it:** Press `Super + G` → click the **Video Player** (`movie`) icon on the overlay taskbar → open a file, paste a URL, or drop a video to play, then press `Super + G` to watch distraction-free.
- **Dependencies:** `mpv` (optional — shows an inline install notice if missing), `python3` (standard library only), `kdialog` or `zenity` (file picker), and optional `yt-dlp` (for YouTube/web URL playback).

---

## 🎨 Community Presets

Share your whole desktop with one button, or try someone else's in a click.

**[end4-pCpresets](https://github.com/pctrade/end4-pCpresets)** is the upstream-compatible community gallery for this shell. Open **Dashboard → Presets**, pick a preset and press **Download** to try it or **Install** to keep it. Made your own? Press **Upload**, choose a screenshot and it is sent for you with one click. The first time, a terminal opens to install the [GitHub CLI](https://cli.github.com) (`gh`) and sign you in, which takes a minute. If you skip that, the shell opens a GitHub page where you drag the folder in instead. Changed your mind? **Remove from gallery** takes your own preset back out.

- 🔒 **Private by design:** nothing is collected from you. The shell only reads public files from GitHub.
- 🧹 **Clean exports:** personal paths, keys and commands are removed before anything is shared.
- ✅ **Every preset is checked** automatically. First-time authors are reviewed by hand, and trusted authors are merged automatically once the check passes.
- 👤 **Yours stays yours:** only the person who shared a preset can change or remove it.

[Browse the gallery](https://github.com/pctrade/end4-pCpresets) · [How to share yours](https://github.com/pctrade/end4-pCpresets#share-your-preset)

---

## ⚡ Installation

> [!NOTE]
> `qscrow` manages its own configuration folder independently (`~/.config/quickshell/qscrow`) — it does **not** overwrite or modify any existing setup. However, it requires [illogical-impulse](https://github.com/end-4/dots-hyprland) to be installed and running, as well as the mandatory Qt6 QML modules **`qt6-websockets`** and **`qt6-positioning`** (loaded unconditionally at startup).

```bash
# Mandatory Qt6 prerequisites (Arch Linux example)
sudo pacman -S --needed qt6-websockets qt6-positioning

cd ~/.config/quickshell/
git clone https://github.com/ImmortalCrow/qscrow.git
killall qs 2>/dev/null; qs -c qscrow > /dev/null 2>&1 & disown
```

### 🔄 Sync from a local clone (optional)

If you keep a separate working copy of this repository outside `~/.config/quickshell/`, use the bundled sync script to mirror your changes cleanly into `~/.config/quickshell/qscrow` (excluding `.git/` and Python bytecode caches):

```bash
./scripts/sync-quickshell.sh --dry-run  # preview changes
./scripts/sync-quickshell.sh            # sync to ~/.config/quickshell/qscrow
```

### 🔧 Set as your default shell (optional)

If you like it and want it to load by default instead of `ii`:

**Hyprland-Lua** (`~/.config/hypr/hyprland/variables.lua`): change

```lua
hl.env("qsConfig", "ii")
```

to:

```lua
hl.env("qsConfig", "qscrow")
```

**Standard `hyprland.conf`** (`~/.config/hypr/hyprland.conf` or your env config):

```ini
env = qsConfig, qscrow
```

> [!TIP]
> After saving, restart Hyprland or run `hyprctl reload` to apply the change.

---

### ⚙️ Settings keybind

To open the settings panel, add this to your Hyprland config:

**Hyprland-Lua:**

```lua
hl.bind("SUPER + escape", hl.dsp.global("quickshell:settingsToggle"), {description = "Toggle settings"})
```

**Standard `hyprland.conf`:**

```ini
bind = Super, Escape, global, quickshell:settingsToggle
```

> [!NOTE]
> Settings is an overlay panel, not a regular window — `Super + Q` won't close it. Use the same keybind to toggle it or press `Escape`.

---

## ❓ FAQ

### How do I see my keybinds?

Open the launcher (`SUPER`) and type `<` — it'll show you the full list of configured keybinds.

### Why doesn't Settings have a search bar?

It doesn't need one — the launcher already does that job. Open the launcher (`SUPER`) and just type what you're looking for (e.g. `wallpaper`, `bar`, `blur`); it'll match against page names and section keywords and jump you straight to the right Settings page, so there's no need for a separate search inside Settings itself.

---

## 🙏 Credits

Huge thanks to the people who made this possible:

- **[@pctrade](https://github.com/pctrade)** — for creating [end4-pC](https://github.com/pctrade/end4-pC), the base fork of illogical-impulse that `qscrow` is built upon 🙌
- **[@end-4](https://github.com/end-4)** — for creating the original [dots-hyprland](https://github.com/end-4/dots-hyprland) / illogical-impulse shell. An absolute masterpiece of a dotfiles project 🫡
- **[@rusnakdima](https://github.com/rusnakdima)** — for sharing his [end4-pC](https://github.com/rusnakdima/end4-pC) fork, which inspired and contributed several features and improvements ✨
- **[@P3DROVFX](https://github.com/P3DROVFX)** — for [ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx), used as the reference for the phone integration feature 📱
- **[@gh0stzk](https://github.com/gh0stzk)** — for providing the weather API integration that made the weather widget possible 🙌
- **[@StarS2112](https://github.com/StarS2112)** — for showcasing `end4-pC` 🙌
- **[@simeulinuxkaliaiwr](https://github.com/simeulinuxkaliaiwr)** — for some shader transitions 🎨

---

<div align="center">

Made with ❤️ — feel free to fork and make it your own

</div>
