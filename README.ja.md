<div align="center">

# 💠 qscrow

### *Material 3 Expressive Quickshell — Hyprland のための多機能カスタムシェル*

<p>
  <a href="https://hyprland.org"><img src="https://img.shields.io/badge/Hyprland-Wayland-00B4D8?style=for-the-badge&logo=linux&logoColor=white" alt="Hyprland" /></a>
  <a href="https://quickshell.outfoxxed.me"><img src="https://img.shields.io/badge/Quickshell-Qt6%20QML-41CD52?style=for-the-badge&logo=qt&logoColor=white" alt="Quickshell Qt6" /></a>
  <a href="https://github.com/pctrade/end4-pC"><img src="https://img.shields.io/badge/Base-pctrade%2Fend4--pC-7C4DFF?style=for-the-badge&logo=github&logoColor=white" alt="Base pctrade/end4-pC" /></a>
  <a href="https://archlinux.org"><img src="https://img.shields.io/badge/Arch-Linux-1793D1?style=for-the-badge&logo=archlinux&logoColor=white" alt="Arch Linux" /></a>
</p>

**[pctrade/end4-pC](https://github.com/pctrade/end4-pC) をベースにしたカスタム Quickshell 設定**  
*（[end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) / `illogical-impulse` のフォーク派生）*  
メンテナンス：**[@ImmortalCrow](https://github.com/ImmortalCrow)**

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md)

</div>

---

## 🎬 ショーケース

<p align="center">
  <a href="https://www.youtube.com/watch?v=o0Vsh7eVchs">
    <img src="https://github.com/user-attachments/assets/0c4345d7-42b5-47f2-b1af-e6f22ef7938a" alt="Material 3 Expressive x Linux" width="85%" style="border-radius: 12px; box-shadow: 0px 10px 30px rgba(0,0,0,0.5);" />
  </a>
</p>

## 📸 スクリーンショット

<div align="center">

| 🎵 歌詞 | 🖼️ オンライン壁紙 |
|:---:|:---:|
| ![Screenshot 1](screenshots/1.png) | ![Screenshot 2](screenshots/2.png) |
| 🪟 デスクトップウィジェット | 🔧 Hyprland 設定 |
| ![Screenshot 5](screenshots/5.png) | ![Screenshot 6](screenshots/6.png) |
| ⚙️ カスタマイズ可能なバー | ✨ その他多数 |
| ![Screenshot 3](screenshots/3.png) | ![Screenshot 4](screenshots/4.png) |

</div>

---

## 🚀 `pctrade/end4-pC` に対する `qscrow` の追加機能（全 21 項目）

`qscrow` は上流プリセット互換を維持しながら、[pctrade/end4-pC](https://github.com/pctrade/end4-pC) に **21 の独自機能・強化**を追加しています：

| 分類 | 機能 | 概要 |
|---|---|---|
| 🌐 **情報・接続** | **天気自動位置取得 & 礼拝時刻** | キー不要の IP 位置推定チェーン、AlAdhan + オフライン天文計算、カウントダウン & 音声通知 |
| 🌐 **情報・接続** | **株価ティッカー & デスクトップウィジェット** | Yahoo Finance (WS/REST) + Binance Spot/Alpha + DexScreener、`1D–1Y` チャート |
| 🌐 **情報・接続** | **ニュース & 銘柄ヘッドライン** | 10 カテゴリ + 監視銘柄自動同期（バー・左サイドバー・デスクトップ、API キー不要） |
| 🌐 **情報・接続** | **スマホ連携 (KDE Connect & scrcpy)** | 通知返信・SMS・MPRIS・SFTP・コマンド実行、有線/無線 ADB、画面ミラーリング & Android アプリ起動 |
| 🌐 **情報・接続** | **Tailnet (Tailscale) & Taildrop** | オプトイン左サイドバー、出口ノード切替、SSH ランチャー、`~/Tailnet` 受信トレイ |
| 🌐 **情報・接続** | **NetworkManager VPN 強化** | 12 プロトコル対応インポータ、WireGuard ネイティブ、バー `vpn_lock`、自動再接続防止 |
| 🎬 **メディア・壁紙** | **MoeWalls ライブ壁紙 & 動画壁紙強化** | キー不要の MoeWalls 検索・ホバー再生・4K 変換ダウンロード、ローカル動画一覧・4K60 プロキシ |
| 🎬 **メディア・壁紙** | **統合歌詞 & ライブ字幕 *(Beta)*** | マルチソース歌詞 + 共通 `-0.5s`/`+0.5s` タイミング調整 + `Super + G` オフライン April ASR |
| 🎬 **メディア・壁紙** | **MPV オーバーレイ動画プレイヤー** | `Super + G` 遅延起動の本物の `mpv`（EQ・ズーム・字幕・枠なし視聴モード） |
| 🎬 **メディア・壁紙** | **PipeWire オーディオ刷新 & ピークメーター** | `pactl` デバイスタブ、リアルタイムピークメーター、MPRIS 統一管理、EasyEffects バイパス |
| ⚡ **ランチャー・撮影** | **Overview タブ・補完・コンパクト絵文字グリッド** | 8 カテゴリピル、アイコンのみの絵文字グリッド、クリップボードプレビュー、Links & Settings タブ |
| ⚡ **ランチャー・撮影** | **スクリーンショット注釈エディタ & 録画修正** | `Super + Shift + S` 即時コピーと編集（ペン・矢印・図形・文字・ぼかし）分離 + HiDPI 録画修正 |
| ⚡ **ランチャー・撮影** | **検索付きウィンドウ切替 (`Alt + Tab`)** | ライブプレビュー・ワークスペース表示・即時検索対応のビジュアル切替 |
| ⚡ **ランチャー・撮影** | **チートシートオーバーレイ (`Super + /`)** | Hyprland キーバインド（`Vol +` 等の見やすい表記 + Super カスタムアイコン）、編集・毎週繰り返し・`.ics` 取込対応の時間割、周期表 |
| ⚡ **ランチャー・撮影** | **コンパクト Advanced Paste (`Super + Shift + V`)** | カーソル付近の小型グラスメニュー、`1–9` キーでテキスト/JSON/コード/大文字小文字変換 |
| 🛠️ **ツール・QoL** | **デスクトップユーティリティ** | ピクセル吸着スクリーン定規 (`Super+Shift+U`)、マウス位置強調 (`Super+Alt+U`)、クリック波紋 (`Super+Ctrl+U`)、右サイドバー対応の雪オーバーレイ |
| 🛠️ **ツール・QoL** | **GPU・ZRAM・ディスク監視** | マルチ GPU (NVIDIA + AMD/Intel) 使用率/VRAM/温度、ZRAM、Btrfs 重複排除ディスク表示 |
| 🛠️ **ツール・QoL** | **RivaTuner 風パフォーマンス HUD** | `Super + G` 四隅スナップ対応 HUD（CPU/GPU/VRAM/通信・MangoHud FPS 対応） |
| 🛠️ **ツール・QoL** | **接続デバイス & スクリーンタイムウィジェット** | Material 3 統一デザインの `upower` 周辺機器バッテリー & 24 時間アプリ使用統計 |
| 🛠️ **ツール・QoL** | **リキッドドロップ通知バブル** | 設定で切替可能な Material You テーマの流体ドロップ通知（バー中央／四隅対応） |
| 🛠️ **ツール・QoL** | **Wi-Fi 操作・BlueZ 復旧・XKB メニュー** | Wi-Fi 検索/パスワード表示/切断/削除、BlueZ D-Bus フォールバック、クリック式 XKB 配列切替 |

---

## ⌨️ 主なショートカット

| ショートカット | 動作 |
|---|---|
| `Super` | Overview & カテゴリタブ検索（All / Apps / Links / Commands / Settings / Emojis / Clipboard / Media） |
| `Super + /` | チートシート（キーバインド・時間割・周期表） |
| `Alt + Tab` / `Alt + Shift + Tab` | 検索付きウィンドウ切替（`Ctrl + Alt + Tab` で固定） |
| `Super + Shift + S` | 範囲スクリーンショット（即時コピー / 注釈エディタ） |
| `Super + Shift + V` | コンパクト Advanced Paste（`1–9` 変換） |
| `Super + G` | オーバーレイウィジェット（ライブ字幕・MPV 動画プレイヤー） |
| `Super + Ctrl + T` | 壁紙セレクター（ローカル・Live walls・MoeWalls・Wallhaven など） |
| `Super + Shift + U` | スクリーン定規 |
| `Super + Alt + U` | マウスカーソル位置強調 |
| `Super + Ctrl + U` | クリック波紋オーバーレイ切替 |
| `Super + Escape` | 設定パネルの開閉 |

---

## 📦 必要なパッケージ（`end-4/dots-hyprland` 以外）

> [!IMPORTANT]
> [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland)（`illogical-impulse`）が導入済みであることを前提としています。以下は**それ以外に追加で必要なパッケージ**です。

### 1. 必須パッケージ（起動時に無条件で読み込み）

```bash
sudo pacman -S --needed qt6-websockets qt6-positioning qt6-multimedia
```

### 2. 機能別オプション依存（使う機能分だけ導入）

| 機能 | Arch (`pacman`) | AUR (`yay`) | 備考 |
|---|---|---|---|
| **MoeWalls & ライブ動画壁紙** | `ffmpeg` `curl` `imagemagick` | `mpvpaper` | 動画再生・サムネイル・プロキシ生成 |
| **MPV オーバーレイプレイヤー** | `mpv` `yt-dlp` `kdialog` *(または `zenity`)* | — | `yt-dlp` は URL 再生時のみ |
| **統合歌詞 & ライブ字幕** | `yt-dlp` `ffmpeg` `pipewire-pulse` | `livecaptions`, `songrec` | 歌詞表示のみなら `livecaptions` 不要 |
| **スマホ連携（カメラ / マイク含む）** | `kdeconnect` `python-gobject` `android-tools` `scrcpy` `wl-clipboard` `avahi` `python-pillow` `v4l-utils` | `python-pyaxmlparser`, `v4l2loopback-dkms` | 無線 ADB には `avahi-daemon`、仮想ウェブカメラには `v4l2loopback` |
| **Quick Accent ピッカー** | `wtype` | — | `qs -c qscrow ipc call accent ...` でアクセント記号入力 |
| **Tailnet & Taildrop** | `tailscale` `openssh` `curl` `kdialog` *(または `zenity`)* | — | `tailscaled` 有効化 & `sudo tailscale set --operator=$USER` |
| **VPN & Wi-Fi 強化** | `networkmanager` `kdialog` *(または `zenity`)* | — | WireGuard 以外は対応 NM プラグインを追加 |
| **Advanced Paste** | `wl-clipboard` `ydotool` | — | 自動貼付には `ydotoold` を起動 |
| **スクショ編集 & 録画** | `grim` `slurp` `wl-clipboard` `imagemagick` `wf-recorder` | — | 録画に `wf-recorder` |
| **デスクトップユーティリティ** | `grim` `python-pillow` `python-numpy` `python-evdev` | — | 定規吸着に `pillow`+`numpy`、タッチパッド波紋に `evdev` |
| **GPU・ZRAM・ディスク監視** | `pciutils` `util-linux` `nvidia-utils` *(NVIDIA のみ)* | — | AMD/Intel は sysfs 自動検出 |
| **オーディオ & Bluetooth** | `pipewire-pulse` `wireplumber` `bluez` `bluez-utils` | — | `pactl` と BlueZ フォールバック |

---

## ⚡ インストール

```bash
# 1. 必須 Qt6 モジュールを導入（Arch Linux）
sudo pacman -S --needed qt6-websockets qt6-positioning qt6-multimedia

# 2. 独立フォルダにクローン（既存の ii 設定は上書きしません）
cd ~/.config/quickshell/
git clone https://github.com/ImmortalCrow/qscrow.git

# 3. 起動
killall qs 2>/dev/null; qs -c qscrow > /dev/null 2>&1 & disown
```

ローカルの開発用クローンから同期する場合：

```bash
./scripts/sync-quickshell.sh --dry-run
./scripts/sync-quickshell.sh
```

デフォルトシェルにする場合は `qsConfig` を `qscrow` に変更し、`Super + Escape` に `quickshell:settingsToggle` を割り当てて `hyprctl reload` を実行してください。

---

## 🙏 クレジット

このプロジェクトを実現してくださった皆さまに心から感謝します：

- **[@pctrade](https://github.com/pctrade)** — `qscrow` のベースとなった `illogical-impulse` フォーク [end4-pC](https://github.com/pctrade/end4-pC) を作成 🙌
- **[@end-4](https://github.com/end-4)** — オリジナルの [dots-hyprland](https://github.com/end-4/dots-hyprland) / `illogical-impulse` シェルを作成 🫡
- **[@rusnakdima](https://github.com/rusnakdima)** — 多くの機能や改善の参考となった自身の [end4-pC](https://github.com/rusnakdima/end4-pC) フォークを公開 ✨
- **[@rubberpirate](https://github.com/rubberpirate)** — パフォーマンス HUD、接続デバイス & スクリーンタイムウィジェット、リキッド通知バブルの元となった [end4-enhanced](https://github.com/rubberpirate/end4-enhanced) を公開 💧
- **[@Satoxyan](https://github.com/Satoxyan)** — デスクトップ歌詞・ブラー時計・ロックスクリーンメディア・バー Pomodoro/録画・スマホカメラ/マイク・Quick Accent・マルチ画像/ステッカー・Zerochan 対応の元となった [expressive-pC](https://github.com/Satoxyan/expressive-pC) を公開 ✨
- **[@P3DROVFX](https://github.com/P3DROVFX)** — スマートフォン連携機能の参考にした [ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx) を公開 📱
- **[@gh0stzk](https://github.com/gh0stzk)** — 天気 API 連携を提供 🙌
- **[@StarS2112](https://github.com/StarS2112)** — `end4-pC` を紹介 🙌
- **[@simeulinuxkaliaiwr](https://github.com/simeulinuxkaliaiwr)** — シェーダートランジションを提供 🎨

---

<div align="center">

❤️ を込めて制作 by **[@ImmortalCrow](https://github.com/ImmortalCrow)** — 自由にフォークして楽しんでください

</div>
