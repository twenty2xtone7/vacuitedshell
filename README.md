<div align="center">

# Vacuited Shell

<sub>My personal Quickshell desktop for Caelestia — a fork of [vacuited/shell](https://github.com/vacuited/shell), derived from [midnight-shell](https://github.com/dim-ghub/midnight-shell) and built on [caelestia-dots/shell](https://github.com/caelestia-dots/shell).</sub>

<br>

[![last commit](https://img.shields.io/github/last-commit/twenty2xtone7/vacuitedshell?style=flat-square&color=9ccbfb)](https://github.com/twenty2xtone7/vacuitedshell)
[![repo size](https://img.shields.io/github/repo-size/twenty2xtone7/vacuitedshell?style=flat-square&color=d3bfe6)](https://github.com/twenty2xtone7/vacuitedshell)
[![license](https://img.shields.io/github/license/twenty2xtone7/vacuitedshell?style=flat-square&color=96f1f1)](https://github.com/twenty2xtone7/vacuitedshell)

<br>

[Features](#features--changes) · [Install](#install--build) · [Configuration](#configuration) · [Shortcuts](#global-shortcuts) · [Credits](#credits)

</div>

> [!WARNING]
> Built and tuned for my own machine (HP Victus 15). The fan controls, refresh-rate switching and power profiles are hardware-specific; most other features are desktop-agnostic. Use at your own risk.

---

## Features & Changes

### Dynamic Island Notch
- **Morphing Top Pill**: Expands with live Cava bars, spinning album art, clock and active Pomodoro controls.
- **Inline Controls Drawer**: Media and focus controls open directly in the notch, then tuck into the top edge when fullscreen apps or the dashboard take over.
- **Smart Compact Mode**: Auto-shrinks around open windows while keeping the top-edge hover area for the dashboard.
- **Lyrics Handover**: When a lyric sheet exists, the notch shows the track for a second and then yields to the top-edge dyn-lyrics pill. Tracks without lyrics no longer make the pill flash open and closed on every metadata tick.

### Dynamic Island Lyrics
- **Top-Edge Lyric Pill**: A dedicated dynamic-island pill for the current line, using the same word/syllable karaoke renderer as the desktop lyrics.
- **Session-Closed by Default**: The pill starts closed after every shell boot. Click the album cover in the Media dashboard to open it for the session.
- **Karaoke & Timing Controls**: Wheel/drag seek ruler, sync-offset ruler, right-click disable, line transitions and a three-dot instrumental animation for gaps with no lyric.
- **Fully Configurable**: Nexus → **Lyrics** controls anchor, width, height, radius, typography, colours, animation curves, sync offset, seek step, previous/next lines and debug overlays.

### Desktop Lyrics & Providers
- **Four Lyric Styles**: `Apple Flow`, `Minimal`, `Editorial` and `Neon Glow`.
- **Reference-Matched Karaoke**: Per-letter wave and wobble, a 1.6× sweep band with 10% lead, decaying white glow, line scale, staggered scrolling and the 0.5 s exit fade follow the lyrics-viewer reference.
- **19 Orderable Sources**: Better Lyrics, Unison, NetEase, LRCLIB, LyricsPlus, Boidu, Portato, KuGou/Legato, YouTube and local files, with word/syllable sources preferred when available.
- **Better Lyrics Token Flow**: Auto-mints a JWT on expiry or HTTP 401/403 using the standalone Qt WebEngine minter (`tools/better-lyrics-token`) or `ytm-rs --turnstile`; the minter is selectable in Nexus → Services.
- **Translations & Romanization**: Shipped translations win; otherwise the shell can machine-translate or romanize line by line and caches the result per song/source/language.
- **Reliable Track Handoff**: Clears the old sheet immediately on a real track change, resolves stale video IDs against cached titles and the ytm-rs queue, prioritises finer sync, and never lets a late provider overwrite the current track.

### Desktop Widgets, Wallpapers & Visuals
- **15 Snapping Widgets**: Clock, media, notes, todos, timers, resource usage, battery, calendar, countdowns, weather, at-a-glance summaries, custom text, custom images, stickers and a profile card.
- **Widget Editing**: Drag to move, duplicate, resize, pick Material shape presets and edit settings inline without opening Nexus.
- **Surface Modes**: `Glass`, `Blur`, `Frosted` and `Material` card backdrops that blur the wallpaper and fade out when windows cover the desktop.
- **Five Clock Styles**: `Classic`, `Cookie`, `Pixel`, `Stacked` and `Smooth`, with spin pause while covered.
- **GPU Visualiser**: `Aurora Waves`, `Bars`, `Smooth Wave`, `Floating Dots` and `Ambient Edge Glow`, with top/bottom/left/right/centre placement, split/symmetric/full layouts, colour gradients and a CPU fallback.
- **Desktop Extras**: Shimeji pets with count/size and auto-hide, a snowfall overlay, and the animated Bad Apple wallpaper overlay.

### Wallpaper Engine & Theming
- **Native `skwd-paper-v2` Support**: Runs Steam Workshop `scene` and `video` wallpapers natively with built-in Workshop search, downloads, property tweaks and live audio controls.
- **Hybrid GPU & Quality Controls**: Offloads scenes to the discrete GPU on AC, falls back to the iGPU on battery, keeps video on VAAPI and exposes FPS, resolution and effect tuning.
- **Smart Pause & Game Mode**: Pauses in place when covered or on battery, unloads cleanly (`0 MiB` VRAM) in Game Mode and holds a high-res poster frame while paused.
- **Wallpaper Tools**: Wallhaven search/download, gradient and image/video wallpaper transitions, cached launcher thumbnails, and dynamic Material colour schemes with light/dark switching.

### Focus Suite (Pomodoro)
- **Timer & Stopwatch**: Focus and break timer with presets (`25m`–`3h`), subject tags, chimes, automatic DND and live notch controls.
- **Study Ledger & Goals**: Daily goals, streaks with rest days, a 16-week heatmap, exam countdowns and time per subject.
- **Screen Time & IPC**: Tracks active-window usage with 7-day charts, pauses while locked/asleep, and exposes full CLI control through `caelestia ipc call pomodoro`.

### AI Assistant (Horizon)
- **Background Chat Engine**: Streams replies in the background with collapsible reasoning blocks, tool calls, LaTeX rendering, image/screen vision, web search, reminders and media controls.
- **Provider Freedom**: Any OpenAI-compatible endpoint, multiple configured providers, model discovery and a picker for the active model.
- **Adaptive Sidebar**: A pill header (`Notifications`, `Horizon`, `News`) and slash commands (`/new`, `/model`, `/tools`, `/history`).
- **Expanded Horizon Surface**: Blow the sidebar chat up to a large centred card and return to the compact sidebar when you click back into the desktop.
- **Hermes Integration**: Nexus → Panels → AI/Hermes manages the default model, skills, MCP servers, memory and background tasks exposed by the Hermes bridge.
- **Quick Shortcuts**: `SUPER + A` for a focused prompt, `SUPER + SHIFT + A` for a fresh chat.

### Radial Menu
- **One-Key Action Wheel**: `caelestia:radial` opens a configurable radial menu from anywhere; hold-to-activate can run the highlighted item on release.
- **Any Action**: Items can launch applications, run commands, open links or call Caelestia actions (screenshots, OCR, QR scan, recorder, clipboard, night mode, restart, settings and more).
- **Keyboard Activation**: Every item can carry its own activation key, so the menu works without a mouse.
- **Layout & Motion**: Floating-slots or segmented-arc styles, adjustable radius/start angle, nine screen anchors, and expand/fade/zoom/pop open, close and selection animations.
- **Nexus Editor**: Add, edit, hide, reorder, re-key and reset items from Nexus → Services → Radial menu; the source of truth is `~/.config/caelestia/radial.json`.
- **Capture-Shy**: The radial layer is excluded from screen recordings and screen shares through a Hyprland layer rule.

### Dashboard, Media & Notes
- **Reorderable Dashboard Tabs**: Show or hide and reorder `Dashboard`, `Media`, `Weather`, `Performance`, `Hardware`, `Terminal`, `Focus` and `Notes` from Nexus → Panels → Dashboard.
- **Media Tab**: Cover-art visualiser, track metadata, seek/waveform controls, player selection and a lyrics pane with provider status, source selection and refresh.
- **Notes & Weather**: Markdown notes with a built-in editor, plus current conditions, an hourly curve and a 7-day forecast.
- **Integrated Terminal**: A dashboard terminal for quick commands without leaving the shell.

### Notifications & Screen Recorder
- **Material Notifications**: Popup cards with app icons/images, progress hints, expandable markdown bodies and per-notification action buttons.
- **Height To Content**: Cards size to the tallest of the icon, title/body stack or expanded action row, so short notifications and expanded actions are never clipped.
- **Notification Centre**: Sidebar/dock notification groups with expandable bodies, action lists, fullscreen policy, DND and configurable timeout/transparency.
- **Screen Recording**: Fullscreen or region capture with system audio from the radial menu, Utilities panel or CLI, backed by `gpu-screen-recorder`.
- **Single-Click Recording**: The radial Record action starts on the first click even when the Recorder service was just loaded, and one Stop click waits for the recorder to finish before resetting state.
- **Recording Library**: Thumbnails, play/open/delete/copy actions, and optional AAC audio (`record.extraArgs: ["-ac", "aac"]`) for WhatsApp and web compatibility.

### Utilities, System & Updates
- **Quick Share**: Nearby-device file sharing with PIN pairing, accept/decline notifications, transfer history and an optional autostart toggle.
- **Picture-in-Picture Manager**: Anchors floating PiP windows to any of nine positions and can follow the active monitor/workspace.
- **Game Mode**: Auto-enables from target windows and applies Hyprland overrides (animations, blur, gaps, rounding, shadows, transparency) plus shell-effect suppression (desktop lyrics, visualiser, pets, notifications).
- **Quick Tools**: Clipboard history, emoji picker, OCR, Google Lens, QR scanning, region web search, volume popout, Keep Awake, VPN and network controls.
- **HP Victus Hardware Controls**: Live fan RPM gauges, `Auto`/`Max Boost` fans, Intel Turbo Boost, `60Hz`/`144Hz` refresh switching and four power profiles (`Quiet`, `Cool`, `Balanced`, `Performance`), hidden on other machines.
- **Built-in Nexus Updater**: Checks `twenty2xtone7/vacuitedshell` and `vacuited/cli` for updates, shows changelogs, rebuilds QML or the C++ plugin as needed, keeps rollback snapshots and syncs the system hook.
- **Custom Branding & Logout Screen**: Profile picture, logos and GIFs under Nexus → Appearance → Shell assets, plus `hyprshutdown` integration showing running apps on exit.

---

## Install & Build

```fish
git clone https://github.com/twenty2xtone7/vacuitedshell.git
cd vacuitedshell
./install.sh
```

`./install.sh` opens a menu to pick a Standard or [tapes](https://github.com/futurekismo-oss/tapes) install plus optional addons such as Wallpaper Engine. On Arch it installs packages and [vacuited-cli](https://github.com/vacuited/cli) automatically; on other distros it checks dependencies and reports anything missing before building.

<details>
<summary>Installer flags</summary>

| Flag | Description |
| :--- | :--- |
| `-i`, `--interactive` | Force the interactive setup menu |
| `-y`, `--yes` | Non-interactive install (passes `--noconfirm` to package managers) |
| `--tapes` | Install into a `tapes` rice (`~/.tapes/vacuited`) instead of `~/.config` |
| `--tape-name <name>` | Use a custom tape name (implies `--tapes`) |
| `--qml-only` | Fast QML/shader update only (skips deps, CLI, plugin and helper) |
| `--with-wallpaper-engine` | Include the Wallpaper Engine backend and Steam Workshop tools (Arch AUR) |
| `--with-optional` | Include extra runtime tools (`hyprsunset`, `hyprshutdown`, `gpu-screen-recorder`, `mpv`, `avahi`, `bluez`) |
| `--update-cli` / `--skip-cli` | Reinstall or skip [vacuited-cli](https://github.com/vacuited/cli) |
| `--hardware` / `--no-hardware` | Force or skip the HP Victus hardware helper |
| `--skip-deps`, `--clean`, `--no-backup` | Skip dependency checks, clean the CMake cache or skip the QML backup |
| `--uninstall`, `--dry-run` | Remove installed files or preview steps without changing anything |

</details>

<details>
<summary>Manual build</summary>

```fish
# Build and install the C++ plugin and extras
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DINSTALL_LIBDIR=/usr/lib/caelestia -DINSTALL_QMLDIR=/usr/lib/qt6/qml -DENABLE_MODULES="extras;plugin" -DDISTRIBUTOR=vacuited
cmake --build build
sudo cmake --install build

# Deploy the QML shell without root
./install.sh --qml-only

# Start the shell
caelestia shell -d
```

</details>

---

## Configuration

Most settings live in **Nexus** (`SUPER + S`). The files worth knowing:

| Path | Purpose |
| :--- | :--- |
| `~/.config/caelestia/shell.json` | Core shell config: appearance, panels, services, lyrics and tab order |
| `~/.config/caelestia/radial.json` | Radial menu items, layout and animation settings |
| `~/.local/state/caelestia/dyn-lyrics.json` | Dynamic-island lyric pill appearance and behaviour |
| `~/.local/state/caelestia-shell/lyrics_prefs.json` | Lyric provider order, pins, trims and per-song offsets |
| `~/.local/state/caelestia/` | Runtime state: wallpaper, notifications, focus ledger, recorder and schemes |
| `~/Videos/Recordings/` | Screen recordings produced by the recorder |

Useful Nexus pages: **Services** for notifications, radial menu, recorder, game mode, Quick Share and PiP; **Background** for widgets, clock, lyrics, visualiser and Shimeji; **Panels** for dashboard tabs, sidebar, notch and launcher; **Lyrics** for the dynamic-island pill.

---

## Global Shortcuts

Add these to your Hyprland config (the older `bind =` format is shown; Caelestia's Lua config uses `hl.bind(...)` and `hl.dsp.global(...)` equivalents):

```conf
# Autostart
exec-once = caelestia shell -d

# Drawers & menus
bind = SUPER, SPACE, global, caelestia:launcher
bind = SUPER, RETURN, global, caelestia:launcher
bind = SUPER, S, global, caelestia:nexus
bind = SUPER, D, global, caelestia:dashboard
bind = SUPER, N, global, caelestia:sidebar
bind = SUPER, A, global, caelestia:aiAssistant
bind = SUPER SHIFT, A, global, caelestia:aiAssistantNew
bind = SUPER, M, global, caelestia:utilities
bind = SUPER, R, global, caelestia:radial
bind = SUPER, L, global, caelestia:lock
bind = CTRL ALT, DELETE, global, caelestia:session

# Pickers & tools
bind = SUPER, E, global, caelestia:emoji
bind = SUPER, V, global, caelestia:clipboard
bind = SUPER, W, global, caelestia:windowSwitcher
bind = SUPER, K, global, caelestia:keybinds
bind = SUPER, B, global, caelestia:wallpaper
```

---

## Credits

| Project | Upstream | What was ported / based on |
| :--- | :--- | :--- |
| **Vacuited Shell** | [vacuited/shell](https://github.com/vacuited/shell) | Fork base, panels, dashboard, AI and feature groundwork |
| **Caelestia Shell** | [caelestia-dots/shell](https://github.com/caelestia-dots/shell) | Original Quickshell desktop environment |
| **MiDnight Shell** | [dim-ghub/midnight-shell](https://github.com/dim-ghub/midnight-shell) | Initial base: styling, launchers and desktop gadgets |
| **Cykler Caelestia** | [cykler01/cykler-caelestia](https://github.com/cykler01/cykler-caelestia) | Initial Dynamic Island Notch concept and shell assets (heavily rewritten) |
| **Caelestia Notes** | [Denzils-repo/Caelestia_Notes](https://github.com/Denzils-repo/Caelestia_Notes) | Notes tab component and store |
| **Caelestia Hourly Weather** | [ItsXyzzy/Caelestia-Hourly-Weather](https://github.com/ItsXyzzy/Caelestia-Hourly-Weather) | Hourly forecast and spline curve |
| **Nexus Night Mode** | [AEON-mod/Scripts](https://github.com/AEON-mod/Scripts/tree/main/Nexus-NightMode) | HyprSunset service, toggle and temperature slider |
| **ytm-rs** | [ytm-rs/ytm-rs](https://github.com/ytm-rs/ytm-rs) | Lyrics backend parity: providers, parsers, cache, offsets and translation |
| **gpu-screen-recorder** | [dec05eba/gpu-screen-recorder](https://git.dec05eba.com/gpu-screen-recorder) | Screen recording backend |