# Dota Optimizer (macOS)

[![CI](https://github.com/mirkomilmukhtorov/dota-optimizer/actions/workflows/ci.yml/badge.svg)](https://github.com/mirkomilmukhtorov/dota-optimizer/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

Lightweight native Swift/SwiftUI macOS launcher, RAM cleaner, and thermal optimizer for **Dota 2 on macOS (Apple Silicon & Intel Universal)**.

Opening **Dota Optimizer** runs a 2-second cancelable sweep, trims background RAM & Steam overhead without breaking multi-account login or Friends Chat, applies a 100% VAC-safe Dota 2 thermal profile, monitors macOS thermals live, and automatically restores your Mac when Dota 2 closes.

## Features (100% VAC-Safe)

- **4 Thermal & Refresh Profiles**:
  - `Cool · 60 FPS` (enables Low Power Mode by default)
  - `Balanced · 75 FPS` (enables Low Power Mode by default)
  - `100 Hz · 100 FPS` (switches external display to 1× 1080p @ 100 Hz during play)
  - `144 Hz · 144 FPS` (switches external display to 1× 1080p @ 144 Hz during play)
- **VAC-Safe Dota 2 Config Tuning + One-Click Restore**:
  - Patches `machine_convars.vcfg` (`fps_max`, `fps_max_ui`, `engine_no_focus_sleep`, `snd_mixahead`, disables frontpage/tooltip videos, boneflex, ragdolls, and joystick polling).
  - Patches `video.txt` (`cpu_level`, `mem_level`, `gpu_mem_level`, FXAA off, and optional 1080p 16:9 cooperative fullscreen while preserving render scale, FSR, HUD, hotkeys, and audio volumes).
  - Syncs `-novid -nojoy` in Steam `localconfig.vdf` safely when Steam is closed, and keeps a pristine one-time backup in `~/Library/Application Support/DotaOptimizer/backups/`.
- **Steam Lite Mode (Multi-Account & Friends Chat Safe)**:
  - Switches Steam to Small Mode (`steam://open/minigameslist`) live without restarting an active Steam session, and enables low-performance / low-bandwidth mode across discovered Steam accounts when Steam is closed — cutting Steam's background CEF RAM while keeping Friends Chat and your logged-in account intact.
- **Dev Workload & Background App Cleanup**:
  - Stops active dev servers (Node/Next/Vite/etc.), Homebrew databases (`postgresql`, `redis`, `mysql`), Docker workloads, Android emulators, and background MCP processes before launching, plus closes non-protected desktop apps and restores them on exit.
  - **Protected Apps (Never Quit)**: `Finder`, `Steam`, `Dota 2`, `Spotify`, `Discord`, `Macs Fan Control`, `AlDente`, `Battery` (`battd`), and `Dota Optimizer`. Optionally hides Spotify & Discord windows so Chromium UI animations stop burning GPU while music and voice stay active.
- **Display, Night Shift & Cooling Automation**:
  - Temporarily switches displays to 1× 1080p + target refresh rate, disables Night Shift, prevents idle sleep, optionally toggles macOS Low Power Mode (with one-time silent `sudoers` setup), and restores everything automatically when Dota 2 exits.
- **Dormant RAM Mode While Playing**:
  - Runs with `MallocNanoZone=0` and zero `URLCache`, uses a zero-spawn native Darwin `libproc` watcher instead of spawning `pgrep`, and tears down its own SwiftUI window & Metal backing store while Dota 2 is running (suspending all UI telemetry loops until you reopen it or Dota 2 exits).
- **Full In-App Toggles & Selectors**:
  - Toggle every launch step directly from the **Launch** tab, or tune every parameter under **Settings** with sliding pill selectors for resolution (`Native` / `900p` / `1080p` / `1440p`), display refresh rate (`Auto` / `Keep` / `60` / `100` / `120` / `144 Hz`), menu UI FPS (`24` / `30` / `60`), CPU effects & memory pool (`Low` / `Med` / `High`), launch countdown (`2s` / `3s` / `5s`), plus toggles for FXAA, lobby videos, ragdolls/boneflex, joystick polling, Steam launch flags, Macs Fan Control, keep-awake, dormant RAM mode, and one-click reset.
- **In-App GitHub Self-Updater**:
  - Checks GitHub Releases lazily (every 6 hours or manually via `⌘U` / **System → App updates**), downloads with live progress, atomically replaces the app bundle, and relaunches in one click.

## Requirements & macOS Compatibility

- **macOS 14.0 (Sonoma), macOS 15 (Sequoia), and macOS 26 (Tahoe)**
- **Universal Binary (`arm64` + `x86_64`)** — runs natively on Apple Silicon (M1/M2/M3/M4+) and Intel Macs
- **Steam + Dota 2** installed locally
- Building from source requires **Xcode Command Line Tools** (Swift 6.0+)

## Install

### Option 1: Ready `.dmg` Installer (Recommended)

1. Download `Dota-Optimizer-v1.2.0-macos-universal.dmg` from [Releases](https://github.com/mirkomilmukhtorov/dota-optimizer/releases).
2. Open the `.dmg` and drag **Dota Optimizer** into **Applications**.
3. Because the release is ad-hoc signed (no paid Apple Developer ID), clear the quarantine attribute once:

```bash
xattr -dr com.apple.quarantine "/Applications/Dota Optimizer.app"
```

### Option 2: Build from Source

```bash
git clone https://github.com/mirkomilmukhtorov/dota-optimizer.git
cd dota-optimizer
swift test
./scripts/build_dmg.sh
```

Run without auto-launching Dota 2 (useful for inspecting settings or debugging):

```bash
"/Applications/Dota Optimizer.app/Contents/MacOS/DotaOptimizer" --no-autolaunch
```

## Shortcuts

- `⌘R` — Optimize & Launch Dota 2
- `⌘E` — Restore Session
- `⌘F` — Open Macs Fan Control
- `⌘U` — Check GitHub Releases for updates
- `⌘W` — Hide window (releases UI RAM while Dota 2 runs so auto-restore triggers on exit)
- `⌘Q` — Quit Dota Optimizer

## License

MIT — see [LICENSE](LICENSE).
