<div align="center">

# 💠 qscrow

**[pctrade/end4-pC](https://github.com/pctrade/end4-pC) をベースにしたカスタム Quickshell 設定**  
*（[end-4/dots-hyprland](https://github.com/end-4/dots-hyprland) / illogical-impulse のフォーク派生）*  
**[@ImmortalCrow](https://github.com/ImmortalCrow)** がカスタマイズおよびメンテナンス

[English](README.md) | [简体中文](README.zh-CN.md) | [日本語](README.ja.md)

</div>

---

## 🎬 紹介動画

<p align="center">
  <a href="https://www.youtube.com/watch?v=o0Vsh7eVchs">
    <img src="https://github.com/user-attachments/assets/0c4345d7-42b5-47f2-b1af-e6f22ef7938a" alt="Material 3 Expressive x Linux" width="85%" style="border-radius: 12px; box-shadow: 0px 10px 30px rgba(0,0,0,0.5);" />
  </a>
</p>

---

## 📸 スクリーンショット

<div align="center">

| 🎵 歌詞 | 🖼️ オンライン壁紙 |
|:---:|:---:|
| ![スクリーンショット 1](screenshots/1.png) | ![スクリーンショット 2](screenshots/2.png) |
| 🪟 デスクトップウィジェット | 🔧 Hyprland の設定 |
| ![スクリーンショット 5](screenshots/5.png) | ![スクリーンショット 6](screenshots/6.png) |
| ⚙️ カスタマイズ可能なバー | ✨ その他の機能 |
| ![スクリーンショット 3](screenshots/3.png) | ![スクリーンショット 4](screenshots/4.png) |

</div>

---

## ✨ カスタム機能

`qscrow` は [pctrade/end4-pC](https://github.com/pctrade/end4-pC) の上に 8 つの統合機能を追加しています：

### 🕌 天気の自動位置情報取得とイスラム礼拝時刻

- **機能内容：** GPS/GeoClue が利用できない場合に、HTTPS 優先の自動 IP 位置情報フォールバックチェーン（`ipwho.is` → `ipapi.co` → `geojs.io` → `ip-api.com`、30 分ごとに更新）で都市・国・座標・タイムゾーンを自動補完します。さらに **AlAdhan API** による毎日のイスラム礼拝時刻（`Fajr`、`Sunrise`、`Dhuhr`、`Asr`、`Maghrib`、`Isha`）を追加し、20 カ国以上の地域別計算方式の自動選択、**オフライン天文学計算フォールバック**、5 分前リマインダー付きの次の礼拝カウントダウン、12 時間/24 時間表記、音声アラート（freedesktop サウンドテーマ、合成フォールバック音、またはカスタム音声ファイル）に対応します。
- **配置場所：** バーの **Weather** ポップアップ（現在地バッジ、次の礼拝カウントダウン、6 チップの礼拝時刻グリッド）。自動位置情報・手動都市・単位は **Settings → Services → Weather** で設定でき、礼拝時刻の各種設定（`enable`、`enableAlerts`、`reminderBufferMinutes`、`use12HourFormat`、`customSoundPath`、`methodId`）は `~/.config/illogical-impulse/config.json` の `prayerTimes`（`Config.options.prayerTimes`）で調整できます。
- **依存関係と API 備考：** **追加の API キーなしでそのまま動作**します（IP 位置情報と AlAdhan はキー不要で、天文学計算はオフラインでも動作し、OpenWeatherMap は共有デフォルトキーを使用します。レート制限に達した場合は、任意でシェルのキーリングに `apiKeys.openweather` を設定できます）。`QtPositioning`（`qt6-positioning`、起動時に必須）、`curl`、音声アラート用に `pw-play` / `paplay` / `ffplay` が必要です。

### 📈 リアルタイム株価ティッカーとデスクトップ株価ウィジェット

- **機能内容：** **Yahoo Finance**（WebSocket および REST）と **Binance Spot/Alpha**（**DexScreener** フォールバック付き）を利用し、株式・ETF・暗号資産・Binance Alpha/bStocks のリアルタイム気配値とインタラクティブな履歴チャート（`1D`、`5D`、`1M`、`6M`、`1Y`、ホバー時のクロスヘア付き）を表示します。最大 **3 つのアクティブ銘柄**のピン留め、カスタマイズ可能なウォッチリスト、人気プリセット、インライン銘柄検索に対応します。
- **配置場所：**
  - **バー：** `Stock Ticker` ウィジェット（トレンドアイコン、短縮/フルシンボル、騰落率、マウスホイールによるウォッチリスト切替）およびインタラクティブチャート＆切替ポップアップ。
  - **デスクトップ：** サイズ変更可能な `Stocks` ウィジェット（`1x1`、`1x2`、`2x2`、`2x3` のスナップサイズ）、インタラクティブチャートとインライン検索付き。
  - **設定：** **Bar → Bar layout** でバーに追加し、**Bar → Stock Ticker** でカスタマイズ、**Desktop → Desktop widgets** でデスクトップカードのオン/オフを切り替えられます。
- **依存関係と API 備考：** **API キー不要**（公開フィードを使用）。リアルタイムストリーミング用に `QtWebSockets`（`qt6-websockets`、起動時に必須）と `curl` が必要です。

### 📰 ニュースと銘柄ヘッドライン

- **機能内容：** 10 カテゴリー（`Business`、`Markets`、`Tech`、`Health`、`Selected Stocks`、`Top`、`World`、`Science`、`Sports`、`Entertainment`）のヘッドラインに加え、ピン留めした `Stocks` 銘柄（またはカスタム銘柄）と自動同期する複数銘柄ニュースを集約します。Python 製フェッチャー（`scripts/news/news.py`）によりローカルディスクキャッシュ（`~/.cache/quickshell/news`）、プロバイダー別 HTTP 429 レート制限バックオフ、オフライン/キャッシュフォールバックを備えています。
- **配置場所：**
  - **左サイドバー：** `News` タブ（カテゴリーチップ、追跡銘柄のリアルタイム株価＆ヘッドラインカード、即時検索フィルター、オフライン/レート制限インジケーター）。
  - **バー：** カテゴリーおよび銘柄バッジとインタラクティブポップアップを備えた `News Ticker` ローテーションヘッドラインウィジェット。
  - **デスクトップ：** サイズ変更可能な `News` ウィジェット（`1x2`、`1x3`、`2x2`、`2x3`、`3x3` レイアウト）。
  - **設定：** **Interface → Left Sidebar** でサイドバータブを有効化し、**Interface → News** でプロバイダー/カテゴリー/銘柄同期やバー・デスクトップ表示を設定、**Bar → News Ticker** でローテーション速度や幅を調整できます（配置は **Bar → Bar layout** および **Desktop → Desktop widgets**）。
- **依存関係と API 備考：** 公開 RSS フィード（Google News、CNBC、BBC、NPR、ESPN）、Yahoo Finance、Hacker News により **API キーなしでそのまま動作**します。任意で **Finnhub**、**NewsAPI**、**GNews** のキーを環境変数（`FINNHUB_API_KEY`、`NEWSAPI_KEY` / `NEWS_API_KEY`、`GNEWS_API_KEY`）またはシェルのキーリング（`KeyringStorage`）に設定可能です。Python 3 標準ライブラリのみ（`python3`）を使用します。

### 📱 スマートフォン連携（KDE Connect および scrcpy ミラーリング/アプリ）

- **機能内容：** [P3DROVFX/ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx) を参考に Android デバイス制御をシェルへ統合します。**KDE Connect**（返信/消去対応のグループ通知、スマホ MPRIS メディア操作、低バッテリー通知付きバッテリー表示、連絡先同期と SMS、端末呼び出し、URL/テキスト送信、ドラッグ＆ドロップファイル共有、SFTP ブラウズ、スマホからシェル操作を呼び出す Run Commands）と **ADB / `scrcpy`**（mDNS 自動検出と任意のポート `5555` 固定に対応した有線/無線 ADB、単体画面ミラーリング＆録画、APK アイコン抽出対応の仮想ディスプレイ Android アプリランチャー、リモートキーボード入力）を備えます。
- **配置場所：** **Left Sidebar → Phone** タブ（デフォルトで有効。デバイスヘッダー、クイックアクション、メディアカード、通知、画面ミラー/録画/無線 ADB フッターに加え、スライドオーバー式の **Contacts**、**Android Apps**、**scrcpy**、**Keyboard**、**Settings**、**Missing Dependencies** インストールガイド）。**Settings → Interface → Left Sidebar → Phone**（`sidebar.phone.enable`）でオン/オフを切り替えられます。
- **依存関係：**
  - **KDE Connect：** `kdeconnect`（`kdeconnect-cli`）、Python `PyGObject`（`gi`）、`busctl`、`gdbus`（Run Commands 用）、`notify-send`。
  - **ミラーリング・アプリ・無線 ADB：** `adb`、`scrcpy`、`wl-copy`、および任意の `avahi`（無線検出用 `avahi-browse`）と `pyaxmlparser` / `Pillow`（APK アイコン抽出）。

### 🕸️ Tailnet（Tailscale）と Taildrop 受信トレイ

- **機能内容：** 左サイドバーにオプトイン式の **Tailnet** ページを追加します。Tailscale 接続スイッチ（`tailscale up`/`down`）、オンライン/総デバイス数、鍵の有効期限警告（14 日以内）、operator 権限ガイド（`sudo tailscale set --operator=$USER`）、オフラインノードを自動無効化する出口ノード切替ピル、ピアのオンライン/オフライン通知、展開式デバイスカード（OS アイコン、Tailscale IP、Direct/Relay/最終接続表示、送受信量、展開時自動 Ping、IP コピー、Ping、ホスト別ユーザー名記憶と terminfo 引き継ぎ付きインタラクティブ SSH、Taildrop ファイル送信）に加え、`tailscaled` のローカル Unix ソケットから受信待ちファイルを取得して `~/Tailnet` へ個別/一括保存できる折りたたみ式 **Taildrop** 受信トレイを備えます。
- **配置場所：** デフォルト無効（無効時はバックグラウンドポーリングなし）。**Settings → Interface → Left Sidebar → Enable Tailnet**（`sidebar.tailnet.enable`）を有効化し、**Left Sidebar → Tailnet** から開きます。
- **依存関係：** `tailscale`（`tailscaled` 稼働中）、`curl`、`ssh`、`kdialog` または `zenity`、`notify-send`。

### 🔒 強化版 NetworkManager VPN コントロール

- **機能内容：** シェルの NetworkManager VPN 統合を強化し、起動時・ネットワーク変更時に同期されるバーの `vpn_lock` ステータスアイコン（`SystemIcons`）、**Android**／**Classic** 両クイックパネル対応トグル、`kdialog`/`zenity` フォールバック付きの **12 プロトコル**対応インポートピッカー（`WireGuard`、`OpenVPN`、`OpenConnect`、`vpnc`、`Fortinet SSLVPN`、`Libreswan`、`strongSwan`、`L2TP`、`PPTP`、`SSTP`、`Iodine`、`SSH`）、インポート後の自動 `connection.autoconnect no` 設定、インラインエラー表示、接続インターフェース表示（`Connected · wg0`）、プロファイル別スピナー＆スイッチ、2 段階削除確認、`Disconnect all`、および VPN 切替時の `Stocks` フィード自動復帰を追加します。
- **配置場所：** 右サイドバーのクイックトグル（**Classic**／**Android** スタイル。左クリックで切替または未登録時に設定ダイアログ表示、右クリック／メニューからプロファイル管理）および接続時のバー `SystemIcons`。
- **依存関係：** `nmcli`（`networkmanager`）、`kdialog` または `zenity`、および WireGuard 以外のプロトコルに対応する NetworkManager VPN プラグイン（WireGuard は標準対応）。

### 💬 統合歌詞＆ライブ字幕オーバーレイ（ベータ版）

- **機能内容：** `qscrow` 共通の `LyricsService` + `Lyrics` コンポーネントを強化し、ピン留め時のみ起動するコンパクトな 3 行表示の `Super + G` ライブ字幕オーバーレイを提供します：
  - **統合マルチソース歌詞（`livecaptions` や音声キャプチャ不要）：** メディアカード（バーポップアップ）、デスクトップメディアウィジェット、左サイドバーのメディアプレーヤー、Dashboard メディアページすべてが共通の非 ASR リゾルバーを利用します。オフラインのローカル歌詞（`rox` `.lrc` / 読み取り専用 `library.db`、MPRIS `xesam:asText`、ローカル `file://` のサイドカー `.lrc` および `ffprobe` 埋め込みタグ）、オンライン同期歌詞（アーティスト・再生時間厳格照合付き LRCLIB / Boidu）、`yt-dlp` による YouTube 英語＆自動翻訳字幕、ローカル動画の `.srt`/`.vtt`/埋め込み字幕、タイムスタンプなし歌詞の再生時間ペーシング、AMV/リミックス/ループ楽曲向けのあいまい検索＆ループ再生対応、シーク時の即時再同期に加え、ライブ字幕・メディアカード・デスクトップウィジェット・左サイドバー・Dashboard 間でオフセットを共有し即時再同期する**歌詞タイミング調整コントロール**（`Delay -0.5s`、`Sync`、`Advance +0.5s`）を備えます。
  - **ライブ字幕オーバーレイ（`Super + G`）：** 共通の歌詞キャッシュを再利用して重複取得を避けつつ、取得中もオフライン April ASR（`livecaptions` / `libaprilasr.so` + `parec`）を**ノンブロッキングのライブフォールバック**として稼働（6 秒上限）させ、歌詞・字幕ソースの準備が整い次第 ASR をクリーンに停止（CPU 0% / モデル RAM 0 MB）します。さらに `mpv` IPC リアルタイム字幕、プレーン/ループ歌詞向けの短時間ウォーム ASR ズレ補正、オプトイン式の Shazam（`songrec`）連携、**Force Live Captions** 強制上書きトグル、デスクトップ音声/マイク切替、一時停止/再開、フォントサイズ調整、自然なセンテンスケース（リアルタイム `UPPERCASE` 切替付き）、不適切語フィルター、最終行コピー、セッション履歴、複数モデル選択、インライン不足依存ガイドを搭載します。
- **配置場所：**
  - **統合歌詞：** メディアカード（バーポップアップ）、デスクトップ `Media` ウィジェット、**Left Sidebar → Media**、**Dashboard → Media** に標準統合（`livecaptions` 未インストールでもそのまま動作）。
  - **ライブ字幕オーバーレイ：** `Super + G` を押す → オーバーレイタスクバーの **Live Captions**（`closed_caption`）アイコンをクリック → ウィジェットをピン留めして開始（未ピン留め・一時停止時は完全にアイドル状態・CPU 0% / RAM 0 MB）。
- **依存関係：**
  - **統合歌詞＆動画字幕：** `python3`（標準ライブラリのみ）、および任意の `yt-dlp`（YouTube 字幕）と `ffmpeg` / `ffprobe`（音声・動画の埋め込み歌詞／字幕トラック）。
  - **ライブ字幕 ASR（任意）：** AUR パッケージ `livecaptions`（`yay -S livecaptions`：`/usr/bin/livecaptions`、`libaprilasr.so`、`.april` モデルを提供）、`parec`（`pipewire-pulse` / `libpulse`）、および任意の `songrec`（オプトイン Shazam フォールバック用）。

### 🎬 MPV オーバーレイ動画プレーヤー

- **機能内容：** `Super + G` オーバーレイに、待機中・終了時はバックグラウンドプロセス 0 の完全遅延起動型 **`mpv`** 動画プレーヤーを追加します（専用 `mpv` IPC ソケット経由で制御）：
  - **`Super + G` 展開時のフル `mpv` 操作：** ローカルファイル選択（`kdialog`/`zenity`）、URL/パス読み込み（`yt-dlp` 対応）、動画ファイルおよび外部 `.srt`/`.ass`/`.vtt` 字幕のドラッグ＆ドロップ、自由な移動・リサイズ、フィット/アスペクト切替（`Fit`、`Fill`、`Stretch`、`16:9`、`4:3`）＆サイズプリセット（`480×270`、`640×360`、`960×540`、`Match Video`）、**動画ズーム**（`-3.0..4.0`・`0` リセット対応）、**Scale X/Y**（`0.25×–4×`）、**Pan X/Y**、**画質 EQ**（`1`–`8` コントラスト/明度/ガンマ/彩度＋リセット）、回転（`0°–270°`）、左右反転、透過度調整（`30%–100%`）、再生速度（`0.25×–4×`）、コマ送り、ファイルループ＆A-B ループ、音量（`0–150%`）＆ミュート、音声/字幕トラック切替＆字幕遅延調整、HWDec / インターレース解除、さらに**ネイティブ `mpv` キーボードショートカット**（`Super + G` 展開時のみ有効・簡易 OSD 付き）に対応します。
  - **`Super + G` 閉鎖時の視聴専用モード：** メディア読み込み時に自動ピン留めされ、`Super + G` を閉じるとコントロール、タイトルバー、枠線、リサイズハンドル、入力がすべて消え、ズレのない枠なし動画のみを集中して視聴できます。
- **配置場所：** `Super + G` を押す → オーバーレイタスクバーの **Video Player**（`movie`）アイコンをクリック → ファイル選択・URL 入力・ドラッグ＆ドロップで再生し、再び `Super + G` を閉じて視聴します。
- **依存関係：** `mpv`（任意 — 未インストール時はインライン案内を表示）、`python3`（標準ライブラリのみ）、`kdialog` または `zenity`（ファイルピッカー）、および任意の `yt-dlp`（YouTube／Web URL 再生用）。

---

## 🎨 コミュニティプリセット

デスクトップ全体をワンボタンで共有したり、他の人のプリセットをすぐに試したりできます。

**[end4-pCpresets](https://github.com/pctrade/end4-pCpresets)** はこのシェルと互換性のある上流コミュニティギャラリーです。**Dashboard → Presets** を開き、プリセットを選んで **Download** で試すか、**Install** で保存します。自分のプリセットを共有するには **Upload** を押してスクリーンショットを選ぶだけでワンクリック送信できます。初回はターミナルが開き、[GitHub CLI](https://cli.github.com)（`gh`）のインストールとサインインを行います（1 分ほどかかります）。スキップした場合は、フォルダーをドラッグして投稿できる GitHub ページが開きます。気が変わったら **Remove from gallery** で自分のプリセットを取り下げられます。

- 🔒 **プライバシー重視：** あなたのデータは一切収集されません。シェルは GitHub の公開ファイルを読み込むだけです。
- 🧹 **クリーンなエクスポート：** 共有前に個人のパス、キー、コマンドが取り除かれます。
- ✅ **すべてのプリセットは自動チェック**されます。初回投稿者は手作業でレビューされ、信頼された投稿者はチェック通過後に自動でマージされます。
- 👤 **自分のものは自分のまま：** 共有したプリセットを変更・削除できるのは投稿者本人だけです。

[ギャラリーを見る](https://github.com/pctrade/end4-pCpresets) · [共有の方法](https://github.com/pctrade/end4-pCpresets#share-your-preset)

---

## ⚡ インストール

> [!NOTE]
> `qscrow` は独自の設定フォルダー（`~/.config/quickshell/qscrow`）を個別に管理するため、既存の設定を上書きまたは変更することは**ありません**。ただし、[illogical-impulse](https://github.com/end-4/dots-hyprland) がインストールされ実行中であることに加え、起動時に無条件で読み込まれる必須の Qt6 QML モジュール **`qt6-websockets`** と **`qt6-positioning`** が必要です。

```bash
# 必須の Qt6 前提パッケージ（Arch Linux の例）
sudo pacman -S --needed qt6-websockets qt6-positioning

cd ~/.config/quickshell/
git clone https://github.com/ImmortalCrow/qscrow.git
killall qs 2>/dev/null; qs -c qscrow > /dev/null 2>&1 & disown
```

### 🔄 ローカルクローンからの同期（任意）

`~/.config/quickshell/` とは別の場所でリポジトリを管理している場合は、同梱の同期スクリプトで `~/.config/quickshell/qscrow` へクリーンに反映できます（`.git/` と Python バイトコードキャッシュは除外されます）：

```bash
./scripts/sync-quickshell.sh --dry-run  # 変更内容をプレビュー
./scripts/sync-quickshell.sh            # ~/.config/quickshell/qscrow へ同期
```

### 🔧 デフォルトのシェルに設定する（任意）

気に入って、`ii` の代わりにデフォルトで読み込むようにする場合：

**Hyprland-Lua**（`~/.config/hypr/hyprland/variables.lua`）：次の行を

```lua
hl.env("qsConfig", "ii")
```

以下のように変更します。

```lua
hl.env("qsConfig", "qscrow")
```

**標準 `hyprland.conf`**（`~/.config/hypr/hyprland.conf` または環境変数設定ファイル）：

```ini
env = qsConfig, qscrow
```

> [!TIP]
> 保存後、Hyprland を再起動するか `hyprctl reload` を実行して変更を適用してください。

---

### ⚙️ 設定用キーバインド

設定パネルを開くには、Hyprland の設定に次の内容を追加します。

**Hyprland-Lua：**

```lua
hl.bind("SUPER + escape", hl.dsp.global("quickshell:settingsToggle"), {description = "Toggle settings"})
```

**標準 `hyprland.conf`：**

```ini
bind = Super, Escape, global, quickshell:settingsToggle
```

> [!NOTE]
> 設定は通常のウィンドウではなくオーバーレイパネルであるため、`Super + Q` では閉じられません。同じキーバインドで切り替えるか、`Escape` を押してください。

---

## ❓ FAQ

### キーバインドを確認するには？

ランチャー（`SUPER`）を開いて `<` と入力すると、設定済みのキーバインド一覧が表示されます。

### 設定パネルに検索バーがないのはなぜですか？

ランチャーがその役割を担っているため不要です。ランチャー（`SUPER`）を開いて探したい語句（例：`wallpaper`、`bar`、`blur`）を入力すると、設定ページ名やセクションのキーワードに一致し、目的の設定ページへ直接ジャンプできます。

---

## 🙏 クレジット

このプロジェクトを実現してくださった皆さまに心から感謝します。

- **[@pctrade](https://github.com/pctrade)** — `qscrow` のベースとなった illogical-impulse フォーク [end4-pC](https://github.com/pctrade/end4-pC) を作成 🙌
- **[@end-4](https://github.com/end-4)** — オリジナルの [dots-hyprland](https://github.com/end-4/dots-hyprland) / illogical-impulse シェルを作成。この dotfiles プロジェクトはまさに傑作です 🫡
- **[@rusnakdima](https://github.com/rusnakdima)** — 多くの機能や改善の参考となった自身の [end4-pC](https://github.com/rusnakdima/end4-pC) フォークを公開 ✨
- **[@P3DROVFX](https://github.com/P3DROVFX)** — スマートフォン連携機能の参考にした [ii-p3drovfx](https://github.com/P3DROVFX/ii-p3drovfx) を公開 📱
- **[@gh0stzk](https://github.com/gh0stzk)** — 天気ウィジェットの実現に必要な天気 API 連携を提供 🙌
- **[@StarS2112](https://github.com/StarS2112)** — `end4-pC` を紹介 🙌
- **[@simeulinuxkaliaiwr](https://github.com/simeulinuxkaliaiwr)** — シェーダートランジションを提供 🎨

---

<div align="center">

❤️ を込めて制作 — 自由にフォークして、自分だけのものを作ってください

</div>
