<div align="center">

# 💠 qscrow

### *Material 3 Expressive Quickshell — 为 Hyprland 全面增强的定制桌面*

<p>
  <a href="https://hyprland.org"><img src="https://img.shields.io/badge/Hyprland-Wayland-00B4D8?style=for-the-badge&logo=linux&logoColor=white" alt="Hyprland" /></a>
  <a href="https://quickshell.outfoxxed.me"><img src="https://img.shields.io/badge/Quickshell-Qt6%20QML-41CD52?style=for-the-badge&logo=qt&logoColor=white" alt="Quickshell Qt6" /></a>
  <a href="https://github.com/pctrade/end4-pC"><img src="https://img.shields.io/badge/Base-pctrade%2Fend4--pC-7C4DFF?style=for-the-badge&logo=github&logoColor=white" alt="Base pctrade/end4-pC" /></a>
  <a href="https://archlinux.org"><img src="https://img.shields.io/badge/Arch-Linux-1793D1?style=for-the-badge&logo=archlinux&logoColor=white" alt="Arch Linux" /></a>
</p>

**基于 [pctrade/end4-pC](https://github.com/pctrade/end4-pC) 深度定制的 Quickshell 配置**  
*（[end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) / `illogical-impulse` 的下游分支）*  
由 **[@ImmortalCrow](https://github.com/ImmortalCrow)** 维护

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

</div>

---

## 🎬 演示视频

<p align="center">
  <a href="https://www.youtube.com/watch?v=o0Vsh7eVchs">
    <img src="https://github.com/user-attachments/assets/0c4345d7-42b5-47f2-b1af-e6f22ef7938a" alt="Material 3 Expressive x Linux" width="85%" style="border-radius: 12px; box-shadow: 0px 10px 30px rgba(0,0,0,0.5);" />
  </a>
</p>

## 📸 界面截图

<div align="center">

| 🎵 歌词 | 🖼️ 在线壁纸 |
|:---:|:---:|
| ![Screenshot 1](screenshots/1.png) | ![Screenshot 2](screenshots/2.png) |
| 🪟 桌面小组件 | 🔧 Hyprland 配置 |
| ![Screenshot 5](screenshots/5.png) | ![Screenshot 6](screenshots/6.png) |
| ⚙️ 可定制状态栏 | ✨ 更多特性 |
| ![Screenshot 3](screenshots/3.png) | ![Screenshot 4](screenshots/4.png) |

</div>

---

## 🚀 相比 `pctrade/end4-pC` 新增的全部功能（共 21 项）

`qscrow` 在完整兼容上游预设的同时，在 [pctrade/end4-pC](https://github.com/pctrade/end4-pC) 基础上集成了 **21 项增强功能**：

| 分类 | 功能 | 亮点 |
|---|---|---|
| 🌐 **资讯与网络** | **天气自动定位 & 礼拜时间** | 免密钥 IP 定位链、AlAdhan + 离线天文回退、倒计时与音频提醒 |
| 🌐 **资讯与网络** | **实时行情栏 & 桌面股票组件** | Yahoo Finance (WS/REST) + Binance Spot/Alpha + DexScreener，`1D–1Y` 交互图表 |
| 🌐 **资讯与网络** | **新闻 & 自选股头条** | 10 大分类 + 自选股同步（状态栏、左侧边栏、桌面小组件，零 API 密钥） |
| 🌐 **资讯与网络** | **手机互联 (KDE Connect & scrcpy)** | 通知回复、短信、MPRIS、SFTP、远程命令、无线 ADB、投屏录屏与虚拟屏 Android 应用启动器 |
| 🌐 **资讯与网络** | **Tailnet (Tailscale) & Taildrop** | 可选侧边栏、出口节点切换、SSH 快捷终端、`~/Tailnet` 文件收件箱 |
| 🌐 **资讯与网络** | **NetworkManager VPN 增强** | 支持 12 种协议导入、原生 WireGuard、状态栏 `vpn_lock` 图标、自动防自连 |
| 🎬 **媒体与壁纸** | **MoeWalls 在线动态壁纸 & 视频壁纸升级** | 免密钥搜索/悬停预览/后台 4K 转码应用、本地视频列表、`ffmpeg` 缩略图与 4K60 代理 |
| 🎬 **媒体与壁纸** | **统一多源歌词 & 实时字幕 *(Beta)*** | 多源歌词 + 共享 `-0.5s`/`+0.5s` 时轴微调 + `Super + G` 离线 April ASR 字幕回退 |
| 🎬 **媒体与壁纸** | **MPV 浮层视频播放器** | `Super + G` 懒加载原生 `mpv`（画质 EQ、缩放、字幕、关闭后无边框纯观看模式） |
| 🎬 **媒体与壁纸** | **PipeWire 音频重构 & 电平表** | `pactl` 设备管理标签、实时峰值电平表、统一 MPRIS 解析、EasyEffects 原生旁路 |
| ⚡ **启动器与效率** | **Overview 分类标签、补全与紧凑表情网格** | 8 个分类胶囊、纯图标表情网格、剪贴板媒体预览、可用的 Links 与 Settings 标签 |
| ⚡ **启动器与效率** | **原生截图标注编辑器 & 录屏修复** | `Super + Shift + S` 分离直接复制与标注画布（画笔/箭头/图形/文字/马赛克）+ HiDPI 录屏修复 |
| ⚡ **启动器与效率** | **可搜索窗口切换器 (`Alt + Tab`)** | 带实时预览、工作区标签、即时筛选与松键确认的可视化窗口切换 |
| ⚡ **启动器与效率** | **独立快捷键速查表 (`Super + /`)** | 实时解析 Hyprland 快捷键（可读 `Vol +`/`Play` 标签 + Super 自定义图标）、可编辑/每周重复/支持 `.ics` 导入的课程表、元素周期表 |
| ⚡ **启动器与效率** | **紧凑浮动高级粘贴 (`Super + Shift + V`)** | 光标旁玻璃菜单，数字键 `1–9` 一键格式化文本/JSON/代码块/大小写/AI 转换 |
| 🛠️ **实用工具与硬件** | **桌面实用浮层** | 像素吸附屏幕标尺 (`Super+Shift+U`)、查找鼠标光环 (`Super+Alt+U`)、点击波纹 (`Super+Ctrl+U`)、右侧栏开关冬雪浮层 |
| 🛠️ **实用工具与硬件** | **GPU、ZRAM 与去重磁盘监控** | 多 GPU (NVIDIA + AMD/Intel) 占用/显存/温度、ZRAM、Btrfs 子卷去重磁盘统计 |
| 🛠️ **实用工具与硬件** | **RivaTuner 风格性能监控浮层** | `Super + G` 四角吸附 HUD（CPU/GPU/显存/网络与可选 MangoHud 帧率统计） |
| 🛠️ **实用工具与硬件** | **外设电量 & 屏幕使用时间组件** | 原生 Material 3 玻璃卡片，展示 `upower` 外设电量与 24 小时应用使用时长 |
| 🛠️ **实用工具与硬件** | **液滴流体通知气泡** | 可选 Material You 主题液滴通知（从顶部栏中心岛或屏幕角落弹出，悬停暂停倒计时） |
| 🛠️ **实用工具与硬件** | **Wi-Fi 操作、BlueZ 容错与 XKB 菜单** | Wi-Fi 搜索/查看密码/断开/忘记、BlueZ D-Bus 自动恢复、点击式 XKB 键盘布局菜单 |

---

## ⌨️ 常用快捷键一览

| 快捷键 | 功能 |
|---|---|
| `Super` | Overview 与分类搜索（All / Apps / Links / Commands / Settings / Emojis / Clipboard / Media） |
| `Super + /` | 独立速查表（快捷键、课程表、元素周期表） |
| `Alt + Tab` / `Alt + Shift + Tab` | 可搜索窗口切换器（`Ctrl + Alt + Tab` 固定打开） |
| `Super + Shift + S` | 区域截图（直接复制或进入标注编辑器） |
| `Super + Shift + V` | 紧凑高级粘贴菜单（`1–9` 转换） |
| `Super + G` | 浮层小组件（实时字幕、MPV 视频播放器等） |
| `Super + Ctrl + T` | 壁纸选择器（本地、Live walls、MoeWalls、Wallhaven 等） |
| `Super + Shift + U` | 屏幕标尺 |
| `Super + Alt + U` | 查找鼠标位置 |
| `Super + Ctrl + U` | 切换鼠标点击波纹 |
| `Super + Escape` | 打开 / 关闭设置面板 |

---

## 📦 额外依赖说明（除 `end-4/dots-hyprland` 外）

> [!IMPORTANT]
> 本配置基于 **[end-4/dots-hyprland](https://github.com/end-4/dots-hyprland)（`illogical-impulse`）**。以下仅列出**在此之外需要额外安装的软件包**。

### 1. 必装依赖（启动时无条件加载）

```bash
sudo pacman -S --needed qt6-websockets qt6-positioning qt6-multimedia
```

### 2. 按功能选装依赖（用哪个装哪个）

| 功能 | Arch (`pacman`) 软件包 | AUR (`yay`) | 服务 / 说明 |
|---|---|---|---|
| **MoeWalls & 动态视频壁纸** | `ffmpeg` `curl` `imagemagick` | `mpvpaper` | 播放视频壁纸与生成缩略图/代理 |
| **MPV 浮层播放器** | `mpv` `yt-dlp` `kdialog` *（或 `zenity`）* | — | `yt-dlp` 仅用于播放网络视频链接 |
| **统一歌词 & 实时字幕** | `yt-dlp` `ffmpeg` `pipewire-pulse` | `livecaptions`, `songrec` | 纯歌词无需 `livecaptions`；需要离线语音识别时再装 |
| **手机互联（含摄像头 / 麦克风）** | `kdeconnect` `python-gobject` `android-tools` `scrcpy` `wl-clipboard` `avahi` `python-pillow` `v4l-utils` | `python-pyaxmlparser`, `v4l2loopback-dkms` | 无线 ADB 需 `avahi-daemon`，虚拟摄像头需加载 `v4l2loopback` |
| **Quick Accent 重音选择器** | `wtype` | — | 通过 `qs -c qscrow ipc call accent ...` 输入重音字符 |
| **Tailnet & Taildrop** | `tailscale` `openssh` `curl` `kdialog` *（或 `zenity`）* | — | 启用 `tailscaled` 并执行 `sudo tailscale set --operator=$USER` |
| **VPN & Wi-Fi 增强** | `networkmanager` `kdialog` *（或 `zenity`）* | — | 原生支持 WireGuard，其他协议需安装对应 NM 插件 |
| **高级粘贴** | `wl-clipboard` `ydotool` | — | 自动粘贴需运行 `ydotoold` |
| **截图标注 & 录屏** | `grim` `slurp` `wl-clipboard` `imagemagick` `wf-recorder` | — | 录屏依赖 `wf-recorder` |
| **桌面实用浮层** | `grim` `python-pillow` `python-numpy` `python-evdev` | — | 标尺吸附需 `pillow`+`numpy`；触控板波纹需 `evdev` 与 `input` 组 |
| **GPU / ZRAM / 磁盘监控** | `pciutils` `util-linux` `nvidia-utils` *（仅 NVIDIA）* | — | AMD/Intel 通过 sysfs 自动读取 |
| **PipeWire 音频与蓝牙** | `pipewire-pulse` `wireplumber` `bluez` `bluez-utils` | — | `pactl` 驱动设备页与电平表 |

---

## ⚡ 安装方式

```bash
# 1. 安装必装 Qt6 模块（Arch Linux）
sudo pacman -S --needed qt6-websockets qt6-positioning qt6-multimedia

# 2. 克隆到独立目录（不会覆盖你现有的 ii 配置）
cd ~/.config/quickshell/
git clone https://github.com/ImmortalCrow/qscrow.git

# 3. 启动 qscrow
killall qs 2>/dev/null; qs -c qscrow > /dev/null 2>&1 & disown
```

如从本地开发目录同步到运行目录：

```bash
./scripts/sync-quickshell.sh --dry-run
./scripts/sync-quickshell.sh
```

若想设为默认 Shell，请将 Hyprland 环境变量 `qsConfig` 设为 `qscrow`，并为 `quickshell:settingsToggle` 绑定 `Super + Escape`，随后执行 `hyprctl reload`。

---

## 🙏 致谢

衷心感谢促成 `qscrow` 的各位开发者：

- **[@pctrade](https://github.com/pctrade)** — 创建了 [end4-pC](https://github.com/pctrade/end4-pC)，`qscrow` 正是基于此 `illogical-impulse` 分支构建 🙌
- **[@end-4](https://github.com/end-4)** — 创建了原始的 [dots-hyprland](https://github.com/end-4/dots-hyprland) / `illogical-impulse` Shell 🫡
- **[@rusnakdima](https://github.com/rusnakdima)** — 分享了他的 [end4-pC](https://github.com/rusnakdima/end4-pC) 分支，为多项功能与改进提供了重要参考 ✨
- **[@rubberpirate](https://github.com/rubberpirate)** — 提供了性能监控 HUD、外设电量与屏幕使用时间组件及液滴通知气泡的来源 [end4-enhanced](https://github.com/rubberpirate/end4-enhanced) 💧
- **[@Satoxyan](https://github.com/Satoxyan)** — 提供了桌面歌词、磨砂时钟、锁屏媒体播放器、顶栏番茄钟/录屏胶囊、手机摄像头/麦克风、Quick Accent、多实例桌面图片/贴纸及 Zerochan Booru 修复的灵感与源码参考 [expressive-pC](https://github.com/Satoxyan/expressive-pC) ✨
- **[@P3DROVFX](https://github.com/P3DROVFX)** — 提供了 [ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx)，作为手机互联功能的重要参考 📱
- **[@gh0stzk](https://github.com/gh0stzk)** — 提供了天气 API 集成 🙌
- **[@StarS2112](https://github.com/StarS2112)** — 展示了 `end4-pC` 🙌
- **[@simeulinuxkaliaiwr](https://github.com/simeulinuxkaliaiwr)** — 提供了着色器过渡效果 🎨

---

<div align="center">

用 ❤️ 制作 by **[@ImmortalCrow](https://github.com/ImmortalCrow)** — 欢迎自由分支并打造属于你自己的版本

</div>
