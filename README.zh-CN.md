<div align="center">

# 💠 qscrow

**基于 [pctrade/end4-pC](https://github.com/pctrade/end4-pC) 定制的 Quickshell 配置**  
*（[end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) / illogical-impulse 的下游分支）*  
由 **[@ImmortalCrow](https://github.com/ImmortalCrow)** 定制并维护

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md)

</div>

---

## 🎬 展示

<p align="center">
  <a href="https://www.youtube.com/watch?v=o0Vsh7eVchs">
    <img src="https://github.com/user-attachments/assets/0c4345d7-42b5-47f2-b1af-e6f22ef7938a" alt="Material 3 Expressive x Linux" width="85%" style="border-radius: 12px; box-shadow: 0px 10px 30px rgba(0,0,0,0.5);" />
  </a>
</p>

---

## 📸 截图

<div align="center">

| 🎵 歌词 | 🖼️ 在线壁纸 |
|:---:|:---:|
| ![截图 1](screenshots/1.png) | ![截图 2](screenshots/2.png) |
| 🪟 桌面小组件 | 🔧 Hyprland 配置 |
| ![截图 5](screenshots/5.png) | ![截图 6](screenshots/6.png) |
| ⚙️ 可配置的状态栏 | ✨ 以及更多功能 |
| ![截图 3](screenshots/3.png) | ![截图 4](screenshots/4.png) |

</div>

---

## ✨ 定制功能

`qscrow` 在 [pctrade/end4-pC](https://github.com/pctrade/end4-pC) 的基础上集成了八项定制功能：

### 🕌 天气自动定位与伊斯兰礼拜时间

- **功能说明：** 当 GPS/GeoClue 不可用时，为天气服务增加了 HTTPS 优先的自动 IP 地理定位回退链（`ipwho.is` → `ipapi.co` → `geojs.io` → `ip-api.com`，每 30 分钟刷新一次），自动补充城市、国家、坐标和时区。通过 **AlAdhan API** 提供每日伊斯兰礼拜时间（`Fajr`、`Sunrise`、`Dhuhr`、`Asr`、`Maghrib`、`Isha`），支持覆盖 20 多个国家的区域计算方法自动选择、**离线天文算法回退**、带提前 5 分钟提醒缓冲的下一场礼拜实时倒计时、12/24 小时制切换以及音频提醒（freedesktop 音效主题、合成回退提示音或自定义音频文件）。
- **使用位置：** 状态栏 **Weather** 弹窗（实时位置徽章、下一场礼拜倒计时和 6 格礼拜时间网格）；可在 **Settings → Services → Weather** 中配置自动定位/手动城市及单位，并在 `~/.config/illogical-impulse/config.json` 的 `prayerTimes`（`Config.options.prayerTimes`）中配置礼拜时间开关、提醒开关、提前提醒分钟数、12/24 小时制、自定义提示音和计算方法（`enable`、`enableAlerts`、`reminderBufferMinutes`、`use12HourFormat`、`customSoundPath`、`methodId`）。
- **依赖与 API 说明：** **无需额外 API 密钥即可开箱即用**（IP 定位与 AlAdhan 均免密钥，天文计算支持离线运行，OpenWeatherMap 使用内置共享默认密钥；如遇限流可在 Shell 密钥环中可选配置 `apiKeys.openweather`）。需要 `QtPositioning`（`qt6-positioning`，启动必需）、`curl`，以及 `pw-play` / `paplay` / `ffplay` 用于音频提醒。

### 📈 实时股票行情栏与桌面股票小组件

- **功能说明：** 使用 **Yahoo Finance**（WebSocket 与 REST）及 **Binance Spot/Alpha**（带 **DexScreener** 回退）为股票、ETF、加密货币和 Binance Alpha/bStocks 提供实时行情与交互式历史走势图（`1D`、`5D`、`1M`、`6M`、`1Y`，支持悬停十字准星）。支持最多固定 **3 个活跃标的**、自定义自选列表、热门预设与内联代码搜索。
- **使用位置：**
  - **状态栏：** `Stock Ticker` 小组件（趋势图标、精简或完整代码、涨跌幅、滚轮切换自选标的），带交互式图表与切换弹窗。
  - **桌面：** 可调整大小的 `Stocks` 小组件（支持 `1x1`、`1x2`、`2x2`、`2x3` 吸附尺寸），内置交互式图表和内联搜索。
  - **设置：** 在 **Bar → Bar layout** 中添加到状态栏，在 **Bar → Stock Ticker** 中自定义样式，在 **Desktop → Desktop widgets** 中开关桌面卡片。
- **依赖与 API 说明：** **无需任何 API 密钥**（公开行情源）。需要 `QtWebSockets`（`qt6-websockets`，启动必需）以启用实时流式报价，以及 `curl`。

### 📰 新闻与股票头条

- **功能说明：** 聚合 10 个分类（`Business`、`Markets`、`Tech`、`Health`、`Selected Stocks`、`Top`、`World`、`Science`、`Sports`、`Entertainment`）的新闻头条，并提供自动与已固定 `Stocks` 标的（或自定义代码）同步的多标的股票新闻。后端采用 Python 抓取脚本（`scripts/news/news.py`），支持本地磁盘缓存（`~/.cache/quickshell/news`）、按数据源区分的 HTTP 429 限流退避以及离线/过期缓存回退。
- **使用位置：**
  - **左侧边栏：** `News` 标签页，包含分类标签、实时关注股票报价与头条卡片、即时搜索过滤及离线/限流状态提示。
  - **状态栏：** `News Ticker` 轮播头条小组件，附带分类和股票徽章及交互式弹窗。
  - **桌面：** 可调整大小的 `News` 小组件（支持 `1x2`、`1x3`、`2x2`、`2x3`、`3x3` 布局）。
  - **设置：** 在 **Interface → Left Sidebar** 中启用侧边栏标签，在 **Interface → News** 中配置数据源/分类/标的同步及状态栏/桌面开关，在 **Bar → News Ticker** 中调整轮播与宽度（或通过 **Bar → Bar layout** 与 **Desktop → Desktop widgets** 放置小组件）。
- **依赖与 API 说明：** **零 API 密钥开箱即用**，默认通过公开 RSS 源（Google News、CNBC、BBC、NPR、ESPN）、Yahoo Finance 和 Hacker News 获取资讯。也可选配 **Finnhub**、**NewsAPI** 或 **GNews** 密钥，通过环境变量（`FINNHUB_API_KEY`、`NEWSAPI_KEY` / `NEWS_API_KEY`、`GNEWS_API_KEY`）或 Shell 密钥环（`KeyringStorage`）提供。仅依赖 Python 3 标准库（`python3`）。

### 📱 手机互联（KDE Connect 与 scrcpy 投屏/应用）

- **功能说明：** 将 Android 设备控制集成到桌面 Shell（参考了 [P3DROVFX/ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx)），包含 **KDE Connect**（支持回复/清除的分组通知、手机 MPRIS 实时媒体控制、电量显示与低电量提醒、联系人同步与短信、响铃寻机、推送 URL/文本、拖拽传文件、SFTP 浏览以及将 Shell 操作暴露给手机的 Run Commands）和 **ADB / `scrcpy`**（有线与无线 ADB，支持 mDNS 自动发现和可选 `5555` 端口固定、独立投屏与录屏、带 APK 图标提取的虚拟显示 Android 应用启动器以及远程键盘输入）。
- **使用位置：** **Left Sidebar → Phone** 标签页（默认启用；包含设备头部、快捷操作、媒体卡片、通知列表、底部投屏/录屏/无线 ADB 控制栏，以及滑出式 **Contacts**、**Android Apps**、**scrcpy**、**Keyboard**、**Settings** 和 **Missing Dependencies** 安装引导视图）。可在 **Settings → Interface → Left Sidebar → Phone**（`sidebar.phone.enable`）中开关该标签页。
- **依赖项：**
  - **KDE Connect：** `kdeconnect`（`kdeconnect-cli`）、Python `PyGObject`（`gi`）、`busctl`、`gdbus`（用于 Run Commands）、`notify-send`。
  - **投屏、应用与无线 ADB：** `adb`、`scrcpy`、`wl-copy`，以及可选的 `avahi`（`avahi-browse` 用于无线发现）和 `pyaxmlparser` / `Pillow`（APK 图标解析）。

### 🕸️ Tailnet（Tailscale）与 Taildrop 收件箱

- **功能说明：** 在左侧边栏中新增可选的 **Tailnet** 页面，支持 Tailscale 连接开关（`tailscale up`/`down`）、在线/总设备计数、密钥过期预警（`<= 14` 天）、operator 权限提示（`sudo tailscale set --operator=$USER`）、交互式出口节点切换（自动禁用离线出口节点）、节点上下线通知、可展开设备卡片（系统图标、Tailscale IP、直连/中继/上次在线状态、收发流量统计、展开自动 Ping、复制 IP、Ping、记住各主机登录用户的交互式终端 SSH 与 terminfo 传递、Taildrop 发送文件），以及可折叠的 **Taildrop** 收件箱面板（通过 `tailscaled` 本地 Unix 套接字监听待接收文件，支持单文件或全部接收至 `~/Tailnet`）。
- **使用位置：** 默认关闭（未启用时无后台轮询）。可在 **Settings → Interface → Left Sidebar → Enable Tailnet**（`sidebar.tailnet.enable`）中开启，随后进入 **Left Sidebar → Tailnet**。
- **依赖项：** `tailscale`（需运行 `tailscaled`）、`curl`、`ssh`、`kdialog` 或 `zenity`、`notify-send`。

### 🔒 增强版 NetworkManager VPN 控制

- **功能说明：** 强化了 Shell 的 NetworkManager VPN 集成：在状态栏 `SystemIcons` 中增加启动即同步的 `vpn_lock` 实时指示图标，同时支持 **Android** 与 **Classic** 快捷开关面板，提供支持 **12 种协议** 的导入选择器（`WireGuard`、`OpenVPN`、`OpenConnect`、`vpnc`、`Fortinet SSLVPN`、`Libreswan`、`strongSwan`、`L2TP`、`PPTP`、`SSTP`、`Iodine`、`SSH`）并具备 `kdialog`/`zenity` 回退、导入后自动禁用 `connection.autoconnect no`、内联错误提示栏、活跃接口显示（`Connected · wg0`）、逐项加载动画与开关、二次确认删除、`Disconnect all`，以及在 VPN 状态切换时自动触发 `Stocks` 行情恢复。
- **使用位置：** 右侧边栏快捷开关（**Classic** 或 **Android** 样式——左键切换或在无配置时打开导入弹窗，右键/菜单按钮管理配置文件），连接后状态栏 `SystemIcons` 会自动显示锁形图标。
- **依赖项：** `nmcli`（`networkmanager`）、`kdialog` 或 `zenity`，以及非 WireGuard 协议对应的 NetworkManager VPN 插件（WireGuard 原生支持）。

### 💬 统一歌词与实时字幕浮层（Beta 测试版）

- **功能说明：** 升级了 `qscrow` 共享的 `LyricsService` + `Lyrics` 组件，并提供惰性、固定后才启动的 `Super + G` 紧凑 3 行实时字幕浮层：
  - **统一多源歌词（无需 `livecaptions` 或音频采集）：** 媒体弹出卡片、桌面媒体小组件、左侧边栏媒体播放器与 Dashboard 媒体页现已共享同一套无 ASR 多源解析链路——离线本地歌词优先（`rox` `.lrc` / 只读 `library.db`、MPRIS `xesam:asText`、本地 `file://` 同名 `.lrc` 与 `ffprobe` 内嵌标签）、在线同步歌词（LRCLIB / Boidu，带严格歌手与时长校验）、通过 `yt-dlp` 获取的 YouTube 英文与自动翻译字幕、本地视频 `.srt`/`.vtt`/内嵌字幕、纯文本歌词按时长平滑推进、AMV/混音/循环曲目的模糊匹配与循环同步、拖拽进度条即时重同步，以及跨界面共享的**歌词时间微调控制**（`Delay -0.5s`、`Sync`、`Advance +0.5s`，在实时字幕、媒体卡片、桌面小组件、左侧边栏与 Dashboard 之间实时同步单曲偏移并立即重同步）。
  - **实时字幕浮层（`Super + G`）：** 直接复用共享歌词缓存避免重复拉取；在检索歌词期间保持离线 April ASR（`livecaptions` / `libaprilasr.so` + `parec`）作为**非阻塞实时回退**（6 秒超时上限），待歌词或视频字幕就绪后再干净停止 ASR（0% CPU / 0 MB 模型内存）。同时支持 `mpv` IPC 实时字幕、纯文本/循环歌词的短时热 ASR 漂移对齐、可选的 Shazam（`songrec`）识曲回退、**Force Live Captions** 强制字幕开关、桌面音频/麦克风切换、暂停/继续、字号调节、自然句首大写（带实时 `UPPERCASE` 切换）、脏话过滤、一键复制最后一行、可滚动会话历史、多模型切换以及内联缺失依赖安装引导。
- **使用位置：**
  - **统一歌词：** 直接内置于状态栏媒体弹出卡片、桌面 `Media` 小组件、**Left Sidebar → Media** 与 **Dashboard → Media**（无需安装 `livecaptions` 即可开箱即用）。
  - **实时字幕浮层：** 按 `Super + G` → 点击浮层任务栏上的 **Live Captions**（`closed_caption`）图标 → 固定小组件即可启动（未固定或暂停时保持完全空闲，0% CPU / 0 MB 内存）。
- **依赖项：**
  - **统一歌词与视频字幕：** `python3`（仅使用标准库），以及可选的 `yt-dlp`（YouTube 字幕）和 `ffmpeg` / `ffprobe`（音频/视频内嵌歌词与字幕轨）。
  - **实时字幕 ASR（可选）：** AUR 包 `livecaptions`（`yay -S livecaptions`，提供 `/usr/bin/livecaptions`、`libaprilasr.so` 及 `.april` 模型）、`parec`（`pipewire-pulse` / `libpulse`），以及可选的 `songrec`（按需启用的 Shazam 回退）。

### 🎬 MPV 浮层视频播放器

- **功能说明：** 在 `Super + G` 浮层中新增严格惰性启动的真实 **`mpv`** 视频播放器（空闲或关闭时零后台 `mpv`/辅助进程），通过专用 `mpv` IPC 套接字控制：
  - **打开 `Super + G` 时提供完整 `mpv` 控制：** 支持打开本地文件（`kdialog`/`zenity`）、加载在线流或 YouTube 链接（`yt-dlp`）、直接拖放视频文件或外挂 `.srt`/`.ass`/`.vtt` 字幕、自由拖拽与调整尺寸、画面比例/填充模式（`Fit`、`Fill`、`Stretch`、`16:9`、`4:3`）与尺寸预设（`480×270`、`640×360`、`960×540`、`Match Video`）、**视频缩放**（`-3.0..4.0` 及 `0` 键复位）、**X/Y 独立缩放**（`0.25×–4×`）、**X/Y 画面平移**、**画面均衡器 EQ**（`1`–`8` 对比度/亮度/伽马/饱和度及复位）、旋转（`0°–270°`）、水平翻转、透明度调节（`30%–100%`）、倍速播放（`0.25×–4×`）、逐帧步进、单曲循环与 A-B 区间循环、音量（`0–150%`）与静音、音轨/字幕轨切换与字幕延迟微调、硬解（HWDec）/反交错开关，以及**原生 `mpv` 快捷键**（打开 `Super + G` 时带简短 OSD 提示）。
  - **关闭 `Super + G` 时进入纯净仅观看模式：** 加载视频时自动固定；按下 `Super + G` 关闭浮层后，所有控制条、标题栏、边框、缩放手柄和输入交互会完全消失，仅保留无边框纯净视频画面且零跳动。
- **使用位置：** 按 `Super + G` → 点击浮层任务栏上的 **Video Player**（`movie`）图标 → 打开本地文件、粘贴链接或拖入视频开始播放，随后按 `Super + G` 即可无干扰观看。
- **依赖项：** `mpv`（可选——未安装时显示内联提示）、`python3`（仅使用标准库）、`kdialog` 或 `zenity`（文件选择器），以及可选的 `yt-dlp`（用于播放 YouTube/网络链接）。

---

## 🎨 社区预设

一键分享你的整个桌面，也可以一键试用别人的。

**[end4-pCpresets](https://github.com/pctrade/end4-pCpresets)** 是兼容上游的社区预设库。打开 **Dashboard → Presets**，选择预设后点击 **Download** 试用，或点击 **Install** 永久保存。想分享自己的？点击 **Upload**，选择一张截图即可一键提交。首次使用时会自动打开终端安装 [GitHub CLI](https://cli.github.com)（`gh`）并登录，大约耗时一分钟；如果跳过该步骤，Shell 会打开 GitHub 页面供你直接拖入文件夹。改变主意了？点击 **Remove from gallery** 即可撤回你分享的预设。

- 🔒 **注重隐私：** 不会收集你的任何数据，Shell 只读取 GitHub 上的公开文件。
- 🧹 **导出已清理：** 分享前会移除个人路径、密钥和命令。
- ✅ **每个预设都会自动检查：** 首次提交的作者由人工审核，受信任的作者在通过检查后会自动合并。
- 👤 **你的预设归你所有：** 只有分享该预设的作者才能修改或删除它。

[浏览预设库](https://github.com/pctrade/end4-pCpresets) · [如何分享你的预设](https://github.com/pctrade/end4-pCpresets#share-your-preset)

---

## ⚡ 安装

> [!NOTE]
> `qscrow` 会独立管理自己的配置文件夹（`~/.config/quickshell/qscrow`），**不会**覆盖或修改任何现有设置。不过，它要求已安装并正在运行 [illogical-impulse](https://github.com/end-4/dots-hyprland)，且必须安装 Qt6 QML 模块 **`qt6-websockets`** 与 **`qt6-positioning`**（启动时会无条件加载）。

```bash
# 必需的 Qt6 前置依赖（Arch Linux 示例）
sudo pacman -S --needed qt6-websockets qt6-positioning

cd ~/.config/quickshell/
git clone https://github.com/ImmortalCrow/qscrow.git
killall qs 2>/dev/null; qs -c qscrow > /dev/null 2>&1 & disown
```

### 🔄 从本地克隆同步（可选）

如果你在 `~/.config/quickshell/` 之外维护了单独的仓库工作副本，可以使用内置同步脚本将更改干净地镜像到 `~/.config/quickshell/qscrow`（自动排除 `.git/` 和 Python 字节码缓存）：

```bash
./scripts/sync-quickshell.sh --dry-run  # 预览变更
./scripts/sync-quickshell.sh            # 同步到 ~/.config/quickshell/qscrow
```

### 🔧 设为默认 shell（可选）

如果你喜欢它，并希望它默认加载以取代 `ii`：

**Hyprland-Lua**（`~/.config/hypr/hyprland/variables.lua`）：将这一行

```lua
hl.env("qsConfig", "ii")
```

改为：

```lua
hl.env("qsConfig", "qscrow")
```

**标准 `hyprland.conf`**（`~/.config/hypr/hyprland.conf` 或环境变量配置文件）：

```ini
env = qsConfig, qscrow
```

> [!TIP]
> 保存后，重启 Hyprland 或运行 `hyprctl reload` 即可应用更改。

---

### ⚙️ 设置快捷键

要打开设置面板，请将以下内容添加到 Hyprland 配置中：

**Hyprland-Lua：**

```lua
hl.bind("SUPER + escape", hl.dsp.global("quickshell:settingsToggle"), {description = "Toggle settings"})
```

**标准 `hyprland.conf`：**

```ini
bind = Super, Escape, global, quickshell:settingsToggle
```

> [!NOTE]
> 设置是一个覆盖面板，而不是普通窗口，因此 `Super + Q` 无法将其关闭。请使用同一个快捷键进行切换，或按 `Escape`。

---

## ❓ 常见问题

### 如何查看我的快捷键？

打开启动器（`SUPER`）并输入 `<`，即可查看完整的已配置快捷键列表。

### 为什么设置面板里没有搜索栏？

它不需要单独的搜索栏——启动器已经负责这项功能。打开启动器（`SUPER`）并直接输入你要查找的内容（例如 `wallpaper`、`bar`、`blur`），它会匹配设置页面名称与分区关键词并直接跳转到对应的设置页面。

---

## 🙏 致谢

衷心感谢促成此项目的人们：

- **[@pctrade](https://github.com/pctrade)** — 创建了 [end4-pC](https://github.com/pctrade/end4-pC)，`qscrow` 正是基于此 illogical-impulse 分支构建 🙌
- **[@end-4](https://github.com/end-4)** — 创建了原始的 [dots-hyprland](https://github.com/end-4/dots-hyprland) / illogical-impulse shell。这个 dotfiles 项目堪称杰作 🫡
- **[@rusnakdima](https://github.com/rusnakdima)** — 分享了他的 [end4-pC](https://github.com/rusnakdima/end4-pC) 分支，为多项功能与改进提供了重要参考 ✨
- **[@P3DROVFX](https://github.com/P3DROVFX)** — 提供了 [ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx)，作为手机互联功能的重要参考 📱
- **[@gh0stzk](https://github.com/gh0stzk)** — 提供了天气 API 集成，让天气小组件得以实现 🙌
- **[@StarS2112](https://github.com/StarS2112)** — 展示了 `end4-pC` 🙌
- **[@simeulinuxkaliaiwr](https://github.com/simeulinuxkaliaiwr)** — 提供了部分着色器过渡效果 🎨

---

<div align="center">

用 ❤️ 制作——欢迎自由分支并打造属于你自己的版本

</div>
